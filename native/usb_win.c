// Cutline USB transport for Windows 10/11.
//
// Brother's Windows app (DataTransfer.dll) finds the cutter through the WinUSB device
// interface GUID {10CCDC29-3219-4D95-820A-5C22B46B22E2}, which only exists once a driver
// package that sets DeviceInterfaceGUIDs (brsc318.inf, or our drivers/windows INF) is bound.
// Without that driver the ScanNCut is still present on USB, exposed through
// GUID_DEVINTERFACE_USB_DEVICE, so probe() reports that state separately instead of "absent".
#include <windows.h>
#include <setupapi.h>
#include <winusb.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>

// {10CCDC29-3219-4D95-820A-5C22B46B22E2} - interface GUID set by Brother's brsc318.inf.
static const GUID CUTLINE_IFACE_GUID = { 0x10ccdc29, 0x3219, 0x4d95, { 0x82, 0x0a, 0x5c, 0x22, 0xb4, 0x6b, 0x22, 0xe2 } };
// {A5DCBF10-6530-11D2-901F-00C04FB951ED} - Windows USB device interface class (GUID_DEVINTERFACE_USB_DEVICE).
static const GUID CUTLINE_USB_DEVICE_GUID = { 0xa5dcbf10, 0x6530, 0x11d2, { 0x90, 0x1f, 0x00, 0xc0, 0x4f, 0xb9, 0x51, 0xed } };

#define CUTLINE_VID_PID_TOKEN "vid_04f9&pid_210f"
#define CUTLINE_EP_OUT 0x01
#define CUTLINE_EP_IN 0x82

static HANDLE g_handle = INVALID_HANDLE_VALUE;
static WINUSB_INTERFACE_HANDLE g_winusb = NULL;
static UCHAR g_out_pipe = 0;
static UCHAR g_in_pipe = 0;
static DWORD g_last_error = 0;

static void remember_error(DWORD code) {
    g_last_error = code ? code : GetLastError();
}

static void close_handle(void) {
    if (g_winusb) { WinUsb_Free(g_winusb); g_winusb = NULL; }
    if (g_handle != INVALID_HANDLE_VALUE) { CloseHandle(g_handle); g_handle = INVALID_HANDLE_VALUE; }
    g_out_pipe = 0;
    g_in_pipe = 0;
}

static char ascii_lower(char c) {
    return (c >= 'A' && c <= 'Z') ? (char)(c - 'A' + 'a') : c;
}

// Case-insensitive search for "vid_04f9&pid_210f" inside a device interface path.
// The token must end at a path separator, '&' or the end of the string so longer PIDs do not match.
static int path_matches_cutline(const char *path) {
    if (!path) return 0;
    static const char token[] = CUTLINE_VID_PID_TOKEN;
    for (const char *p = path; *p; p++) {
        size_t i = 0;
        while (token[i] && p[i] && ascii_lower(p[i]) == token[i]) i++;
        if (token[i] == 0) {
            char next = p[i];
            if (next == 0 || next == '#' || next == '&' || next == '\\') return 1;
        }
    }
    return 0;
}

typedef int (*path_visitor)(const char *path, void *ctx);

// Enumerate present device interfaces for one GUID, calling visit() on each device path.
// Returns 1 if visit() returned nonzero, 0 if enumeration finished with no stop,
// -1 when SetupAPI failed, -2 when allocation failed.
static int for_each_device_interface(const GUID *guid, int match_cutline, path_visitor visit, void *ctx) {
    HDEVINFO set = SetupDiGetClassDevsA(guid, NULL, NULL, DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);
    if (set == INVALID_HANDLE_VALUE) { remember_error(GetLastError()); return -1; }
    int outcome = 0;
    for (DWORD index = 0; ; index++) {
        SP_DEVICE_INTERFACE_DATA iface;
        ZeroMemory(&iface, sizeof iface);
        iface.cbSize = sizeof iface;
        if (!SetupDiEnumDeviceInterfaces(set, NULL, guid, index, &iface)) {
            DWORD err = GetLastError();
            if (err != ERROR_NO_MORE_ITEMS) { remember_error(err); outcome = -1; }
            break;
        }
        DWORD needed = 0;
        SetupDiGetDeviceInterfaceDetailA(set, &iface, NULL, 0, &needed, NULL);
        if (needed == 0) continue;
        SP_DEVICE_INTERFACE_DETAIL_DATA_A *detail = (SP_DEVICE_INTERFACE_DETAIL_DATA_A *)HeapAlloc(GetProcessHeap(), 0, needed);
        if (!detail) { outcome = -2; break; }
        detail->cbSize = sizeof(SP_DEVICE_INTERFACE_DETAIL_DATA_A);
        int stopped = 0;
        if (SetupDiGetDeviceInterfaceDetailA(set, &iface, detail, needed, NULL, NULL)) {
            const char *path = detail->DevicePath;
            if (!match_cutline || path_matches_cutline(path)) stopped = visit(path, ctx);
        } else {
            DWORD err = GetLastError();
            if (err != ERROR_INSUFFICIENT_BUFFER) remember_error(err);
        }
        HeapFree(GetProcessHeap(), 0, detail);
        if (stopped) { outcome = 1; break; }
    }
    SetupDiDestroyDeviceInfoList(set);
    return outcome;
}

static int visitor_found(const char *path, void *ctx) {
    (void)path;
    (void)ctx;
    return 1;
}

// Open one device interface path and set up WinUSB. Leaves globals untouched on failure.
static int open_path(const char *path) {
    // WinUSB uses overlapped I/O internally; WinUsb_Initialize fails with ERROR_INVALID_HANDLE
    // unless the device handle was opened with FILE_FLAG_OVERLAPPED.
    HANDLE handle = CreateFileA(path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OVERLAPPED, NULL);
    if (handle == INVALID_HANDLE_VALUE) { remember_error(GetLastError()); return -3; }
    WINUSB_INTERFACE_HANDLE winusb = NULL;
    if (!WinUsb_Initialize(handle, &winusb)) {
        remember_error(GetLastError());
        CloseHandle(handle);
        return -4;
    }
    USB_INTERFACE_DESCRIPTOR desc;
    ZeroMemory(&desc, sizeof desc);
    if (!WinUsb_QueryInterfaceSettings(winusb, 0, &desc)) {
        remember_error(GetLastError());
        WinUsb_Free(winusb);
        CloseHandle(handle);
        return -5;
    }
    UCHAR out_pipe = 0;
    UCHAR in_pipe = 0;
    for (UCHAR i = 0; i < desc.bNumEndpoints; i++) {
        WINUSB_PIPE_INFORMATION pipe;
        ZeroMemory(&pipe, sizeof pipe);
        if (!WinUsb_QueryPipe(winusb, 0, i, &pipe)) continue;
        if (pipe.PipeType != UsbdPipeTypeBulk) continue;
        if (pipe.PipeId & 0x80u) {
            if (in_pipe == 0 || pipe.PipeId == CUTLINE_EP_IN) in_pipe = pipe.PipeId;
        } else {
            if (out_pipe == 0 || pipe.PipeId == CUTLINE_EP_OUT) out_pipe = pipe.PipeId;
        }
    }
    if (!out_pipe || !in_pipe) {
        WinUsb_Free(winusb);
        CloseHandle(handle);
        return -5;
    }
    g_handle = handle;
    g_winusb = winusb;
    g_out_pipe = out_pipe;
    g_in_pipe = in_pipe;
    return 0;
}

typedef struct {
    int error;
} open_ctx;

static int visitor_open(const char *path, void *ctx) {
    open_ctx *state = (open_ctx *)ctx;
    int rc = open_path(path);
    if (rc == 0) return 1;
    if (state->error == 0) state->error = rc;
    return 0;
}

typedef struct {
    int seen;
} probe_ctx;

static int visitor_probe_open(const char *path, void *ctx) {
    probe_ctx *state = (probe_ctx *)ctx;
    state->seen = 1;
    int rc = open_path(path);
    if (rc == 0) {
        close_handle();
        return 1;
    }
    close_handle();
    return 0;
}

static int open_handle(void) {
    if (g_handle != INVALID_HANDLE_VALUE && g_winusb) return 0;
    close_handle();
    g_last_error = 0;

    open_ctx brother = { 0 };
    int r = for_each_device_interface(&CUTLINE_IFACE_GUID, 1, visitor_open, &brother);
    if (r > 0) return 0;
    if (r < 0) return r == -1 ? -2 : -6;

    open_ctx fallback = { 0 };
    r = for_each_device_interface(&CUTLINE_USB_DEVICE_GUID, 1, visitor_open, &fallback);
    if (r > 0) return 0;
    if (r < 0) return brother.error ? brother.error : (r == -1 ? -2 : -6);
    if (brother.error) return brother.error;
    if (fallback.error) return fallback.error;
    return -1;
}

// 0 = no ScanNCut, 1 = WinUSB interface ready, 2 = ScanNCut present on USB but no usable
// WinUSB interface/driver, negative = probe itself failed (-1 SetupAPI, -2 allocation).
int cutline_usb_probe(void) {
    if (g_winusb) return 1;
    int r = for_each_device_interface(&CUTLINE_IFACE_GUID, 1, visitor_found, NULL);
    if (r < 0) return -1;
    if (r > 0) return 1;

    probe_ctx ctx = { 0 };
    r = for_each_device_interface(&CUTLINE_USB_DEVICE_GUID, 1, visitor_probe_open, &ctx);
    if (r < 0) return -1;
    if (r > 0) return 1;
    return ctx.seen ? 2 : 0;
}

static int control_in(unsigned char req, unsigned char *buf, size_t len) {
    if (!buf || len == 0 || len > 0xFFFFu) return -1;
    int open_rc = open_handle();
    if (open_rc != 0) return open_rc;
    WINUSB_SETUP_PACKET setup;
    ZeroMemory(&setup, sizeof setup);
    setup.RequestType = 0xC1;
    setup.Request = req;
    setup.Value = 0;
    setup.Index = 0;
    setup.Length = (USHORT)len;
    ULONG transferred = 0;
    if (!WinUsb_ControlTransfer(g_winusb, setup, buf, (ULONG)len, &transferred, NULL)) {
        remember_error(GetLastError());
        return -2;
    }
    if (transferred > (ULONG)len) transferred = (ULONG)len;
    return (int)transferred;
}

static void copy_ascii(char *dst, size_t cap, const unsigned char *src, size_t len) {
    if (!dst || cap == 0) return;
    size_t n = 0;
    if (src) {
        while (n < len && n + 1 < cap && src[n] != 0) { dst[n] = (char)src[n]; n++; }
    }
    dst[n] = 0;
}

int cutline_usb_info(char *serial, size_t serial_cap, char *version, size_t version_cap, char *spec, size_t spec_cap, char *grade, size_t grade_cap) {
    unsigned char buf[64];
    int rc;
    memset(buf, 0, sizeof buf);
    rc = control_in(0xA1, buf, 32);
    if (rc < 0) return rc;
    copy_ascii(serial, serial_cap, buf, 32);
    memset(buf, 0, sizeof buf);
    rc = control_in(0xA2, buf, 32);
    if (rc < 0) return rc;
    copy_ascii(version, version_cap, buf, 32);
    memset(buf, 0, sizeof buf);
    rc = control_in(0xA3, buf, 32);
    if (rc < 0) return rc;
    copy_ascii(spec, spec_cap, buf, 32);
    memset(buf, 0, sizeof buf);
    rc = control_in(0xA4, buf, 32);
    if (rc < 0) return rc;
    copy_ascii(grade, grade_cap, buf, 32);
    return 0;
}

int cutline_usb_open(void) { return open_handle(); }
void cutline_usb_close(void) { close_handle(); }

// Last Win32 error seen by enumeration, open or a transfer (diagnostic only).
int cutline_usb_last_error(void) { return (int)g_last_error; }

int cutline_usb_write(const unsigned char *data, size_t len) {
    if (!g_winusb || !data || len == 0 || len > 0x7FFFFFFFu) return -1;
    ULONG timeout = 10000;
    if (!WinUsb_SetPipePolicy(g_winusb, g_out_pipe, PIPE_TRANSFER_TIMEOUT, (ULONG)sizeof timeout, &timeout)) {
        remember_error(GetLastError());
        return -3;
    }
    ULONG written = 0;
    if (!WinUsb_WritePipe(g_winusb, g_out_pipe, (PUCHAR)data, (ULONG)len, &written, NULL)) {
        remember_error(GetLastError());
        return -2;
    }
    if (written > 0x7FFFFFFFu) return -1;
    return (int)written;
}

int cutline_usb_read(unsigned char *buf, size_t cap, int timeout_ms, size_t *out_len) {
    if (out_len) *out_len = 0;
    if (!g_winusb || !buf || cap == 0 || cap > 0xFFFFFFFFu) return -1;
    ULONG timeout = timeout_ms > 0 ? (ULONG)timeout_ms : 1000;
    if (!WinUsb_SetPipePolicy(g_winusb, g_in_pipe, PIPE_TRANSFER_TIMEOUT, (ULONG)sizeof timeout, &timeout)) {
        remember_error(GetLastError());
        return -3;
    }
    ULONG got = 0;
    if (!WinUsb_ReadPipe(g_winusb, g_in_pipe, buf, (ULONG)cap, &got, NULL)) {
        DWORD err = GetLastError();
        remember_error(err);
        return (err == ERROR_SEM_TIMEOUT || err == WAIT_TIMEOUT) ? -3 : -2;
    }
    if (out_len) *out_len = got;
    return 0;
}
