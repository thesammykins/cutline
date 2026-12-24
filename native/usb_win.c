// Cutline USB transport for Windows 10/11. Talks to the ScanNCut vendor interface through
// WinUSB (the same GUID Brother's own brsc318.inf assigns to the device).
#include <windows.h>
#include <setupapi.h>
#include <winusb.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>

// {10CCDC29-3219-4D95-820A-5C22B46B22E2}
static const GUID CUTLINE_USB_GUID = { 0x10ccdc29, 0x3219, 0x4d95, { 0x82, 0x0a, 0x5c, 0x22, 0xb4, 0x6b, 0x22, 0xe2 } };

static HANDLE g_handle = INVALID_HANDLE_VALUE;
static WINUSB_INTERFACE_HANDLE g_winusb = NULL;
static UCHAR g_out_pipe = 1;
static UCHAR g_in_pipe = 2;

static void close_handle(void) {
    if (g_winusb) { WinUsb_Free(g_winusb); g_winusb = NULL; }
    if (g_handle != INVALID_HANDLE_VALUE) { CloseHandle(g_handle); g_handle = INVALID_HANDLE_VALUE; }
}

static int find_path(char *out, DWORD cap) {
    HDEVINFO set = SetupDiGetClassDevsA(&CUTLINE_USB_GUID, NULL, NULL, DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);
    if (set == INVALID_HANDLE_VALUE) return -1;
    int result = 0;
    for (DWORD i = 0; ; i++) {
        SP_DEVICE_INTERFACE_DATA ifd;
        ZeroMemory(&ifd, sizeof ifd);
        ifd.cbSize = sizeof ifd;
        if (!SetupDiEnumDeviceInterfaces(set, NULL, &CUTLINE_USB_GUID, i, &ifd)) break;
        DWORD need = 0;
        SetupDiGetDeviceInterfaceDetailA(set, &ifd, NULL, 0, &need, NULL);
        if (need == 0) continue;
        SP_DEVICE_INTERFACE_DETAIL_DATA_A *detail = (SP_DEVICE_INTERFACE_DETAIL_DATA_A *)HeapAlloc(GetProcessHeap(), 0, need);
        if (!detail) continue;
        detail->cbSize = sizeof(SP_DEVICE_INTERFACE_DETAIL_DATA_A);
        if (SetupDiGetDeviceInterfaceDetailA(set, &ifd, detail, need, NULL, NULL)) {
            strncpy(out, detail->DevicePath, cap - 1);
            out[cap - 1] = 0;
            result = 1;
            HeapFree(GetProcessHeap(), 0, detail);
            break;
        }
        HeapFree(GetProcessHeap(), 0, detail);
    }
    SetupDiDestroyDeviceInfoList(set);
    return result;
}

int cutline_usb_probe(void) {
    char path[MAX_PATH];
    int r = find_path(path, MAX_PATH);
    return r < 0 ? -1 : r;
}

static int open_handle(void) {
    if (g_handle != INVALID_HANDLE_VALUE && g_winusb) return 0;
    close_handle();
    char path[MAX_PATH];
    int found = find_path(path, MAX_PATH);
    if (found <= 0) return found < 0 ? -2 : -1;
    g_handle = CreateFileA(path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (g_handle == INVALID_HANDLE_VALUE) return -3;
    if (!WinUsb_Initialize(g_handle, &g_winusb)) { close_handle(); return -4; }
    USB_INTERFACE_DESCRIPTOR desc;
    if (!WinUsb_QueryInterfaceSettings(g_winusb, 0, &desc)) { close_handle(); return -5; }
    g_out_pipe = 0; g_in_pipe = 0;
    for (UCHAR i = 0; i < desc.bNumEndpoints; i++) {
        WINUSB_PIPE_INFORMATION pipe;
        if (WinUsb_QueryPipe(g_winusb, 0, i, &pipe)) {
            if (pipe.PipeId == 0x01) g_out_pipe = pipe.PipeId;
            if (pipe.PipeId == 0x82) g_in_pipe = pipe.PipeId;
        }
    }
    if (!g_out_pipe || !g_in_pipe) { close_handle(); return -5; }
    return 0;
}

static int control_in(unsigned char req, unsigned char *buf, size_t len) {
    if (open_handle() != 0) return -1;
    WINUSB_SETUP_PACKET setup;
    setup.RequestType = 0xC1;
    setup.Request = req;
    setup.Value = 0;
    setup.Index = 0;
    setup.Length = (USHORT)len;
    ULONG transferred = 0;
    if (!WinUsb_ControlTransfer(g_winusb, setup, buf, (ULONG)len, &transferred, NULL)) return -2;
    return (int)transferred;
}

static void copy_ascii(char *dst, size_t cap, const unsigned char *src, size_t len) {
    if (!dst || cap == 0) return;
    size_t n = 0;
    while (n < len && n + 1 < cap && src[n] != 0) { dst[n] = (char)src[n]; n++; }
    dst[n] = 0;
}

int cutline_usb_info(char *serial, size_t serial_cap, char *version, size_t version_cap, char *spec, size_t spec_cap, char *grade, size_t grade_cap) {
    unsigned char buf[64];
    memset(buf, 0, sizeof buf);
    if (control_in(0xA1, buf, 32) < 0) return -1;
    copy_ascii(serial, serial_cap, buf, 32);
    memset(buf, 0, sizeof buf);
    if (control_in(0xA2, buf, 32) < 0) return -1;
    copy_ascii(version, version_cap, buf, 32);
    memset(buf, 0, sizeof buf);
    if (control_in(0xA3, buf, 32) < 0) return -1;
    copy_ascii(spec, spec_cap, buf, 32);
    memset(buf, 0, sizeof buf);
    if (control_in(0xA4, buf, 32) < 0) return -1;
    copy_ascii(grade, grade_cap, buf, 32);
    return 0;
}

int cutline_usb_open(void) { return open_handle(); }
void cutline_usb_close(void) { close_handle(); }

int cutline_usb_write(const unsigned char *data, size_t len) {
    if (!g_winusb || len > 0xFFFFFFFFu) return -1;
    ULONG timeout = 10000, written = 0;
    WinUsb_SetPipePolicy(g_winusb, g_out_pipe, PIPE_TRANSFER_TIMEOUT, sizeof timeout, &timeout);
    if (!WinUsb_WritePipe(g_winusb, g_out_pipe, (PUCHAR)data, (ULONG)len, &written, NULL)) return -2;
    return (int)written;
}

int cutline_usb_read(unsigned char *buf, size_t cap, int timeout_ms, size_t *out_len) {
    if (out_len) *out_len = 0;
    if (!g_winusb || cap > 0xFFFFFFFFu) return -1;
    ULONG timeout = timeout_ms > 0 ? (ULONG)timeout_ms : 1000, got = 0;
    WinUsb_SetPipePolicy(g_winusb, g_in_pipe, PIPE_TRANSFER_TIMEOUT, sizeof timeout, &timeout);
    if (!WinUsb_ReadPipe(g_winusb, g_in_pipe, buf, (ULONG)cap, &got, NULL)) return -2;
    if (out_len) *out_len = got;
    return 0;
}
