// Native open/save panels for Cutline on macOS.
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <stddef.h>
#include <string.h>

static NSArray<NSString *> *extensions_from(const char *csv, size_t len) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    if (!csv || len == 0) return out;
    NSString *s = [[NSString alloc] initWithBytes:csv length:len encoding:NSUTF8StringEncoding];
    if (!s) return out;
    for (NSString *part in [s componentsSeparatedByString:@","]) {
        NSString *t = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (t.length > 0 && ![t containsString:@"/"] && ![t containsString:@"."]) [out addObject:t];
    }
    return out;
}

static NSString *string_from(const char *bytes, size_t len) {
    if (!bytes || len == 0) return @"";
    NSString *s = [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding];
    return s ?: @"";
}

static int copy_path(NSURL *url, char *out, size_t cap) {
    if (!url || !out || cap == 0) return -2;
    const char *path = url.path.UTF8String;
    if (!path) return -2;
    size_t n = strlen(path);
    if (n + 1 > cap) return -3;
    memcpy(out, path, n + 1);
    return 1;
}

int cutline_dialog_open(const char *title, size_t title_len, const char *exts, size_t exts_len, char *out, size_t cap) {
    @autoreleasepool {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.canChooseFiles = YES;
        panel.canChooseDirectories = NO;
        panel.allowsMultipleSelection = NO;
        panel.title = string_from(title, title_len);
        NSArray<NSString *> *types = extensions_from(exts, exts_len);
        if (types.count > 0) panel.allowedFileTypes = types;
        if ([panel runModal] != NSModalResponseOK) return 0;
        return copy_path(panel.URL, out, cap);
    }
}

int cutline_dialog_save(const char *title, size_t title_len, const char *default_name, size_t default_len, const char *exts, size_t exts_len, char *out, size_t cap) {
    @autoreleasepool {
        NSSavePanel *panel = [NSSavePanel savePanel];
        panel.title = string_from(title, title_len);
        panel.nameFieldStringValue = string_from(default_name, default_len);
        NSArray<NSString *> *types = extensions_from(exts, exts_len);
        if (types.count > 0) panel.allowedFileTypes = types;
        if ([panel runModal] != NSModalResponseOK) return 0;
        return copy_path(panel.URL, out, cap);
    }
}
