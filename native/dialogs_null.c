// Native dialogs are unsupported on platforms other than macOS and Windows.
#include <stddef.h>
int cutline_dialog_open(const char *title, size_t title_len, const char *exts, size_t exts_len, char *out, size_t cap) {
    (void)title; (void)title_len; (void)exts; (void)exts_len; (void)out; (void)cap;
    return -1;
}
int cutline_dialog_save(const char *title, size_t title_len, const char *default_name, size_t default_len, const char *exts, size_t exts_len, char *out, size_t cap) {
    (void)title; (void)title_len; (void)default_name; (void)default_len; (void)exts; (void)exts_len; (void)out; (void)cap;
    return -1;
}
