// Cutline USB transport stub for platforms other than macOS and Windows.
#include <stdint.h>
#include <stddef.h>

int cutline_usb_probe(void) { return 0; }
int cutline_usb_info(char *serial, size_t serial_cap, char *version, size_t version_cap, char *spec, size_t spec_cap, char *grade, size_t grade_cap) {
    (void)serial; (void)serial_cap; (void)version; (void)version_cap; (void)spec; (void)spec_cap; (void)grade; (void)grade_cap;
    return -1;
}
int cutline_usb_open(void) { return -1; }
void cutline_usb_close(void) { }
int cutline_usb_write(const unsigned char *data, size_t len) { (void)data; (void)len; return -1; }
int cutline_usb_read(unsigned char *buf, size_t cap, int timeout_ms, size_t *out_len) { (void)buf; (void)cap; (void)timeout_ms; if (out_len) *out_len = 0; return -1; }
int cutline_usb_last_error(void) { return 0; }
