// Native open/save dialogs for Cutline on Windows (comdlg32).
#include <windows.h>
#include <commdlg.h>
#include <stddef.h>
#include <string.h>

static void copy_field(const char *src, size_t len, char *dst, size_t cap) {
    if (!dst || cap == 0) return;
    size_t n = len < cap - 1 ? len : cap - 1;
    if (src && n) memcpy(dst, src, n);
    dst[n] = 0;
}

static void build_filter(const char *csv, size_t len, char *filter, size_t cap) {
    // "Supported files\0*.svg;*.dxf;...\0All files\0*.*\0\0"
    filter[0] = 0;
    size_t used = 0;
    const char *label = "Supported files";
    size_t ll = strlen(label);
    if (ll + 1 < cap) { memcpy(filter + used, label, ll); used += ll; filter[used++] = 0; }
    if (csv && len) {
        int first = 1;
        for (size_t i = 0; i <= len; i++) {
            if (i == len || csv[i] == ',') {
                if (!first && used + 2 < cap) filter[used++] = ';';
                if (used + 2 < cap) { filter[used++] = '*'; filter[used++] = '.'; }
                first = 0;
            } else if (csv[i] != ' ' && csv[i] != '.' && csv[i] != '*' && used + 1 < cap) {
                filter[used++] = csv[i];
            }
        }
    }
    if (used + 1 < cap) filter[used++] = 0;
    const char *all = "All files";
    size_t al = strlen(all);
    if (used + al + 7 < cap) {
        memcpy(filter + used, all, al + 1); used += al + 1;
        memcpy(filter + used, "*.*", 4); used += 4;
        filter[used++] = 0;
    }
    filter[used] = 0;
}

static int run_dialog(int save, const char *title, size_t title_len, const char *def, size_t def_len, const char *exts, size_t exts_len, char *out, size_t cap) {
    if (!out || cap == 0) return -2;
    char titlez[512], defz[512], filter[2048], file[32768];
    copy_field(title, title_len, titlez, sizeof titlez);
    copy_field(def, def_len, defz, sizeof defz);
    build_filter(exts, exts_len, filter, sizeof filter);
    file[0] = 0;
    if (save && defz[0]) copy_field(defz, strlen(defz), file, sizeof file);
    OPENFILENAMEA ofn;
    ZeroMemory(&ofn, sizeof ofn);
    ofn.lStructSize = sizeof ofn;
    ofn.hwndOwner = GetActiveWindow();
    ofn.lpstrFilter = filter;
    ofn.nFilterIndex = 1;
    ofn.lpstrFile = file;
    ofn.nMaxFile = (DWORD)sizeof file;
    ofn.lpstrTitle = titlez[0] ? titlez : NULL;
    ofn.Flags = OFN_EXPLORER | OFN_NOCHANGEDIR | (save ? (OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST) : (OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST));
    BOOL ok = save ? GetSaveFileNameA(&ofn) : GetOpenFileNameA(&ofn);
    if (!ok) return CommDlgExtendedError() == 0 ? 0 : -4;
    size_t n = strlen(file);
    if (n + 1 > cap) return -3;
    memcpy(out, file, n + 1);
    return 1;
}

int cutline_dialog_open(const char *title, size_t title_len, const char *exts, size_t exts_len, char *out, size_t cap) {
    return run_dialog(0, title, title_len, NULL, 0, exts, exts_len, out, cap);
}

int cutline_dialog_save(const char *title, size_t title_len, const char *default_name, size_t default_len, const char *exts, size_t exts_len, char *out, size_t cap) {
    return run_dialog(1, title, title_len, default_name, default_len, exts, exts_len, out, cap);
}
