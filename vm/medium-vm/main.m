// medium-vm: boots the Medium Linux VM with libkrun and shows its display in a Mac window.
// The VM's virtio-gpu scanout arrives through libkrun's display backend; keyboard and pointer
// go back as two virtio-input devices. Replaces krunkit for Path B (one window per VM).
//
//   medium-vm --disk disk.qcow2 [--disk seed.iso] --firmware KRUN_EFI.silent.fd
//             [--net unixgram-socket --mac aa:bb:..] [--share tag=/path]... [--console log]
//             [--cpus 4] [--memory 4096] [--width 1280 --height 800] [--title Medium] [--headless yes]
// SIGTERM (or closing the window) powers the guest off; the process exits once it has stopped.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <fcntl.h>
#include <pthread.h>
#include <unistd.h>
#include "libkrun.h"
#include "libkrun_display.h"
#include "libkrun_input.h"
#include "keymap.h"

// ---------------------------------------------------------------- display

typedef struct {
    uint32_t width, height, format;
    uint8_t *buffer;
    size_t size;
} Scanout;

static Scanout g_scanout;
static CALayer *g_layer;
static pthread_mutex_t g_frame_lock = PTHREAD_MUTEX_INITIALIZER;
static NSData *g_pending_frame;          // latest frame not yet shown, set on the GPU thread
static uint32_t g_pending_w, g_pending_h, g_pending_fmt;
static bool g_present_scheduled;

static CGBitmapInfo bitmap_info(uint32_t fmt) {
    switch (fmt) {
    case KRUN_DISPLAY_FORMAT_B8G8R8A8_UNORM:
    case KRUN_DISPLAY_FORMAT_B8G8R8X8_UNORM:
        return kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst;
    case KRUN_DISPLAY_FORMAT_A8R8G8B8_UNORM:
    case KRUN_DISPLAY_FORMAT_X8R8G8B8_UNORM:
        return kCGBitmapByteOrder32Big | kCGImageAlphaNoneSkipFirst;
    case KRUN_DISPLAY_FORMAT_R8G8B8A8_UNORM:
    case KRUN_DISPLAY_FORMAT_R8G8B8X8_UNORM:
        return kCGBitmapByteOrder32Big | kCGImageAlphaNoneSkipLast;
    default: // A8B8G8R8 / X8B8G8R8: bytes A,B,G,R
        return kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipLast;
    }
}

static void show_pending_frame(void) {
    pthread_mutex_lock(&g_frame_lock);
    NSData *data = g_pending_frame;
    uint32_t w = g_pending_w, h = g_pending_h, fmt = g_pending_fmt;
    g_pending_frame = nil;
    g_present_scheduled = false;
    pthread_mutex_unlock(&g_frame_lock);
    if (!data) return;
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef img = CGImageCreate(w, h, 8, 32, w * 4, cs, bitmap_info(fmt), provider, NULL, false,
                                   kCGRenderingIntentDefault);
    static const char *dump;
    static CGImageRef last_img;
    if (!dump) {
        dump = getenv("MEDIUM_VM_DUMP") ?: "";
        if (*dump) // debug: write the latest frame as PNG every 2 s when it changed
            [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *t) {
                if (!last_img) return;
                NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:last_img];
                [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(dump) atomically:YES];
                CGImageRelease(last_img);
                last_img = NULL;
            }];
    }
    if (*dump) { CGImageRelease(last_img); last_img = CGImageRetain(img); }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    g_layer.contents = (__bridge id)img;
    [CATransaction commit];
    CGImageRelease(img);
    CGColorSpaceRelease(cs);
    CGDataProviderRelease(provider);
}

static int32_t disp_configure(void *inst, uint32_t id, uint32_t dw, uint32_t dh, uint32_t w, uint32_t h,
                              uint32_t fmt) {
    if (id != 0) return KRUN_DISPLAY_ERR_INVALID_SCANOUT_ID;
    free(g_scanout.buffer);
    g_scanout = (Scanout){w, h, fmt, calloc((size_t)w * h, 4), (size_t)w * h * 4};
    return g_scanout.buffer ? 0 : KRUN_DISPLAY_ERR_INTERNAL;
}

static int32_t disp_disable(void *inst, uint32_t id) {
    if (id != 0) return KRUN_DISPLAY_ERR_INVALID_SCANOUT_ID;
    free(g_scanout.buffer);
    g_scanout = (Scanout){0};
    dispatch_async(dispatch_get_main_queue(), ^{ g_layer.contents = nil; });
    return 0;
}

static int32_t disp_alloc(void *inst, uint32_t id, uint8_t **buffer, size_t *size) {
    if (id != 0 || !g_scanout.buffer) return KRUN_DISPLAY_ERR_INVALID_SCANOUT_ID;
    *buffer = g_scanout.buffer;
    *size = g_scanout.size;
    return 0; // one buffer: present copies it out before returning
}

static int32_t disp_present(void *inst, uint32_t id, uint32_t frame, const struct krun_rect *damage) {
    if (id != 0 || !g_scanout.buffer) return KRUN_DISPLAY_ERR_INVALID_SCANOUT_ID;
    NSData *copy = [NSData dataWithBytes:g_scanout.buffer length:g_scanout.size];
    pthread_mutex_lock(&g_frame_lock);
    g_pending_frame = copy; // a frame the main thread has not shown yet is simply replaced
    g_pending_w = g_scanout.width; g_pending_h = g_scanout.height; g_pending_fmt = g_scanout.format;
    bool schedule = !g_present_scheduled;
    g_present_scheduled = true;
    pthread_mutex_unlock(&g_frame_lock);
    if (schedule) dispatch_async(dispatch_get_main_queue(), ^{ show_pending_frame(); });
    return 0;
}

// ---------------------------------------------------------------- input

#define EV_SYN 0x00
#define EV_KEY 0x01
#define EV_REL 0x02
#define EV_ABS 0x03
#define BTN_LEFT 0x110
#define BTN_RIGHT 0x111
#define BTN_MIDDLE 0x112
#define REL_HWHEEL 0x06
#define REL_WHEEL 0x08
#define ABS_MAX 32767

typedef struct {
    const char *name;
    uint16_t product;
    bool pointer;
    pthread_mutex_t lock;
    struct krun_input_event queue[1024];
    unsigned head, tail;
    int pipe_r, pipe_w;
} InputDevice;

static InputDevice g_keyboard = {.name = "Medium Keyboard", .product = 1, .pointer = false};
static InputDevice g_tablet = {.name = "Medium Tablet", .product = 2, .pointer = true};

static void input_init(InputDevice *d) {
    int fds[2];
    pipe(fds);
    fcntl(fds[0], F_SETFL, O_NONBLOCK);
    fcntl(fds[1], F_SETFL, O_NONBLOCK);
    d->pipe_r = fds[0];
    d->pipe_w = fds[1];
    pthread_mutex_init(&d->lock, NULL);
}

static void input_push(InputDevice *d, uint16_t type, uint16_t code, int32_t value) {
    pthread_mutex_lock(&d->lock);
    unsigned next = (d->tail + 1) % 1024;
    if (next != d->head) { // full queue drops the event
        d->queue[d->tail] = (struct krun_input_event){type, code, (uint32_t)value};
        d->tail = next;
        char b = 1;
        write(d->pipe_w, &b, 1);
    }
    pthread_mutex_unlock(&d->lock);
}

static void input_sync(InputDevice *d) { input_push(d, EV_SYN, 0, 0); }

static int32_t in_create(void **instance, const void *userdata, const void *reserved) {
    *instance = (void *)userdata;
    return 0;
}

static int in_ready_fd(void *inst) { return ((InputDevice *)inst)->pipe_r; }

static int32_t in_next(void *inst, struct krun_input_event *out) {
    InputDevice *d = inst;
    pthread_mutex_lock(&d->lock);
    int32_t got = 0;
    if (d->head != d->tail) {
        *out = d->queue[d->head];
        d->head = (d->head + 1) % 1024;
        got = 1;
    } else {
        char buf[256]; // drained under the lock, so a push cannot slip between check and drain
        while (read(d->pipe_r, buf, sizeof buf) > 0) {}
    }
    pthread_mutex_unlock(&d->lock);
    return got;
}

static int32_t in_name(void *inst, uint8_t *buf, size_t len) {
    const char *n = ((InputDevice *)inst)->name;
    size_t l = MIN(strlen(n), len);
    memcpy(buf, n, l);
    return (int32_t)l;
}

static int32_t in_serial(void *inst, uint8_t *buf, size_t len) { return 0; }

static int32_t in_ids(void *inst, struct krun_input_device_ids *ids) {
    *ids = (struct krun_input_device_ids){.bustype = 0x06, .vendor = 0x4d45, // "ME"
                                          .product = ((InputDevice *)inst)->product, .version = 1};
    return 0;
}

static void set_bit(uint8_t *bm, unsigned bit) { bm[bit / 8] |= 1u << (bit % 8); }

static int32_t in_caps(void *inst, uint8_t type, uint8_t *bm, size_t len) {
    InputDevice *d = inst;
    memset(bm, 0, len);
    unsigned top = 0;
#define SET(b) do { if ((b) / 8 < len) { set_bit(bm, (b)); top = MAX(top, (b) / 8 + 1); } } while (0)
    if (!d->pointer && type == EV_KEY) {
        for (unsigned i = 0; i < 128; i++) if (mac_to_linux_key[i]) SET(mac_to_linux_key[i]);
    } else if (d->pointer && type == EV_KEY) {
        SET(BTN_LEFT); SET(BTN_RIGHT); SET(BTN_MIDDLE);
    } else if (d->pointer && type == EV_ABS) {
        SET(0); SET(1);
    } else if (d->pointer && type == EV_REL) {
        SET(REL_HWHEEL); SET(REL_WHEEL);
    }
#undef SET
    return (int32_t)top;
}

static int32_t in_abs(void *inst, uint8_t axis, struct krun_input_absinfo *info) {
    *info = (struct krun_input_absinfo){.min = 0, .max = ABS_MAX};
    return 0;
}

static int32_t in_props(void *inst, uint8_t *bm, size_t len) {
    memset(bm, 0, len);
    return 0;
}

static void add_input_device(uint32_t ctx, InputDevice *d) {
    input_init(d);
    struct krun_input_config cfg = {0};
    cfg.features = KRUN_INPUT_CONFIG_FEATURE_QUERY;
    cfg.create_userdata = d;
    cfg.create = in_create;
    cfg.vtable = (struct krun_input_config_vtable){.query_device_name = in_name, .query_serial_name = in_serial,
                                                   .query_device_ids = in_ids, .query_event_capabilities = in_caps,
                                                   .query_abs_info = in_abs, .query_properties = in_props};
    struct krun_input_event_provider ev = {0};
    ev.features = KRUN_INPUT_EVENT_PROVIDER_FEATURE_QUEUE;
    ev.create_userdata = d;
    ev.create = in_create;
    ev.vtable = (struct krun_input_event_provider_vtable){.get_ready_efd = in_ready_fd, .next_event = in_next};
    if (krun_add_input_device(ctx, &cfg, sizeof cfg, &ev, sizeof ev) < 0) {
        fprintf(stderr, "medium-vm: could not add input device %s\n", d->name);
        exit(1);
    }
}

// ---------------------------------------------------------------- window

static int g_shutdown_fd = -1;

@interface VMView : NSView
@end

@implementation VMView {
    BOOL _down[128];
}
// Keys that are held while another window comes in front are let go there: the guest would keep them down.
- (void)releaseKeys {
    for (int i = 0; i < 128; i++) {
        if (!_down[i]) continue;
        _down[i] = NO;
        input_push(&g_keyboard, EV_KEY, mac_to_linux_key[i], 0);
    }
    input_sync(&g_keyboard);
}
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)wantsUpdateLayer { return YES; }

- (void)key:(NSEvent *)e down:(BOOL)down {
    if (e.keyCode >= 128 || !mac_to_linux_key[e.keyCode]) return;
    _down[e.keyCode] = down;
    input_push(&g_keyboard, EV_KEY, mac_to_linux_key[e.keyCode], down ? (e.isARepeat ? 2 : 1) : 0);
    input_sync(&g_keyboard);
}
- (void)keyDown:(NSEvent *)e {
    if ((e.modifierFlags & NSEventModifierFlagCommand) && e.keyCode == 0x0C) { // ⌘Q stays with the Mac
        [NSApp terminate:nil];
        return;
    }
    [self key:e down:YES];
}
- (void)keyUp:(NSEvent *)e { [self key:e down:NO]; }
- (void)flagsChanged:(NSEvent *)e {
    NSEventModifierFlags flag = 0;
    switch (e.keyCode) {
    case 0x38: case 0x3C: flag = NSEventModifierFlagShift; break;
    case 0x3B: case 0x3E: flag = NSEventModifierFlagControl; break;
    case 0x3A: case 0x3D: flag = NSEventModifierFlagOption; break;
    case 0x37: case 0x36: flag = NSEventModifierFlagCommand; break;
    case 0x39: flag = NSEventModifierFlagCapsLock; break;
    default: return;
    }
    BOOL down = (e.modifierFlags & flag) != 0;
    if (e.keyCode == 0x39) { // Caps Lock reports only state changes: send a full press
        [self key:e down:YES];
        [self key:e down:NO];
        return;
    }
    [self key:e down:down];
}

// Maps a point in the view to the guest's absolute range, inside the aspect-fit image.
- (void)pointer:(NSEvent *)e {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    NSRect b = self.bounds;
    pthread_mutex_lock(&g_frame_lock);
    double gw = g_pending_w ? g_pending_w : 16, gh = g_pending_h ? g_pending_h : 10;
    pthread_mutex_unlock(&g_frame_lock);
    double scale = MIN(b.size.width / gw, b.size.height / gh);
    double iw = gw * scale, ih = gh * scale;
    double x = (p.x - (b.size.width - iw) / 2) / iw;
    double y = 1.0 - (p.y - (b.size.height - ih) / 2) / ih;
    x = MIN(MAX(x, 0), 1); y = MIN(MAX(y, 0), 1);
    input_push(&g_tablet, EV_ABS, 0, (int32_t)(x * ABS_MAX));
    input_push(&g_tablet, EV_ABS, 1, (int32_t)(y * ABS_MAX));
}
- (void)button:(uint16_t)btn event:(NSEvent *)e down:(BOOL)down {
    [self pointer:e];
    input_push(&g_tablet, EV_KEY, btn, down);
    input_sync(&g_tablet);
}
- (void)mouseMoved:(NSEvent *)e { [self pointer:e]; input_sync(&g_tablet); }
- (void)mouseDragged:(NSEvent *)e { [self mouseMoved:e]; }
- (void)rightMouseDragged:(NSEvent *)e { [self mouseMoved:e]; }
- (void)otherMouseDragged:(NSEvent *)e { [self mouseMoved:e]; }
- (void)mouseDown:(NSEvent *)e { [self button:BTN_LEFT event:e down:YES]; }
- (void)mouseUp:(NSEvent *)e { [self button:BTN_LEFT event:e down:NO]; }
- (void)rightMouseDown:(NSEvent *)e { [self button:BTN_RIGHT event:e down:YES]; }
- (void)rightMouseUp:(NSEvent *)e { [self button:BTN_RIGHT event:e down:NO]; }
- (void)otherMouseDown:(NSEvent *)e { [self button:BTN_MIDDLE event:e down:YES]; }
- (void)otherMouseUp:(NSEvent *)e { [self button:BTN_MIDDLE event:e down:NO]; }
- (void)scrollWheel:(NSEvent *)e {
    static double accY, accX; // trackpads send fractions; Linux wants whole notches
    accY += e.hasPreciseScrollingDeltas ? e.scrollingDeltaY / 10.0 : e.scrollingDeltaY;
    accX += e.hasPreciseScrollingDeltas ? e.scrollingDeltaX / 10.0 : e.scrollingDeltaX;
    int y = (int)accY, x = (int)accX;
    if (!y && !x) return;
    accY -= y; accX -= x;
    if (y) input_push(&g_tablet, EV_REL, REL_WHEEL, y);
    if (x) input_push(&g_tablet, EV_REL, REL_HWHEEL, -x);
    input_sync(&g_tablet);
}
@end

@interface AppDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property NSWindow *window;
@end

@implementation AppDelegate
- (void)windowDidResignKey:(NSNotification *)n { [(VMView *)self.window.contentView releaseKeys]; }
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app { return YES; }
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
    // Ask the guest to power off; krun_start_enter's thread exits the process when it has.
    if (g_shutdown_fd >= 0) {
        uint64_t one = 1;
        write(g_shutdown_fd, &one, sizeof one);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ exit(0); });
        self.window.title = @"Wird beendet …";
        return NSTerminateCancel;
    }
    return NSTerminateNow;
}
@end

// ---------------------------------------------------------------- main

static void die(const char *what) {
    fprintf(stderr, "medium-vm: %s failed\n", what);
    exit(1);
}

static bool parse_mac(const char *s, uint8_t mac[6]) {
    unsigned v[6];
    if (sscanf(s, "%x:%x:%x:%x:%x:%x", &v[0], &v[1], &v[2], &v[3], &v[4], &v[5]) != 6) return false;
    for (int i = 0; i < 6; i++) mac[i] = (uint8_t)v[i];
    return true;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        const char *firmware = NULL, *net = NULL, *console = NULL, *title = "Medium";
        const char *disks[8]; int ndisks = 0;
        const char *shares[8]; int nshares = 0;
        uint8_t mac[6] = {0x5a, 0x94, 0xef, 0xe4, 0x0c, 0xee};
        int cpus = 4, memory = 4096, width = 1280, height = 800;
        bool headless = false;
        for (int i = 1; i < argc; i += 2) {
            const char *a = argv[i], *v = i + 1 < argc ? argv[i + 1] : NULL;
            if (!v) { fprintf(stderr, "medium-vm: %s needs a value\n", a); return 2; }
            if (!strcmp(a, "--disk") && ndisks < 8) disks[ndisks++] = v;
            else if (!strcmp(a, "--share") && nshares < 8) shares[nshares++] = v;
            else if (!strcmp(a, "--firmware")) firmware = v;
            else if (!strcmp(a, "--net")) net = v;
            else if (!strcmp(a, "--mac")) { if (!parse_mac(v, mac)) { fprintf(stderr, "bad --mac\n"); return 2; } }
            else if (!strcmp(a, "--console")) console = v;
            else if (!strcmp(a, "--title")) title = v;
            else if (!strcmp(a, "--headless")) headless = !strcmp(v, "yes");
            else if (!strcmp(a, "--cpus")) cpus = atoi(v);
            else if (!strcmp(a, "--memory")) memory = atoi(v);
            else if (!strcmp(a, "--width")) width = atoi(v);
            else if (!strcmp(a, "--height")) height = atoi(v);
            else { fprintf(stderr, "medium-vm: unknown option %s\n", a); return 2; }
        }
        if (!firmware || !ndisks) { fprintf(stderr, "medium-vm: --firmware and --disk are required\n"); return 2; }

        krun_init_log(STDERR_FILENO, 2 /* warn */, KRUN_LOG_STYLE_AUTO, 0);
        int32_t ctx = krun_create_ctx();
        if (ctx < 0) die("krun_create_ctx");
        if (krun_set_firmware(ctx, firmware) < 0) die("krun_set_firmware");
        if (krun_set_vm_config(ctx, cpus, memory) < 0) die("krun_set_vm_config");

        // Same GPU setup as our patched krunkit: Venus only, render server in a thread,
        // sync + async fence callbacks (libkrun never polls virglrenderer).
        uint32_t virgl = (1 << 6) | (1 << 7) | 2 | (1 << 8) | (1 << 9);
        uint64_t rounded = ((uint64_t)memory / 1024 + 1) * 1024;
        uint64_t vram = (63488 - rounded) * 1024 * 1024;
        uint64_t phys = NSProcessInfo.processInfo.physicalMemory;
        if (krun_set_gpu_options2(ctx, virgl, MIN(vram, phys)) < 0) die("krun_set_gpu_options2");

        if (!headless) {
        if (krun_add_display(ctx, width, height) < 0) die("krun_add_display");
        struct krun_display_backend disp = {0};
        disp.features = KRUN_DISPLAY_FEATURE_BASIC_FRAMEBUFFER;
        disp.vtable.basic_framebuffer = (struct krun_display_basic_framebuffer_vtable){
            .disable_scanout = disp_disable, .configure_scanout = disp_configure,
            .alloc_frame = disp_alloc, .present_frame = disp_present};
        if (krun_set_display_backend(ctx, &disp, sizeof disp) < 0) die("krun_set_display_backend");
        add_input_device(ctx, &g_keyboard);
        add_input_device(ctx, &g_tablet);
        }

        for (int i = 0; i < ndisks; i++) {
            const char *d = disks[i];
            uint32_t fmt = strstr(d, ".qcow2") ? KRUN_DISK_FORMAT_QCOW2 : KRUN_DISK_FORMAT_RAW;
            char id[16];
            snprintf(id, sizeof id, "disk%d", i);
            if (krun_add_disk2(ctx, id, d, fmt, false) < 0) die("krun_add_disk2");
        }
        for (int i = 0; i < nshares; i++) {
            char tag[64];
            const char *eq = strchr(shares[i], '=');
            if (!eq || eq - shares[i] >= (long)sizeof tag) { fprintf(stderr, "bad --share %s\n", shares[i]); return 2; }
            snprintf(tag, sizeof tag, "%.*s", (int)(eq - shares[i]), shares[i]);
            if (krun_add_virtiofs4(ctx, tag, eq + 1, 0, false, KRUN_SEMANTICS_LINUX_SIMPLIFIED) < 0)
                die("krun_add_virtiofs4");
        }
        if (net && krun_add_net_unixgram(ctx, net, -1, mac, COMPAT_NET_FEATURES, NET_FLAG_VFKIT) < 0)
            die("krun_add_net_unixgram");
        if (console && krun_set_console_output(ctx, console) < 0) die("krun_set_console_output");
        g_shutdown_fd = krun_get_shutdown_eventfd(ctx);

        // SIGTERM asks the guest to power off (Medium stops a VM this way); the process exits
        // when the guest has stopped.
        signal(SIGTERM, SIG_IGN);
        dispatch_source_t term = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0,
                                                        dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0));
        dispatch_source_set_event_handler(term, ^{
            uint64_t one = 1;
            write(g_shutdown_fd, &one, sizeof one);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC),
                           dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ exit(0); });
        });
        dispatch_resume(term);

        if (headless) { // setup runs: no window, the VM runs on the main thread
            int32_t r = krun_start_enter((uint32_t)ctx);
            fprintf(stderr, "medium-vm: krun_start_enter returned %d\n", r);
            return r < 0 ? 1 : 0;
        }

        [NSApplication sharedApplication];
        NSApp.activationPolicy = NSApplicationActivationPolicyRegular;
        AppDelegate *delegate = [AppDelegate new];
        NSApp.delegate = delegate;

        NSMenu *bar = [NSMenu new], *appMenu = [NSMenu new];
        [appMenu addItemWithTitle:[NSString stringWithFormat:@"%s beenden", title]
                           action:@selector(terminate:) keyEquivalent:@"q"];
        NSMenuItem *appItem = [NSMenuItem new];
        appItem.submenu = appMenu;
        [bar addItem:appItem];
        NSApp.mainMenu = bar;

        NSRect frame = NSMakeRect(0, 0, width, height);
        NSWindow *w = [[NSWindow alloc] initWithContentRect:frame
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                            NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                    backing:NSBackingStoreBuffered defer:NO];
        w.title = [NSString stringWithUTF8String:title];
        w.contentAspectRatio = NSMakeSize(width, height);
        w.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
        w.acceptsMouseMovedEvents = YES;
        w.delegate = delegate;
        VMView *view = [[VMView alloc] initWithFrame:frame];
        view.wantsLayer = YES;
        view.layer.backgroundColor = NSColor.blackColor.CGColor;
        view.layer.contentsGravity = kCAGravityResizeAspect;
        g_layer = view.layer;
        w.contentView = view;
        [w makeFirstResponder:view];
        [w center];
        [w makeKeyAndOrderFront:nil];
        delegate.window = w;

        // krun_start_enter runs the VM on this thread and exits the process when the guest stops.
        uint32_t ctx_id = (uint32_t)ctx;
        [NSThread detachNewThreadWithBlock:^{
            int32_t r = krun_start_enter(ctx_id);
            fprintf(stderr, "medium-vm: krun_start_enter returned %d\n", r);
            exit(r < 0 ? 1 : 0);
        }];

        // Debug: on SIGUSR1, type MEDIUM_VM_SELFTEST (lowercase letters, digits, space) + Return
        // as real NSEvents, so the whole Mac key path into the guest is exercised.
        signal(SIGUSR1, SIG_IGN);
        dispatch_source_t sig = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(sig, ^{
            const char *text = getenv("MEDIUM_VM_SELFTEST");
            if (!text) return;
            static const char *keys = "asdfhgzxcv\0bqweryt123465=97-80]ou[ip\0lj'k;\\,/nm.\0 ";
            NSMutableArray *events = [NSMutableArray array];
            for (const char *c = text; ; c++) {
                unsigned short code = 0x24; // Return at the end
                NSString *chars = @"\r";
                if (*c) {
                    const char *hit = memchr(keys, *c, 50);
                    if (!hit) continue;
                    code = (unsigned short)(hit - keys);
                    chars = [NSString stringWithFormat:@"%c", *c];
                }
                for (int down = 1; down >= 0; down--)
                    [events addObject:[NSEvent keyEventWithType:down ? NSEventTypeKeyDown : NSEventTypeKeyUp
                        location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:w.windowNumber context:nil
                        characters:chars charactersIgnoringModifiers:chars isARepeat:NO keyCode:code]];
                if (!*c) break;
            }
            for (NSEvent *e in events) [w sendEvent:e];
        });
        dispatch_resume(sig);

        [NSApp activate];
        [NSApp run];
    }
    return 0;
}
