#import <AppKit/AppKit.h>
#include <unistd.h>

void daisy_leave(uint32_t code) { _exit((int)code); }
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/message.h>
#include <pthread.h>
#include <stdint.h>

extern uint64_t blood_ui_post_event(uint64_t host, uint64_t kind, uint64_t mods, int64_t a, int64_t b);

static pthread_mutex_t g_mu = PTHREAD_MUTEX_INITIALIZER;
static NSMutableArray<NSArray *> *g_inbox; // @[kind, status, NSData]
static uint64_t g_host;

void daisy_host(uint64_t host) { g_host = host; }

void daisy_deliver(uint32_t kind, uint32_t status, const void *bytes, size_t len) {
    @autoreleasepool {
        NSData *d = [NSData dataWithBytes:bytes length:len];
        pthread_mutex_lock(&g_mu);
        if (!g_inbox) g_inbox = [NSMutableArray array];
        [g_inbox addObject:@[@(kind), @(status), d]];
        pthread_mutex_unlock(&g_mu);
        if (g_host) blood_ui_post_event(g_host, 0x4100u, 0, 0, 0);
    }
}

// Kind of the oldest message in the low half, its status in the high half. 0 when empty.
uint64_t daisy_inbox_peek(void) {
    uint64_t r = 0;
    pthread_mutex_lock(&g_mu);
    if (g_inbox.count) r = [g_inbox[0][0] unsignedIntValue] | ((uint64_t)[g_inbox[0][1] unsignedIntValue] << 32);
    pthread_mutex_unlock(&g_mu);
    return r;
}

static uint64_t copy_out(NSData *d, uint8_t *out, size_t cap) {
    if (d.length && d.length <= cap) memcpy(out, d.bytes, d.length);
    return d.length;
}

// Copies and removes the oldest message, or only returns its length when `out` is too small.
uint64_t daisy_inbox_take(uint8_t *out, size_t cap) {
    @autoreleasepool {
        pthread_mutex_lock(&g_mu);
        NSData *d = g_inbox.count ? g_inbox[0][2] : nil;
        uint64_t n = copy_out(d, out, cap);
        if (d && n <= cap) [g_inbox removeObjectAtIndex:0];
        pthread_mutex_unlock(&g_mu);
        return n;
    }
}

static NSString *str(const uint8_t *p, size_t n) {
    return [[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding] ?: @"";
}

// Pasteboard ------------------------------------------------------------------------------------

static NSString *const kFragment = @"app.daisynotes.fragment.v2";

@interface DaisyRun : NSObject
@property NSRange range;
@property uint32_t bits;
@end
@implementation DaisyRun
@end

// `runs` holds triples: UTF-16 start, UTF-16 length, then bold 1, italic 2, underline 4, strike 8.
void daisy_clip_write(const uint8_t *text, size_t text_len, const uint8_t *json, size_t json_len, const uint32_t *runs, size_t runs_len) {
    @autoreleasepool {
        NSString *s = str(text, text_len);
        NSMutableAttributedString *a = [[NSMutableAttributedString alloc] initWithString:s attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:13]}];
        for (size_t i = 0; i + 2 < runs_len; i += 3) {
            NSRange r = NSMakeRange(runs[i], runs[i + 1]);
            uint32_t b = runs[i + 2];
            if (NSMaxRange(r) > s.length) continue;
            NSFontDescriptorSymbolicTraits t = (b & 1 ? NSFontDescriptorTraitBold : 0) | (b & 2 ? NSFontDescriptorTraitItalic : 0);
            if (t) {
                NSFont *f = [NSFont systemFontOfSize:13];
                NSFont *styled = [NSFont fontWithDescriptor:[f.fontDescriptor fontDescriptorWithSymbolicTraits:t] size:13];
                if (styled) [a addAttribute:NSFontAttributeName value:styled range:r];
            }
            if (b & 4) [a addAttribute:NSUnderlineStyleAttributeName value:@1 range:r];
            if (b & 8) [a addAttribute:NSStrikethroughStyleAttributeName value:@1 range:r];
        }
        NSPasteboard *pb = NSPasteboard.generalPasteboard;
        [pb clearContents];
        [pb setString:s forType:NSPasteboardTypeString];
        [pb setString:str(json, json_len) forType:kFragment];
        NSData *rtf = [a RTFFromRange:NSMakeRange(0, a.length) documentAttributes:@{}];
        if (rtf) [pb setData:rtf forType:NSPasteboardTypeRTF];
    }
}

static void json_str(NSMutableString *out, NSString *s) {
    NSData *d = [NSJSONSerialization dataWithJSONObject:s options:NSJSONWritingFragmentsAllowed error:nil];
    [out appendString:[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]];
}

// Rich text from another app, as a fragment of ours.
static NSData *fragment_from(NSAttributedString *a) {
    NSString *text = a.string;
    NSMutableString *spans = [NSMutableString string];
    __block NSUInteger at16 = 0, at8 = 0;
    NSUInteger (^bytes)(NSUInteger) = ^(NSUInteger to) {
        at8 += [[text substringWithRange:NSMakeRange(at16, to - at16)] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        at16 = to;
        return at8;
    };
    [a enumerateAttributesInRange:NSMakeRange(0, a.length) options:0 usingBlock:^(NSDictionary *at, NSRange r, BOOL *stop) {
        (void)stop;
        NSFontDescriptorSymbolicTraits t = [(NSFont *)at[NSFontAttributeName] fontDescriptor].symbolicTraits;
        NSUInteger from = bytes(r.location), to = bytes(NSMaxRange(r));
        BOOL b = (t & NSFontDescriptorTraitBold) != 0, i = (t & NSFontDescriptorTraitItalic) != 0;
        BOOL u = [at[NSUnderlineStyleAttributeName] intValue] != 0 && !at[NSLinkAttributeName];
        BOOL k = [at[NSStrikethroughStyleAttributeName] intValue] != 0;
        if (!(b || i || u || k)) return;
        [spans appendFormat:@"%@{\"start\":%lu,\"end\":%lu%@%@%@%@}", spans.length ? @"," : @"", (unsigned long)from, (unsigned long)to,
            b ? @",\"bold\":true" : @"", i ? @",\"italic\":true" : @"", u ? @",\"underline\":true" : @"", k ? @",\"strike\":true" : @""];
    }];
    NSMutableString *out = [NSMutableString stringWithString:@"{\"v\":1,\"text\":"];
    json_str(out, text);
    [out appendFormat:@",\"spans\":[%@]}", spans];
    return [out dataUsingEncoding:NSUTF8StringEncoding];
}

// 0 our fragment, 1 a picture as PNG or JPEG, 2 rich text as a fragment, 3 plain text.
uint64_t daisy_clip_read(uint32_t kind, uint8_t *out, size_t cap) {
    @autoreleasepool {
        NSPasteboard *pb = NSPasteboard.generalPasteboard;
        NSData *d = nil;
        if (kind == 0) d = [[pb stringForType:kFragment] dataUsingEncoding:NSUTF8StringEncoding];
        if (kind == 1) {
            // Words copied from a web page or Office often carry a picture of themselves.
            BOOL words = [pb stringForType:NSPasteboardTypeString].length > 0;
            NSURL *u = [[pb readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES, NSPasteboardURLReadingContentsConformToTypesKey: @[UTTypeImage.identifier]}] firstObject];
            if (u) d = [NSData dataWithContentsOfURL:u];
            else if (!words) {
                d = [pb dataForType:NSPasteboardTypePNG];
                if (!d) d = [pb dataForType:@"public.jpeg"];
                NSData *tiff = d ? nil : [pb dataForType:NSPasteboardTypeTIFF];
                if (tiff) d = [[NSBitmapImageRep imageRepWithData:tiff] representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            }
        }
        if (kind == 2) {
            NSData *rtf = [pb dataForType:NSPasteboardTypeRTF];
            NSAttributedString *a = rtf ? [[NSAttributedString alloc] initWithRTF:rtf documentAttributes:nil] : nil;
            if (a.length) d = fragment_from(a);
        }
        if (kind == 3) d = [[pb stringForType:NSPasteboardTypeString] dataUsingEncoding:NSUTF8StringEncoding];
        return d ? copy_out(d, out, cap) : 0;
    }
}

// Pictures ----------------------------------------------------------------------------------------

// Decodes to premultiplied RGBA at most `max` pixels on a side. Returns width << 32 | height, and
// fills `out` when it is big enough.
uint64_t daisy_picture(const uint8_t *bytes, size_t len, uint32_t max, uint8_t *out, size_t cap) {
    @autoreleasepool {
        NSData *d = [NSData dataWithBytesNoCopy:(void *)bytes length:len freeWhenDone:NO];
        CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)d, NULL);
        if (!src) return 0;
        NSDictionary *o = @{(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES, (id)kCGImageSourceCreateThumbnailWithTransform: @YES, (id)kCGImageSourceThumbnailMaxPixelSize: @(max)};
        CGImageRef img = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)o);
        CFRelease(src);
        if (!img) return 0;
        size_t w = CGImageGetWidth(img), h = CGImageGetHeight(img);
        if (w * h * 4 <= cap) {
            memset(out, 0, w * h * 4);
            CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            CGContextRef c = CGBitmapContextCreate(out, w, h, 8, w * 4, cs, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
            if (c) CGContextDrawImage(c, CGRectMake(0, 0, w, h), img);
            CGContextRelease(c);
            CGColorSpaceRelease(cs);
        }
        CGImageRelease(img);
        return ((uint64_t)w << 32) | h;
    }
}

// Menus -------------------------------------------------------------------------------------------

static uint32_t g_commands[64];
static uint32_t g_command_n;

@interface DaisyMenu : NSObject
@end
@implementation DaisyMenu
- (void)pick:(NSMenuItem *)item {
    if (g_command_n < 64) g_commands[g_command_n++] = (uint32_t)item.tag;
    if (g_host) blood_ui_post_event(g_host, 0x4100u, 0, 0, 0);
}
@end

// Adds `title` to the menu called `menu`, making the menu if needed. `key` may start with ^ for
// Shift. An empty title is a separator.
void daisy_menu_add(const uint8_t *menu, size_t menu_len, const uint8_t *title, size_t title_len, const uint8_t *key, size_t key_len, uint32_t command) {
    @autoreleasepool {
        static DaisyMenu *target;
        if (!target) target = [DaisyMenu new];
        NSMenu *bar = NSApp.mainMenu;
        if (!bar) return;
        NSString *name = str(menu, menu_len);
        NSMenu *m = nil;
        NSInteger at = 0;
        if (name.length == 0) { m = bar.itemArray.firstObject.submenu; at = 0; }
        for (NSMenuItem *i in bar.itemArray) if (!m && [i.submenu.title isEqualToString:name]) m = i.submenu;
        if (!m) {
            m = [[NSMenu alloc] initWithTitle:name];
            NSMenuItem *top = [NSMenuItem new];
            top.submenu = m;
            NSInteger where = [name isEqualToString:@"File"] ? 1 : MAX(1, bar.numberOfItems - 2);
            [bar insertItem:top atIndex:MIN(where, bar.numberOfItems)];
        }
        NSMenuItem *item = title_len ? [[NSMenuItem alloc] initWithTitle:str(title, title_len) action:@selector(pick:) keyEquivalent:@""] : [NSMenuItem separatorItem];
        if (title_len) {
            NSString *k = str(key, key_len);
            if ([k hasPrefix:@"^"] && k.length > 1) {
                item.keyEquivalent = [k substringFromIndex:1];
                item.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
            } else item.keyEquivalent = k;
            item.target = target;
            item.tag = command;
        }
        if (name.length == 0) { while (at < m.numberOfItems && m.itemArray[at].target == target) at++; [m insertItem:item atIndex:at]; } else [m addItem:item];
    }
}
uint32_t daisy_menu_next(void) {
    if (!g_command_n) return 0;
    uint32_t c = g_commands[0];
    memmove(g_commands, g_commands + 1, --g_command_n * sizeof *g_commands);
    return c;
}

// The rest ----------------------------------------------------------------------------------------

// Asks where to save, then writes. Returns 1 when written, 0 when cancelled, 2 when it failed.
uint32_t daisy_save_as(const uint8_t *name, size_t name_len, const uint8_t *data, size_t len) {
    @autoreleasepool {
        NSSavePanel *p = [NSSavePanel savePanel];
        p.nameFieldStringValue = str(name, name_len);
        if ([p runModal] != NSModalResponseOK || !p.URL) return 0;
        return [[NSData dataWithBytes:data length:len] writeToURL:p.URL options:NSDataWritingAtomic error:nil] ? 1 : 2;
    }
}

uint64_t daisy_resources(uint8_t *out, size_t cap) {
    @autoreleasepool { return copy_out([NSBundle.mainBundle.resourcePath dataUsingEncoding:NSUTF8StringEncoding], out, cap); }
}
void daisy_open_url(const uint8_t *url, size_t len) {
    @autoreleasepool {
        NSURL *u = [NSURL URLWithString:str(url, len)];
        if ([u.scheme isEqualToString:@"https"]) [NSWorkspace.sharedWorkspace openURL:u];
    }
}
uint32_t daisy_reduce_motion(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }
uint32_t daisy_system_dark(void) {
    @autoreleasepool { return [[NSUserDefaults.standardUserDefaults stringForKey:@"AppleInterfaceStyle"] isEqualToString:@"Dark"]; }
}

// Sparkle is only there inside the app bundle; elsewhere both of these do nothing.
static id g_sparkle;
void daisy_updates_start(void) {
    @autoreleasepool {
        if (g_sparkle || ![NSBundle.mainBundle.bundlePath hasSuffix:@".app"]) return;
        [[NSBundle bundleWithPath:[NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"Sparkle.framework"]] load];
        Class c = NSClassFromString(@"SPUStandardUpdaterController");
        if (c) g_sparkle = ((id (*)(id, SEL, BOOL, id, id))objc_msgSend)([c alloc], NSSelectorFromString(@"initWithStartingUpdater:updaterDelegate:userDriverDelegate:"), YES, nil, nil);
    }
}
uint32_t daisy_updates_check(void) {
    if (!g_sparkle) return 0;
    ((void (*)(id, SEL, id))objc_msgSend)(g_sparkle, NSSelectorFromString(@"checkForUpdates:"), nil);
    return 1;
}
