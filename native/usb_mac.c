// Cutline USB transport for macOS. Uses only IOKit's public USB user-client API.
// The cutter exposes a vendor-specific interface with two bulk endpoints (0x01 OUT, 0x82 IN).
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <IOKit/usb/USB.h>
#include <CoreFoundation/CoreFoundation.h>

#define CUTLINE_VID 0x04f9
#define CUTLINE_PID 0x210f
#define CUTLINE_EP_OUT 0x01
#define CUTLINE_EP_IN 0x82

static IOUSBDeviceInterface **g_dev = NULL;
static IOUSBInterfaceInterface **g_intf = NULL;
static int g_opened = 0;
static int g_claimed = 0;

static void close_handle(void) {
    if (g_intf) {
        if (g_claimed) { (*g_intf)->USBInterfaceClose(g_intf); g_claimed = 0; }
        (*g_intf)->Release(g_intf);
        g_intf = NULL;
    }
    if (g_dev) {
        if (g_opened) { (*g_dev)->USBDeviceClose(g_dev); g_opened = 0; }
        (*g_dev)->Release(g_dev);
        g_dev = NULL;
    }
}

static int find_device(void) {
    io_iterator_t it = 0;
    CFMutableDictionaryRef match = IOServiceMatching(kIOUSBDeviceClassName);
    if (!match) return -1;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, match, &it) != kIOReturnSuccess) return -1;
    io_service_t found = 0;
    io_service_t svc = 0;
    while ((svc = IOIteratorNext(it))) {
        IOCFPlugInInterface **plug = NULL;
        SInt32 score = 0;
        IOUSBDeviceInterface **dev = NULL;
        if (IOCreatePlugInInterfaceForService(svc, kIOUSBDeviceUserClientTypeID, kIOCFPlugInInterfaceID, &plug, &score) == kIOReturnSuccess && plug) {
            if ((*plug)->QueryInterface(plug, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID), (LPVOID *)&dev) == S_OK && dev) {
                UInt16 vid = 0, pid = 0;
                (*dev)->GetDeviceVendor(dev, &vid);
                (*dev)->GetDeviceProduct(dev, &pid);
                (*dev)->Release(dev);
                if (vid == CUTLINE_VID && pid == CUTLINE_PID) found = svc;
            }
            (*plug)->Release(plug);
        }
        if (found != svc) IOObjectRelease(svc);
    }
    IOObjectRelease(it);
    if (!found) return 0;
    IOObjectRelease(found);
    return 1;
}

static int open_handle(void) {
    if (g_dev && g_intf) return 0;
    close_handle();
    io_iterator_t it = 0;
    CFMutableDictionaryRef match = IOServiceMatching(kIOUSBDeviceClassName);
    if (!match) return -2;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, match, &it) != kIOReturnSuccess) return -2;
    io_service_t svc = 0;
    int result = -1;
    while ((svc = IOIteratorNext(it))) {
        IOCFPlugInInterface **plug = NULL;
        SInt32 score = 0;
        IOUSBDeviceInterface **dev = NULL;
        int ours = 0;
        if (IOCreatePlugInInterfaceForService(svc, kIOUSBDeviceUserClientTypeID, kIOCFPlugInInterfaceID, &plug, &score) == kIOReturnSuccess && plug) {
            if ((*plug)->QueryInterface(plug, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID), (LPVOID *)&dev) == S_OK && dev) {
                UInt16 vid = 0, pid = 0;
                (*dev)->GetDeviceVendor(dev, &vid);
                (*dev)->GetDeviceProduct(dev, &pid);
                ours = (vid == CUTLINE_VID && pid == CUTLINE_PID);
            }
            (*plug)->Release(plug);
        }
        if (!ours) {
            if (dev) (*dev)->Release(dev);
            IOObjectRelease(svc);
            continue;
        }
        IOReturn r = (*dev)->USBDeviceOpen(dev);
        if (r != kIOReturnSuccess && r != kIOReturnExclusiveAccess) {
            (*dev)->Release(dev);
            IOObjectRelease(svc);
            result = -3;
            continue;
        }
        g_opened = (r == kIOReturnSuccess);
        (void)(*dev)->SetConfiguration(dev, 1);
        IOUSBFindInterfaceRequest req = { kIOUSBFindInterfaceDontCare, kIOUSBFindInterfaceDontCare, kIOUSBFindInterfaceDontCare, kIOUSBFindInterfaceDontCare };
        io_iterator_t iit = 0;
        if ((*dev)->CreateInterfaceIterator(dev, &req, &iit) != kIOReturnSuccess) {
            (*dev)->USBDeviceClose(dev); (*dev)->Release(dev); IOObjectRelease(svc);
            result = -4;
            continue;
        }
        io_service_t isvc = IOIteratorNext(iit);
        IOObjectRelease(iit);
        if (!isvc) {
            (*dev)->USBDeviceClose(dev); (*dev)->Release(dev); IOObjectRelease(svc);
            result = -4;
            continue;
        }
        plug = NULL; score = 0;
        IOUSBInterfaceInterface **intf = NULL;
        if (IOCreatePlugInInterfaceForService(isvc, kIOUSBInterfaceUserClientTypeID, kIOCFPlugInInterfaceID, &plug, &score) == kIOReturnSuccess && plug) {
            if ((*plug)->QueryInterface(plug, CFUUIDGetUUIDBytes(kIOUSBInterfaceInterfaceID), (LPVOID *)&intf) != S_OK) intf = NULL;
            (*plug)->Release(plug);
        }
        IOObjectRelease(isvc);
        if (!intf) {
            (*dev)->USBDeviceClose(dev); (*dev)->Release(dev); IOObjectRelease(svc);
            result = -4;
            continue;
        }
        r = (*intf)->USBInterfaceOpen(intf);
        if (r != kIOReturnSuccess) {
            (*intf)->Release(intf);
            (*dev)->USBDeviceClose(dev); (*dev)->Release(dev); IOObjectRelease(svc);
            result = -5;
            continue;
        }
        g_dev = dev;
        g_intf = intf;
        g_claimed = 1;
        IOObjectRelease(svc);
        result = 0;
        break;
    }
    IOObjectRelease(it);
    if (result != 0) close_handle();
    return result;
}

static void copy_ascii(char *dst, size_t cap, const unsigned char *src, size_t len) {
    if (!dst || cap == 0) return;
    size_t n = 0;
    while (n < len && n + 1 < cap && src[n] != 0) { dst[n] = (char)src[n]; n++; }
    dst[n] = 0;
}

static int control_in(unsigned char req, unsigned char *buf, size_t len) {
    if (open_handle() != 0) return -1;
    IOUSBDevRequest r;
    memset(&r, 0, sizeof r);
    r.bmRequestType = 0xC1;
    r.bRequest = req;
    r.wValue = 0;
    r.wIndex = 0;
    r.wLength = (UInt16)len;
    r.pData = buf;
    IOReturn ir = (*g_intf)->ControlRequest(g_intf, 0, &r);
    if (ir != kIOReturnSuccess) return -2;
    return (int)r.wLenDone;
}

int cutline_usb_probe(void) {
    int found = find_device();
    return found < 0 ? -1 : found;
}

int cutline_usb_info(char *serial, size_t serial_cap, char *version, size_t version_cap, char *spec, size_t spec_cap, char *grade, size_t grade_cap) {
    unsigned char buf[64];
    memset(buf, 0, sizeof buf);
    int n = control_in(0xA1, buf, 32);
    if (n < 0) return n;
    copy_ascii(serial, serial_cap, buf, 32);
    memset(buf, 0, sizeof buf);
    n = control_in(0xA2, buf, 32);
    if (n < 0) return n;
    copy_ascii(version, version_cap, buf, 32);
    memset(buf, 0, sizeof buf);
    n = control_in(0xA3, buf, 32);
    if (n < 0) return n;
    copy_ascii(spec, spec_cap, buf, 32);
    memset(buf, 0, sizeof buf);
    n = control_in(0xA4, buf, 32);
    if (n < 0) return n;
    copy_ascii(grade, grade_cap, buf, 32);
    return 0;
}

int cutline_usb_open(void) {
    return open_handle();
}

void cutline_usb_close(void) {
    close_handle();
}

int cutline_usb_write(const unsigned char *data, size_t len) {
    if (!g_intf) return -1;
    UInt32 n = (UInt32)len;
    IOReturn r = (*g_intf)->WritePipeTO(g_intf, 1, (void *)data, n, 5000, 10000);
    if (r != kIOReturnSuccess) return -2;
    return (int)len;
}

int cutline_usb_read(unsigned char *buf, size_t cap, int timeout_ms, size_t *out_len) {
    if (out_len) *out_len = 0;
    if (!g_intf) return -1;
    UInt32 n = (UInt32)cap;
    IOReturn r = (*g_intf)->ReadPipeTO(g_intf, 2, buf, &n, (UInt32)timeout_ms, (UInt32)timeout_ms);
    if (out_len) *out_len = (size_t)n;
    if (r == kIOReturnSuccess) return 0;
    if (r == kIOUSBTransactionTimeout) return -3;
    return -2;
}

int cutline_usb_last_error(void) { return 0; }
