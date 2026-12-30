//
//  CLLiveBridge.m
//  lara-f2 — Cylinder port (MIT, ryannair05/Cylinder-Reborn)
//
//  See CLLiveBridge.h for the idea. Everything SpringBoard runs afterwards is
//  built here from objects that already exist there:
//
//    tick   (every frame of a scroll)  2 NSExpression evaluations on the scroll
//           layer, then -[NSArray setValue:forKey:] for timeOffset and speed
//           on the page layers.
//    heal   (a swipe begins)         finds page and icon layers that have no
//           animation for the place they are in now (SpringBoard builds and
//           recycles icon views as it likes) and adds the right one from the
//           table stored on the scroll layer.
//    rest   (a scroll ends)          one last tick, then stops the ticking.
//
//  A UIUpdateLink that is off between scrolls runs the tick after the scroll
//  view has moved and before the frame is drawn (before iOS 18, a CADisplayLink,
//  which runs one frame behind). Nothing here adds a method or changes an
//  object's class: the RemoteCall worker cannot sign code pointers, and an
//  NSInvocation's checksum covers its class, so on arm64e either one ends in a
//  crash the first time it is used.
//
//  All three are NSArrays of NSInvocations run with
//  -makeObjectsPerformSelector:@selector(invoke). Values pass between the
//  invocations through a few malloc'd cells (-getReturnValue: writes one,
//  -setArgument:atIndex: reads one), which is what lets a fixed list work on
//  whichever layers exist at the time. NSExpression is only asked to do
//  arithmetic, key paths, SUBQUERY and object-returning lookups, which
//  SpringBoard's predicate policy allows; every write goes through an
//  NSInvocation.
//

#import "CLLiveBridge.h"
#import "CLLiveBake.h"
#import "CLSpringBoardBridge.h"

#import "../cyanide_home/CHRemote.h"

#import <Foundation/Foundation.h>
#import <math.h>
#import <stdarg.h>
#import <stdlib.h>
#import <string.h>

#define LV_TIMEOUT 5
#define LV_STATE_KEY "cylinderLiveState"
#define LV_SIGNATURE_CACHE 8
/// An empty array inside an expression. A list that walks "the layers to
/// bind" must always get an array: an invocation whose receiver is nil does
/// not run, and its previous return value would be read again.
#define LV_EMPTY @"%@"

// Cells shared by the invocation lists (indexes into one calloc'd block).
enum {
    LV_SLOT_PAGE = 0,       // page layer whose icons are being bound
    LV_SLOT_UNBOUND,        // array of layers that need an animation
    LV_SLOT_ENUMERATOR,     // enumerator over that array
    LV_SLOT_LAYER,          // layer being bound
    LV_SLOT_ANIMATION,      // animation for that layer
    LV_SLOT_TIME,           // NSNumber for timeOffset
    LV_SLOT_SPEED,          // NSNumber for speed
    LV_SLOT_RUN,            // NSNumber, whether the link should stay on
    LV_SLOT_COUNT = 16,
};

// Indexes into the state array kept on the scroll view.
enum {
    LV_STATE_TICK = 0,
    LV_STATE_HEAL,
    LV_STATE_PAGE_LAYERS,
    LV_STATE_LINK,          // UIUpdateLink or CADisplayLink that runs the tick
    LV_STATE_WAKE,
    LV_STATE_REST,
    LV_STATE_PAGING,        // "pull friction" the scroll view had before
    LV_STATE_KEEP,
    LV_STATE_BASE_COUNT,
    // Only present when the icon visibility handling was changed:
    LV_STATE_FOLDER = LV_STATE_BASE_COUNT,
    LV_STATE_HANDLING,      // NSNumber, the value to put back
    LV_STATE_FULL_COUNT,
};

/// -[SBFolderView iconVisibilityHandling] value that keeps the icon views of
/// every page built (iOS 27; 1 is the default and builds them column by
/// column as they scroll into view, 0 drops every page that is off screen).
#define LV_HANDLING_ALL_PAGES 2

static NSMutableString *gLVTrace;

static void lv_log(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void lv_log(NSString *format, ...)
{
    va_list ap;
    va_start(ap, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:ap];
    va_end(ap);
    if (gLVTrace) [gLVTrace appendFormat:@"%@\n", line];
    ch_logf("[CYLIVE] %s\n", line.UTF8String);
}

static void lv_out(char *out, int cap, NSString *text)
{
    if (!out || cap <= 0) return;
    snprintf(out, (size_t)cap, "%s", text ? text.UTF8String : "");
}

#pragma mark - Remote basics

static uint64_t lv_call(const char *fn, uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3)
{
    return r_dlsym_call(LV_TIMEOUT, fn, a0, a1, a2, a3, 0, 0, 0, 0);
}

/// Message on the RemoteCall worker thread. Only for objects nothing else is using.
static uint64_t lv_send(uint64_t obj, const char *selName,
                        uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3)
{
    if (!r_is_objc_ptr(obj)) return 0;
    uint64_t sel = r_sel(selName);
    if (!sel) return 0;
    return r_msg(obj, sel, a0, a1, a2, a3);
}

/// Message on SpringBoard's main thread; used for everything that touches views or layers.
static uint64_t lv_main(uint64_t obj, const char *selName,
                        uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3)
{
    if (!r_is_objc_ptr(obj)) return 0;
    return r_msg2_main(obj, selName, a0, a1, a2, a3);
}

static uint64_t lv_main_if_responds(uint64_t obj, const char *selName)
{
    if (!r_is_objc_ptr(obj) || !r_responds_main(obj, selName)) return 0;
    return lv_main(obj, selName, 0, 0, 0, 0);
}

/// Main-thread message whose object result is retained for the caller.
static uint64_t lv_main_retained(uint64_t obj, const char *selName, uint64_t a0, uint64_t a1)
{
    uint64_t value = lv_main(obj, selName, a0, a1, 0, 0);
    if (!r_last_main_ok() || !r_is_objc_ptr(value)) return 0;
    lv_send(value, "retain", 0, 0, 0, 0);
    return r_last_call_ok() ? value : 0;
}

static NSString *lv_read_string(uint64_t str)
{
    if (!r_is_objc_ptr(str)) return nil;
    uint64_t length = lv_send(str, "lengthOfBytesUsingEncoding:", 4, 0, 0, 0);
    if (!r_last_call_ok() || length == 0 || length > (8u << 20)) return nil;
    uint64_t buf = lv_call("calloc", 1, length + 1, 0, 0);
    if (!buf) return nil;
    NSString *result = nil;
    uint64_t ok = lv_send(str, "getCString:maxLength:encoding:", buf, length + 1, 4, 0);
    if (ok & 0xff) {
        char *local = calloc(1, (size_t)length + 1);
        if (local && ch_remote_read(buf, local, length)) {
            result = [[NSString alloc] initWithBytes:local length:(NSUInteger)length encoding:NSUTF8StringEncoding];
        }
        free(local);
    }
    r_free(buf);
    return result;
}

/// -description of a main-thread key path read, as text.
static NSString *lv_describe_keypath(uint64_t obj, const char *keyPath)
{
    uint64_t kp = r_nsstr_retained(keyPath);
    if (!kp) return nil;
    uint64_t value = lv_main_retained(obj, "valueForKeyPath:", kp, 0);
    r_release(kp);
    if (!value) return nil;
    uint64_t desc = lv_main_retained(value, "description", 0, 0);
    r_release(value);
    NSString *text = lv_read_string(desc);
    if (desc) r_release(desc);
    return text;
}

static uint64_t lv_state_key(void)
{
    return r_sel(LV_STATE_KEY);
}

#pragma mark - Finding the home screens

#define LV_MAX_HOMES 4

typedef struct {
    uint64_t folderView;
    uint64_t scrollView;
    uint64_t scrollLayer;
    uint64_t lists;         // retained NSArray of SBIconListView
} LVHome;

/// Fills `home` from a root folder controller; false if it is not a usable home screen.
static bool lv_home_from_controller(uint64_t rootFC, LVHome *home)
{
    memset(home, 0, sizeof(*home));
    static const char *const kFolderSels[] = { "folderView", "rootFolderView", "contentView", NULL };
    uint64_t folderView = 0;
    for (int s = 0; kFolderSels[s] && !folderView; s++) {
        uint64_t candidate = lv_main_if_responds(rootFC, kFolderSels[s]);
        if (r_is_objc_ptr(candidate) && r_responds_main(candidate, "iconListViews") &&
            r_responds_main(candidate, "scrollView")) {
            folderView = candidate;
        }
    }
    if (!folderView) return false;

    uint64_t scrollView = lv_main(folderView, "scrollView", 0, 0, 0, 0);
    uint64_t scrollLayer = r_is_objc_ptr(scrollView) ? lv_main(scrollView, "layer", 0, 0, 0, 0) : 0;
    uint64_t lists = lv_main_retained(folderView, "iconListViews", 0, 0);
    if (!r_is_objc_ptr(scrollView) || !r_is_objc_ptr(scrollLayer) || !lists) {
        if (lists) r_release(lists);
        return false;
    }
    home->folderView = folderView;
    home->scrollView = scrollView;
    home->scrollLayer = scrollLayer;
    home->lists = lists;
    return true;
}

static void lv_release_homes(LVHome *homes, int count)
{
    for (int i = 0; i < count; i++) {
        if (homes[i].lists) r_release(homes[i].lists);
        homes[i].lists = 0;
    }
}

/// Every home screen SpringBoard has built. An iPhone Duo has two, one per
/// display, each with its own window, controller and scroll view; the icon
/// controller only knows the outer one, so the windows are the way in.
static int lv_find_homes(LVHome *homes, int cap, NSString **why)
{
    int count = 0;
    uint64_t windowClass = r_class("UIWindow");
    uint64_t homeWindowClass = r_class("SBHomeScreenWindow");
    uint64_t folderControllerClass = r_class("SBRootFolderController");
    if (r_is_objc_ptr(windowClass) && r_is_objc_ptr(homeWindowClass) && r_is_objc_ptr(folderControllerClass) &&
        r_responds(windowClass, "allWindowsIncludingInternalWindows:onlyVisibleWindows:")) {
        uint64_t windows = lv_main_retained(windowClass, "allWindowsIncludingInternalWindows:onlyVisibleWindows:", 1, 0);
        uint64_t homeWindows[8];
        int windowCount = windows ? r_array_items_of_class(windows, homeWindowClass, homeWindows, 8) : 0;
        for (int w = 0; w < windowCount && count < cap; w++) {
            uint64_t root = lv_main_if_responds(homeWindows[w], "rootViewController");
            uint64_t children = r_is_objc_ptr(root) ? lv_main_retained(root, "childViewControllers", 0, 0) : 0;
            uint64_t controllers[4];
            int controllerCount = children ? r_array_items_of_class(children, folderControllerClass, controllers, 4) : 0;
            for (int c = 0; c < controllerCount && count < cap; c++) {
                LVHome home;
                if (!lv_home_from_controller(controllers[c], &home)) continue;
                bool seen = false;
                for (int i = 0; i < count; i++) seen = seen || homes[i].scrollView == home.scrollView;
                if (seen) {
                    r_release(home.lists);
                } else {
                    homes[count++] = home;
                }
            }
            if (children) r_release(children);
        }
        if (windows) r_release(windows);
    }
    if (count > 0) return count;

    // Fallback: the lookup lara's other home screen tweaks use.
    uint64_t controllerClass = r_class("SBIconController");
    uint64_t controller = r_is_objc_ptr(controllerClass)
        ? lv_main(controllerClass, "sharedInstance", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(controller)) {
        if (why) *why = @"SBIconController is not available.";
        return 0;
    }
    uint64_t manager = lv_main_if_responds(controller, "iconManager");
    uint64_t owners[] = { manager, controller };
    static const char *const kRootSels[] = {
        "rootFolderController", "_rootFolderController", "rootFolderViewController", NULL
    };
    for (int o = 0; o < 2 && count == 0; o++) {
        for (int s = 0; kRootSels[s] && count == 0; s++) {
            uint64_t candidate = lv_main_if_responds(owners[o], kRootSels[s]);
            if (r_is_objc_ptr(candidate) && lv_home_from_controller(candidate, &homes[0])) count = 1;
        }
    }
    if (count == 0 && why) *why = @"Home screen not found.";
    return count;
}

#pragma mark - Reading the layout

/// -[SBFolderView _scrollOffsetForPageAtIndex:] as {x, y}.
static bool lv_page_offset(uint64_t folderView, int64_t pageIndex, double out[2])
{
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnonnull"
    return r_msg2_main_struct_ret(folderView, "_scrollOffsetForPageAtIndex:", out, 2 * sizeof(double),
                                  &pageIndex, sizeof(pageIndex), NULL, 0, NULL, 0, NULL, 0);
#pragma clang diagnostic pop
}

/// Every number in `text`, in order.
static NSArray<NSNumber *> *lv_numbers(NSString *text)
{
    static NSRegularExpression *regex;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        regex = [NSRegularExpression regularExpressionWithPattern:@"-?[0-9]+(?:\\.[0-9]+)?(?:[eE][-+]?[0-9]+)?"
                                                          options:0 error:nil];
    });
    NSMutableArray<NSNumber *> *numbers = [NSMutableArray array];
    if (![text isKindOfClass:NSString.class]) return numbers;
    for (NSTextCheckingResult *match in [regex matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
        [numbers addObject:@([[text substringWithRange:match.range] doubleValue])];
    }
    return numbers;
}

/// An NSArray description is an old-style property list, so nested arrays of
/// NSValue descriptions come back as nested arrays of strings.
static id lv_parse_description(NSString *text)
{
    if (!text.length) return nil;
    @try {
        return [text propertyList];
    } @catch (NSException *exception) {
        return nil;
    }
}

static NSArray *lv_array_at(id tree, NSUInteger index)
{
    if (![tree isKindOfClass:NSArray.class] || index >= [tree count]) return @[];
    id item = [tree objectAtIndex:index];
    return [item isKindOfClass:NSArray.class] ? item : @[];
}

static CLLiveSnapshot *lv_snapshot(const LVHome *home, NSString **why)
{
    uint64_t layers = 0;
    {
        uint64_t key = r_nsstr_retained("layer");
        layers = key ? lv_main_retained(home->lists, "valueForKey:", key, 0) : 0;
        if (key) r_release(key);
    }
    if (!layers) {
        if (why) *why = @"Could not read the page layers.";
        return nil;
    }

    NSString *scrollBounds = lv_describe_keypath(home->scrollLayer, "bounds");
    NSString *pagePositions = lv_describe_keypath(layers, "position");
    NSString *pageBounds = lv_describe_keypath(layers, "bounds");
    NSString *iconPositions = lv_describe_keypath(layers, "sublayers.position");
    NSString *iconBounds = lv_describe_keypath(layers, "sublayers.bounds");
    NSString *iconClasses = lv_describe_keypath(layers, "sublayers.delegate.class");
    r_release(layers);

    NSArray<NSNumber *> *scroll = lv_numbers(scrollBounds);
    id pagePositionTree = lv_parse_description(pagePositions);
    id pageBoundsTree = lv_parse_description(pageBounds);
    id iconPositionTree = lv_parse_description(iconPositions);
    id iconBoundsTree = lv_parse_description(iconBounds);
    id iconClassTree = lv_parse_description(iconClasses);
    if (scroll.count < 4 || ![pagePositionTree isKindOfClass:NSArray.class] ||
        ![pageBoundsTree isKindOfClass:NSArray.class]) {
        if (why) *why = @"Could not read the home screen layout.";
        lv_log(@"layout read failed: scroll=%@ pages=%@", scrollBounds, pagePositions);
        return nil;
    }

    CLLiveSnapshot *snapshot = [[CLLiveSnapshot alloc] init];
    snapshot.scrollWidth = scroll[2].doubleValue;
    snapshot.screenHeight = scroll[3].doubleValue;

    // How far one page turn moves the scroll view. Where two pages show side
    // by side that is half the scroll view's width.
    double pitch = snapshot.scrollWidth;
    if (r_responds_main(home->folderView, "_scrollOffsetForPageAtIndex:")) {
        int64_t first = 100;
        if (r_responds_main(home->folderView, "firstIconPageIndex")) {
            first = (int64_t)lv_main(home->folderView, "firstIconPageIndex", 0, 0, 0, 0);
            if (!r_last_main_ok() || first < 0 || first > 100000) first = 100;
        }
        int64_t second = first + 1;
        double a[2] = {0, 0}, b[2] = {0, 0};
        if (lv_page_offset(home->folderView, first, a) && lv_page_offset(home->folderView, second, b)) {
            double step = fabs(b[0] - a[0]);
            double slots = step > 1 ? snapshot.scrollWidth / step : 0;
            if (slots > 0.95 && slots < 4.05 && fabs(slots - round(slots)) < 0.05) pitch = step;
        }
    }
    snapshot.pagePitch = pitch;
    snapshot.visibleSlots = (int)lround(snapshot.scrollWidth / pitch);
    if (snapshot.visibleSlots < 1) snapshot.visibleSlots = 1;
    // Scripts get the width one page has to itself.
    snapshot.screenWidth = pitch;

    NSMutableArray<CLLivePage *> *pages = [NSMutableArray array];
    NSUInteger pageCount = [pagePositionTree count];
    for (NSUInteger p = 0; p < pageCount; p++) {
        NSArray<NSNumber *> *position = lv_numbers([pagePositionTree objectAtIndex:p]);
        NSArray<NSNumber *> *bounds = p < [pageBoundsTree count] ? lv_numbers([pageBoundsTree objectAtIndex:p]) : @[];
        if (position.count < 2 || bounds.count < 4) continue;
        CLLivePage *page = [[CLLivePage alloc] init];
        page.centerX = position[0].doubleValue;
        page.centerY = position[1].doubleValue;
        page.width = bounds[2].doubleValue;
        page.height = bounds[3].doubleValue;

        NSArray *positions = lv_array_at(iconPositionTree, p);
        NSArray *sizes = lv_array_at(iconBoundsTree, p);
        NSArray *classes = lv_array_at(iconClassTree, p);
        NSMutableArray<NSArray<NSNumber *> *> *icons = [NSMutableArray array];
        for (NSUInteger i = 0; i < positions.count && i < sizes.count; i++) {
            NSString *className = i < classes.count && [classes[i] isKindOfClass:NSString.class] ? classes[i] : @"";
            // Only icon views take part; anything else SpringBoard parks on a page is left alone.
            if ([className rangeOfString:@"IconView"].location == NSNotFound) continue;
            NSArray<NSNumber *> *center = lv_numbers(positions[i]);
            NSArray<NSNumber *> *size = lv_numbers(sizes[i]);
            if (center.count < 2 || size.count < 4) continue;
            if (size[2].doubleValue <= 1 || size[3].doubleValue <= 1) continue;
            [icons addObject:@[center[0], center[1], size[2], size[3]]];
        }
        page.icons = icons;
        [pages addObject:page];
    }
    snapshot.pages = pages;

    uint64_t firstList = lv_send(home->lists, "firstObject", 0, 0, 0, 0);
    if (r_is_objc_ptr(firstList)) {
        if (r_responds_main(firstList, "iconColumnsForCurrentOrientation")) {
            snapshot.columns = (int)(lv_main(firstList, "iconColumnsForCurrentOrientation", 0, 0, 0, 0) & 0xffff);
        }
        if (r_responds_main(firstList, "iconRowsForCurrentOrientation")) {
            snapshot.rows = (int)(lv_main(firstList, "iconRowsForCurrentOrientation", 0, 0, 0, 0) & 0xffff);
        }
    }
    if (snapshot.columns <= 0 || snapshot.columns > 32) snapshot.columns = 4;
    if (snapshot.rows <= 0 || snapshot.rows > 32) snapshot.rows = 6;

    if (snapshot.scrollWidth <= 1 || pages.count == 0) {
        if (why) *why = @"The home screen has no icon pages.";
        return nil;
    }
    return snapshot;
}

#pragma mark - Building objects in SpringBoard

typedef struct {
    uint64_t keep;          // NSMutableArray that owns everything built
    uint64_t scratch;       // 8-byte cell used to pass argument values
    uint64_t slots;         // LV_SLOT_COUNT 8-byte cells
    uint64_t invocationClass;
    uint64_t signatureClass;
    uint64_t formatArguments;   // what LV_EMPTY refers to, a few times over
    const char *signatureTypes[LV_SIGNATURE_CACHE];   // string literals
    uint64_t signatures[LV_SIGNATURE_CACHE];
    int signatureCount;
    int built;
    bool failed;
} LVBuild;

static uint64_t lv_slot(const LVBuild *b, int index)
{
    return b->slots + (uint64_t)index * 8;
}

static uint64_t lv_keep(LVBuild *b, uint64_t obj)
{
    if (!r_is_objc_ptr(obj)) {
        b->failed = true;
        return 0;
    }
    lv_send(b->keep, "addObject:", obj, 0, 0, 0);
    if (!r_last_call_ok()) b->failed = true;
    return obj;
}

static uint64_t lv_string(LVBuild *b, const char *text)
{
    uint64_t str = r_nsstr_retained(text);
    if (!str) {
        b->failed = true;
        return 0;
    }
    lv_keep(b, str);
    r_release(str);
    return str;
}

static uint64_t lv_signature(LVBuild *b, const char *types)
{
    for (int i = 0; i < b->signatureCount; i++) {
        if (strcmp(b->signatureTypes[i], types) == 0) return b->signatures[i];
    }
    uint64_t typesBuf = r_alloc_str(types);
    if (!typesBuf) {
        b->failed = true;
        return 0;
    }
    uint64_t sig = lv_keep(b, lv_send(b->signatureClass, "signatureWithObjCTypes:", typesBuf, 0, 0, 0));
    r_free(typesBuf);
    if (sig && b->signatureCount < LV_SIGNATURE_CACHE) {
        b->signatureTypes[b->signatureCount] = types;
        b->signatures[b->signatureCount++] = sig;
    }
    return sig;
}

static void lv_set_argument(LVBuild *b, uint64_t inv, int index, uint64_t value)
{
    if (b->failed || !inv) return;
    if (!ch_remote_write64(b->scratch, value)) {
        b->failed = true;
        return;
    }
    lv_send(inv, "setArgument:atIndex:", b->scratch, (uint64_t)index, 0, 0);
    if (!r_last_call_ok()) b->failed = true;
}

/// A retained NSInvocation for `selName` with the given type encoding.
/// `target` may be 0 when a later step supplies it from a cell.
static uint64_t lv_invocation(LVBuild *b, uint64_t target, const char *selName, const char *types)
{
    if (b->failed) return 0;
    uint64_t sig = lv_signature(b, types);
    uint64_t sel = r_sel(selName);
    if (!sig || !sel) {
        b->failed = true;
        return 0;
    }
    uint64_t inv = lv_keep(b, lv_send(b->invocationClass, "invocationWithMethodSignature:", sig, 0, 0, 0));
    if (!inv) return 0;
    lv_set_argument(b, inv, 1, sel);
    if (target) lv_set_argument(b, inv, 0, target);
    b->built++;
    return inv;
}

static uint64_t lv_array(LVBuild *b)
{
    if (b->failed) return 0;
    uint64_t cls = r_class("NSMutableArray");
    uint64_t arr = r_is_objc_ptr(cls) ? lv_send(cls, "array", 0, 0, 0, 0) : 0;
    return lv_keep(b, arr);
}

static void lv_add(LVBuild *b, uint64_t array, uint64_t obj)
{
    if (b->failed || !array || !obj) {
        b->failed = true;
        return;
    }
    lv_send(array, "addObject:", obj, 0, 0, 0);
    if (!r_last_call_ok()) b->failed = true;
}

/// Invocation that runs every invocation in `array` in order.
static uint64_t lv_run_all(LVBuild *b, uint64_t array)
{
    uint64_t inv = lv_invocation(b, array, "makeObjectsPerformSelector:", "v@::");
    lv_set_argument(b, inv, 2, r_sel("invoke"));
    return inv;
}

/// Appends: copy `producer`'s object result into cell `slot`.
static void lv_store(LVBuild *b, uint64_t array, uint64_t producer, int slot)
{
    uint64_t inv = lv_invocation(b, producer, "getReturnValue:", "v@:^v");
    lv_set_argument(b, inv, 2, lv_slot(b, slot));
    lv_add(b, array, inv);
}

/// Appends: copy cell `slot` into argument `index` of `consumer` (0 is the receiver).
static void lv_load(LVBuild *b, uint64_t array, uint64_t consumer, int index, int slot)
{
    uint64_t inv = lv_invocation(b, consumer, "setArgument:atIndex:", "v@:^vq");
    lv_set_argument(b, inv, 2, lv_slot(b, slot));
    lv_set_argument(b, inv, 3, (uint64_t)index);
    lv_add(b, array, inv);
}

/// `format` may use LV_EMPTY (and nothing else that takes an argument).
static uint64_t lv_expression(LVBuild *b, NSString *format)
{
    if (b->failed) return 0;
    uint64_t cls = r_class("NSExpression");
    uint64_t fmt = r_nsstr_retained(format.UTF8String);
    if (!r_is_objc_ptr(cls) || !fmt) {
        b->failed = true;
        return 0;
    }
    uint64_t expr = lv_send(cls, "expressionWithFormat:argumentArray:", fmt, b->formatArguments, 0, 0);
    r_release(fmt);
    return lv_keep(b, expr);
}

/// Invocation evaluating `expression` against a fixed object.
static uint64_t lv_evaluate(LVBuild *b, uint64_t expression, uint64_t object)
{
    uint64_t inv = lv_invocation(b, expression, "expressionValueWithObject:context:", "@@:@@");
    lv_set_argument(b, inv, 2, object);
    lv_set_argument(b, inv, 3, 0);
    return inv;
}

/// One invocation that gives every layer `unbound` returns the animation
/// `animationFor` finds for it. `container` is the object `unbound` is
/// evaluated on; 0 means "the page layer in LV_SLOT_PAGE".
static uint64_t lv_bind_block(LVBuild *b, uint64_t unbound, uint64_t animationFor,
                              uint64_t container, int doublings, uint64_t animationKey)
{
    uint64_t block = lv_array(b);

    uint64_t find = lv_evaluate(b, unbound, container);
    if (!container) lv_load(b, block, find, 2, LV_SLOT_PAGE);
    lv_add(b, block, find);
    lv_store(b, block, find, LV_SLOT_UNBOUND);

    uint64_t enumerate = lv_invocation(b, 0, "objectEnumerator", "@@:");
    lv_load(b, block, enumerate, 0, LV_SLOT_UNBOUND);
    lv_add(b, block, enumerate);
    lv_store(b, block, enumerate, LV_SLOT_ENUMERATOR);

    uint64_t next = lv_invocation(b, 0, "nextObject", "@@:");
    lv_load(b, block, next, 0, LV_SLOT_ENUMERATOR);

    // Bind one layer; a nil layer makes every step a no-op.
    uint64_t one = lv_array(b);
    lv_add(b, one, next);
    lv_store(b, one, next, LV_SLOT_LAYER);
    uint64_t lookup = lv_evaluate(b, animationFor, 0);
    lv_load(b, one, lookup, 2, LV_SLOT_LAYER);
    lv_add(b, one, lookup);
    lv_store(b, one, lookup, LV_SLOT_ANIMATION);
    uint64_t add = lv_invocation(b, 0, "addAnimation:forKey:", "v@:@@");
    lv_set_argument(b, add, 3, animationKey);
    lv_load(b, one, add, 0, LV_SLOT_LAYER);
    lv_load(b, one, add, 2, LV_SLOT_ANIMATION);
    lv_add(b, one, add);

    uint64_t repeated = one;
    for (int i = 0; i < doublings && !b->failed; i++) {
        repeated = lv_keep(b, lv_send(repeated, "arrayByAddingObjectsFromArray:", repeated, 0, 0, 0));
    }
    if (!b->failed) {
        lv_send(block, "addObjectsFromArray:", repeated, 0, 0, 0);
        if (!r_last_call_ok()) b->failed = true;
    }
    return lv_run_all(b, block);
}

static bool lv_invoke_main(uint64_t inv)
{
    if (!r_is_objc_ptr(inv)) return false;
    lv_send(inv, "performSelectorOnMainThread:withObject:waitUntilDone:", r_sel("invoke"), 0, 1, 0);
    return r_last_call_ok();
}

#pragma mark - Expressions

static NSString *lv_num(double value)
{
    return [NSString stringWithFormat:@"%.6f", value];
}

/// Binding key of the icon layer `l` (a key path prefix such as "$l." or "").
/// `pitch` is the scroll distance of one page turn.
static NSString *lv_icon_key(NSString *l, CLLiveBakeResult *bake, double pitch)
{
    return [NSString stringWithFormat:
            @"(floor:((%@position.x + %@) / %@) + %@ * floor:((%@position.y + %@) / %@) + %@ * floor:(%@superlayer.position.x / %@))",
            l, lv_num(bake.phaseX), lv_num(bake.bucket),
            lv_num(CLLiveRowKeyStride), l, lv_num(bake.phaseY), lv_num(bake.bucket),
            lv_num(CLLivePageKeyStride), l, lv_num(pitch)];
}

static NSString *lv_page_key(NSString *p, double pitch)
{
    return [NSString stringWithFormat:@"(%@ + %@ * floor:(%@position.x / %@))",
            lv_num(CLLivePageCellKey), lv_num(CLLivePageKeyStride), p, lv_num(pitch)];
}

/// Binding key of the animation `layer` already has, or nil (see CLLiveGroup).
static NSString *lv_bound_key(NSString *layer)
{
    return [NSString stringWithFormat:
            @"FUNCTION(FUNCTION(FUNCTION(FUNCTION(%@, 'animationForKey:', '%@'), 'valueForKey:', 'animations'), 'firstObject'), 'valueForKey:', 'fromValue')",
            layer, CLLiveAnimationKey];
}

#pragma mark - Page turn speed

static bool lv_double(uint64_t obj, const char *getter, double *out)
{
    *out = 0;
    return r_responds_main(obj, getter) &&
           r_msg2_main_struct_ret(obj, getter, out, sizeof(*out), NULL, 0, NULL, 0, NULL, 0, NULL, 0);
}

static bool lv_set_double(uint64_t obj, const char *setter, double value)
{
    if (!r_responds_main(obj, setter)) return false;
    r_msg2_main_raw(obj, setter, &value, sizeof(value), NULL, 0, NULL, 0, NULL, 0);
    return r_last_main_ok();
}

/// The spring that settles a page after the finger lifts, per millisecond:
/// velocity += pull * distance, then velocity *= friction.
static bool lv_paging_read(uint64_t scrollView, double *pull, double *friction)
{
    return lv_double(scrollView, "_pagingSpringPull", pull) &&
           lv_double(scrollView, "_pagingFriction", friction) &&
           *pull > 0 && *pull < 1 && *friction > 0 && *friction < 1;
}

static bool lv_paging_write(uint64_t scrollView, double pull, double friction)
{
    return lv_set_double(scrollView, "_setPagingSpringPull:", pull) &&
           lv_set_double(scrollView, "_setPagingFriction:", friction);
}

/// Runs the same spring `speed` times as fast: the time scale goes into the
/// pull squared and into the friction as a power, which keeps its shape.
static void lv_paging_scale(double speed, double *pull, double *friction)
{
    *pull *= speed * speed;
    *friction = pow(*friction, speed);
}

#pragma mark - Install / remove

static uint64_t lv_existing_state(uint64_t scrollView)
{
    uint64_t key = lv_state_key();
    if (!r_is_objc_ptr(scrollView) || !key) return 0;
    uint64_t state = lv_call("objc_getAssociatedObject", scrollView, key, 0, 0);
    return r_is_objc_ptr(state) ? state : 0;
}

static bool lv_remove_state(const LVHome *home, uint64_t state)
{
    uint64_t heal = lv_send(state, "objectAtIndex:", LV_STATE_HEAL, 0, 0, 0);
    uint64_t pageLayers = lv_send(state, "objectAtIndex:", LV_STATE_PAGE_LAYERS, 0, 0, 0);
    uint64_t link = lv_send(state, "objectAtIndex:", LV_STATE_LINK, 0, 0, 0);
    uint64_t wake = lv_send(state, "objectAtIndex:", LV_STATE_WAKE, 0, 0, 0);
    uint64_t rest = lv_send(state, "objectAtIndex:", LV_STATE_REST, 0, 0, 0);

    // Stop SpringBoard calling into the lists before anything else changes.
    uint64_t centerClass = r_class("NSNotificationCenter");
    uint64_t center = r_is_objc_ptr(centerClass) ? lv_send(centerClass, "defaultCenter", 0, 0, 0, 0) : 0;
    if (r_is_objc_ptr(center)) {
        lv_main(center, "removeObserver:", heal, 0, 0, 0);
        lv_main(center, "removeObserver:", wake, 0, 0, 0);
        lv_main(center, "removeObserver:", rest, 0, 0, 0);
    }
    if (r_responds_main(link, "invalidate")) lv_main(link, "invalidate", 0, 0, 0, 0);
    else lv_main(link, "setEnabled:", 0, 0, 0, 0);

    double pull = 0, friction = 0;
    NSString *paging = lv_read_string(lv_send(state, "objectAtIndex:", LV_STATE_PAGING, 0, 0, 0));
    if (sscanf(paging.UTF8String ?: "", "%lf %lf", &pull, &friction) == 2 && pull > 0 && friction > 0) {
        lv_paging_write(home->scrollView, pull, friction);
    }

    // Let the pages run normally again and drop every baked animation.
    uint64_t numberClass = r_class("NSNumber");
    uint64_t zero = lv_send(numberClass, "numberWithInteger:", 0, 0, 0, 0);
    uint64_t one = lv_send(numberClass, "numberWithInteger:", 1, 0, 0, 0);
    uint64_t speedKey = r_nsstr_retained("speed");
    uint64_t offsetKey = r_nsstr_retained("timeOffset");
    uint64_t animationKey = r_nsstr_retained(CLLiveAnimationKey.UTF8String);
    uint64_t iconsPath = r_nsstr_retained("@unionOfArrays.sublayers");
    uint64_t tableKey = r_nsstr_retained(CLLiveTableKeyName.UTF8String);
    bool ok = speedKey && offsetKey && animationKey && iconsPath && tableKey &&
              r_is_objc_ptr(pageLayers) && r_is_objc_ptr(zero) && r_is_objc_ptr(one);
    if (ok) {
        lv_main(pageLayers, "setValue:forKey:", one, speedKey, 0, 0);
        lv_main(pageLayers, "setValue:forKey:", zero, offsetKey, 0, 0);
        uint64_t removeSel = r_sel("removeAnimationForKey:");
        lv_main(pageLayers, "makeObjectsPerformSelector:withObject:", removeSel, animationKey, 0, 0);
        uint64_t iconLayers = lv_main_retained(pageLayers, "valueForKeyPath:", iconsPath, 0);
        if (iconLayers) {
            lv_main(iconLayers, "makeObjectsPerformSelector:withObject:", removeSel, animationKey, 0, 0);
            r_release(iconLayers);
        }
        lv_main(home->scrollLayer, "setValue:forKey:", 0, tableKey, 0, 0);
    }
    if (speedKey) r_release(speedKey);
    if (offsetKey) r_release(offsetKey);
    if (animationKey) r_release(animationKey);
    if (iconsPath) r_release(iconsPath);
    if (tableKey) r_release(tableKey);

    if (lv_send(state, "count", 0, 0, 0, 0) >= LV_STATE_FULL_COUNT) {
        uint64_t folder = lv_send(state, "objectAtIndex:", LV_STATE_FOLDER, 0, 0, 0);
        uint64_t number = lv_send(state, "objectAtIndex:", LV_STATE_HANDLING, 0, 0, 0);
        if (r_is_objc_ptr(folder) && r_is_objc_ptr(number)) {
            uint64_t handling = lv_send(number, "integerValue", 0, 0, 0, 0);
            lv_main(folder, "setIconVisibilityHandling:", handling, 0, 0, 0);
        }
    }

    lv_call("objc_setAssociatedObject", home->scrollView, lv_state_key(), 0, 1);
    return ok;
}

/// Makes SpringBoard keep the icon views of every page built, so effects can
/// show a neighbouring page whole. Returns the handling to restore on
/// removal, or -1 when the folder view's own setting was not changed.
static long lv_show_all_icons(const LVHome *home)
{
    uint64_t firstList = lv_send(home->lists, "firstObject", 0, 0, 0, 0);
    bool cellModel = r_is_objc_ptr(firstList) && r_responds_main(firstList, "cellVisibility") &&
                     r_responds_main(home->folderView, "setIconVisibilityHandling:") &&
                     r_responds_main(home->folderView, "iconVisibilityHandling");
    char hookMsg[256] = {0};
    if (!cellModel) {
        // Older layout code: the port's existing hook is the way to do it.
        int hook = cl_sb_visibility_install(hookMsg, sizeof(hookMsg));
        lv_log(@"visibility hook: %s (%d)", hookMsg, hook);
        return -1;
    }
    if (cl_sb_visibility_installed()) {
        // That hook pins the handling to 0, which here empties off-screen pages.
        int restored = cl_sb_visibility_restore(hookMsg, sizeof(hookMsg));
        lv_log(@"visibility hook removed: %s (%d)", hookMsg, restored);
    }
    long previous = (long)(lv_main(home->folderView, "iconVisibilityHandling", 0, 0, 0, 0) & 0xff);
    if (!r_last_main_ok()) return -1;
    lv_main(home->folderView, "setIconVisibilityHandling:", LV_HANDLING_ALL_PAGES, 0, 0, 0);
    lv_log(@"icon visibility handling %ld -> %d", previous, LV_HANDLING_ALL_PAGES);
    return previous;
}

/// Reads the archive into SpringBoard and returns the retained table dictionary.
static uint64_t lv_ship_table(LVBuild *b, CLLiveBakeResult *bake)
{
    uint64_t dataClass = r_class("NSData");
    uint64_t data = 0;

    // A file is one round trip; fall back to copying the bytes across.
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cylinder-live.bin"];
    if ([bake.archive writeToFile:path atomically:YES]) {
        uint64_t remotePath = r_nsstr_retained(path.fileSystemRepresentation);
        if (remotePath) {
            uint64_t candidate = lv_send(dataClass, "dataWithContentsOfFile:", remotePath, 0, 0, 0);
            r_release(remotePath);
            if (r_is_objc_ptr(candidate) &&
                lv_send(candidate, "length", 0, 0, 0, 0) == bake.archive.length) {
                data = candidate;
                lv_log(@"animations handed over as a file (%lu bytes)", (unsigned long)bake.archive.length);
            }
        }
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    }
    if (!data) {
        uint64_t buf = lv_call("malloc", bake.archive.length, 0, 0, 0);
        // Touch the pages first so each one exists before it is written.
        if (buf) lv_call("memset", buf, 0, bake.archive.length, 0);
        if (buf && ch_remote_write(buf, bake.archive.bytes, bake.archive.length)) {
            data = lv_send(dataClass, "dataWithBytes:length:", buf, bake.archive.length, 0, 0);
            lv_log(@"animations copied into SpringBoard (%lu bytes)", (unsigned long)bake.archive.length);
        }
        if (buf) r_free(buf);
    }
    if (!lv_keep(b, data)) return 0;

    // NSDataCompressionAlgorithmZlib == 3
    uint64_t raw = lv_keep(b, lv_send(data, "decompressedDataUsingAlgorithm:error:", 3, 0, 0, 0));
    if (!raw || lv_send(raw, "length", 0, 0, 0, 0) != bake.archivedLength) {
        lv_log(@"decompression failed");
        b->failed = true;
        return 0;
    }

    uint64_t unarchiverClass = r_class("NSKeyedUnarchiver");
    uint64_t root = 0;
    if (r_responds(unarchiverClass, "unarchiveObjectWithData:")) {
        root = lv_send(unarchiverClass, "unarchiveObjectWithData:", raw, 0, 0, 0);
    }
    if (!r_is_objc_ptr(root)) {
        uint64_t unarchiver = lv_send(lv_send(unarchiverClass, "alloc", 0, 0, 0, 0),
                                      "initForReadingFromData:error:", raw, 0, 0, 0);
        if (r_is_objc_ptr(unarchiver)) {
            lv_send(unarchiver, "setRequiresSecureCoding:", 0, 0, 0, 0);
            uint64_t rootKey = r_nsstr_retained("root");
            root = rootKey ? lv_send(unarchiver, "decodeObjectForKey:", rootKey, 0, 0, 0) : 0;
            if (r_is_objc_ptr(root)) lv_keep(b, root);
            if (rootKey) r_release(rootKey);
            lv_send(unarchiver, "finishDecoding", 0, 0, 0, 0);
            r_release(unarchiver);
        }
    }
    if (!lv_keep(b, root)) return 0;

    uint64_t tableKey = lv_string(b, "table");
    uint64_t table = lv_send(root, "objectForKey:", tableKey, 0, 0, 0);
    if (!r_is_objc_ptr(table) || lv_send(table, "count", 0, 0, 0, 0) != bake.table.count) {
        lv_log(@"unarchived table is missing or short");
        b->failed = true;
        return 0;
    }
    return table;
}

static bool lv_install(const LVHome *home, CLLiveSnapshot *snapshot, CLLiveBakeResult *bake,
                       long previousHandling, double turnSpeed, NSString **why)
{
    LVBuild build;
    memset(&build, 0, sizeof(build));
    LVBuild *b = &build;

    b->invocationClass = r_class("NSInvocation");
    b->signatureClass = r_class("NSMethodSignature");
    uint64_t arrayClass = r_class("NSMutableArray");
    b->keep = r_is_objc_ptr(arrayClass) ? lv_send(arrayClass, "new", 0, 0, 0, 0) : 0;
    b->scratch = lv_call("calloc", 1, 16, 0, 0);
    b->slots = lv_call("calloc", LV_SLOT_COUNT, 8, 0, 0);
    if (!r_is_objc_ptr(b->invocationClass) || !r_is_objc_ptr(b->signatureClass) ||
        !r_is_objc_ptr(b->keep) || !b->scratch || !b->slots) {
        if (why) *why = @"Could not allocate working objects in SpringBoard.";
        return false;
    }
    {
        uint64_t empty = lv_send(r_class("NSArray"), "array", 0, 0, 0, 0);
        b->formatArguments = lv_array(b);
        for (int i = 0; i < 4; i++) lv_add(b, b->formatArguments, empty);
    }

    const double width = snapshot.scrollWidth;
    const double pitch = snapshot.pagePitch;
    NSString *P = lv_num(pitch);

    uint64_t table = lv_ship_table(b, bake);
    if (!table || b->failed) {
        if (why) *why = @"SpringBoard could not load the baked animations.";
        r_release(b->keep);
        return false;
    }

    uint64_t pageLayers = 0;
    {
        uint64_t key = r_nsstr_retained("layer");
        pageLayers = key ? lv_main_retained(home->lists, "valueForKey:", key, 0) : 0;
        if (key) r_release(key);
        if (pageLayers) {
            lv_keep(b, pageLayers);
            r_release(pageLayers);
        }
    }
    if (!pageLayers || b->failed) {
        if (why) *why = @"Could not read the page layers.";
        r_release(b->keep);
        return false;
    }

    uint64_t animationKey = lv_string(b, CLLiveAnimationKey.UTF8String);
    uint64_t tableKey = lv_string(b, CLLiveTableKeyName.UTF8String);
    uint64_t timeOffsetKey = lv_string(b, "timeOffset");
    uint64_t speedKey = lv_string(b, "speed");

    // --- expressions ------------------------------------------------------
    // The scroll layer's bounds origin is the content offset. Pages are "in
    // transit" while that offset is not a whole number of page turns (within
    // about a point); the width test switches everything off if the screen
    // changes size (rotation) until the effect is applied again.
    NSString *transit = [NSString stringWithFormat:
        @"(bounds.#size.width > %@ AND bounds.#size.width < %@ AND "
        @"(bounds.origin.x / %@ - floor:(bounds.origin.x / %@)) > 0.002 AND "
        @"(bounds.origin.x / %@ - floor:(bounds.origin.x / %@)) < 0.998)",
        lv_num(width - 0.5), lv_num(width + 0.5), P, P, P, P];
    uint64_t timeExpr = lv_expression(b, [NSString stringWithFormat:
        @"TERNARY(%@, %@ + bounds.origin.x / %@, 0)", transit, lv_num(CLLiveTimeBase), P]);
    uint64_t speedExpr = lv_expression(b, [NSString stringWithFormat:@"TERNARY(%@, 0, 1)", transit]);

    NSString *iconKeyL = lv_icon_key(@"$l.", bake, pitch);
    uint64_t unboundIcons = lv_expression(b, [NSString stringWithFormat:
        @"TERNARY(sublayers != nil, SUBQUERY(sublayers, $l, "
        @"FUNCTION($l.superlayer.superlayer.%@, 'objectForKey:', %@) != nil AND %@ != %@), %@)",
        CLLiveTableKeyName, iconKeyL, lv_bound_key(@"$l"), iconKeyL, LV_EMPTY]);
    uint64_t iconAnimation = lv_expression(b, [NSString stringWithFormat:
        @"TERNARY(SELF != nil, FUNCTION(superlayer.superlayer.%@, 'objectForKey:', %@), nil)",
        CLLiveTableKeyName, lv_icon_key(@"", bake, pitch)]);

    NSString *pageKeyP = lv_page_key(@"$p.", pitch);
    uint64_t unboundPages = lv_expression(b, [NSString stringWithFormat:
        @"TERNARY(sublayers != nil, SUBQUERY(sublayers, $p, "
        @"FUNCTION($p.superlayer.%@, 'objectForKey:', %@) != nil AND %@ != %@), %@)",
        CLLiveTableKeyName, pageKeyP, lv_bound_key(@"$p"), pageKeyP, LV_EMPTY]);
    uint64_t pageAnimation = lv_expression(b, [NSString stringWithFormat:
        @"TERNARY(SELF != nil, FUNCTION(superlayer.%@, 'objectForKey:', %@), nil)",
        CLLiveTableKeyName, lv_page_key(@"", pitch)]);

    // The pages on screen and one either side, picked by how many page turns
    // the scroll view is past each page's own position.
    NSString *distance = [NSString stringWithFormat:
        @"(($p.superlayer.bounds.origin.x - $p.position.x + $p.bounds.#size.width * $p.anchorPoint.x) / %@)", P];
    enum { kMaxNear = 8 };
    uint64_t nearExpr[kMaxNear];
    int nearCount = 0;
    for (int turn = -(snapshot.visibleSlots + 1); turn <= 1 && nearCount < kMaxNear; turn++) {
        nearExpr[nearCount++] = lv_expression(b, [NSString stringWithFormat:
            @"FUNCTION(SUBQUERY(SELF, $p, %@ > %@ AND %@ <= %@), 'firstObject')",
            distance, lv_num(turn - 0.5), distance, lv_num(turn + 0.5)]);
    }
    if (b->failed) {
        if (why) *why = @"SpringBoard rejected one of the scroll expressions.";
        r_release(b->keep);
        return false;
    }

    // --- tick: scrub the pages from the scroll position ---------------------
    uint64_t tickList = lv_array(b);
    {
        uint64_t evalTime = lv_evaluate(b, timeExpr, home->scrollLayer);
        lv_add(b, tickList, evalTime);
        lv_store(b, tickList, evalTime, LV_SLOT_TIME);
        uint64_t setTime = lv_invocation(b, pageLayers, "setValue:forKey:", "v@:@@");
        lv_set_argument(b, setTime, 3, timeOffsetKey);
        lv_load(b, tickList, setTime, 2, LV_SLOT_TIME);
        lv_add(b, tickList, setTime);

        uint64_t evalSpeed = lv_evaluate(b, speedExpr, home->scrollLayer);
        lv_add(b, tickList, evalSpeed);
        lv_store(b, tickList, evalSpeed, LV_SLOT_SPEED);
        uint64_t setSpeed = lv_invocation(b, pageLayers, "setValue:forKey:", "v@:@@");
        lv_set_argument(b, setSpeed, 3, speedKey);
        lv_load(b, tickList, setSpeed, 2, LV_SLOT_SPEED);
        lv_add(b, tickList, setSpeed);
    }
    uint64_t tick = lv_run_all(b, tickList);

    // --- what runs the tick -------------------------------------------------
    uint64_t updateClass = r_class("UIUpdateLink");
    bool update = r_is_objc_ptr(updateClass);
    uint64_t linkClass = update ? updateClass : r_class("CADisplayLink");
    uint64_t link = 0;
    if (tick && update) {
        link = lv_main_retained(linkClass, "updateLinkForView:", home->scrollView, 0);
    } else if (tick && r_is_objc_ptr(linkClass)) {
        link = lv_main_retained(linkClass, "displayLinkWithTarget:selector:", tick, r_sel("invoke"));
    }
    if (lv_keep(b, link)) {
        r_release(link);
        if (update) {
            uint64_t phase = lv_main(r_class("UIUpdateActionPhase"), "beforeCATransactionCommit", 0, 0, 0, 0);
            lv_main(link, "setEnabled:", 0, 0, 0, 0);
            if (r_is_objc_ptr(phase)) {
                // The link traps if it is configured before it has an action.
                lv_main(link, "addActionToPhase:target:selector:", phase, tick, r_sel("invoke"), 0);
                lv_main(link, "setRequiresContinuousUpdates:", 1, 0, 0, 0);
            }
            if (!r_is_objc_ptr(phase) || !r_last_main_ok()) b->failed = true;
        } else {
            lv_main(link, "setPaused:", 1, 0, 0, 0);
            lv_main(link, "setPreferredFramesPerSecond:", 120, 0, 0, 0);
        }
    }
    uint64_t wake = lv_invocation(b, link, update ? "setEnabled:" : "setPaused:", "v@:B");
    lv_set_argument(b, wake, 2, update ? 1 : 0);

    // Stays on if the scroll view is still between pages.
    uint64_t runExpr = lv_expression(b, [NSString stringWithFormat:@"TERNARY(%@, %d, %d)",
                                         transit, update ? 1 : 0, update ? 0 : 1]);
    uint64_t restList = lv_array(b);
    lv_add(b, restList, tick);
    uint64_t evalRun = lv_evaluate(b, runExpr, home->scrollLayer);
    lv_add(b, restList, evalRun);
    lv_store(b, restList, evalRun, LV_SLOT_RUN);
    uint64_t setRun = lv_invocation(b, link, "setValue:forKey:", "v@:@@");
    lv_set_argument(b, setRun, 3, lv_string(b, update ? "enabled" : "paused"));
    lv_load(b, restList, setRun, 2, LV_SLOT_RUN);
    lv_add(b, restList, setRun);
    uint64_t rest = lv_run_all(b, restList);

    // --- heal: give layers the animation for where they are now -------------
    uint64_t bindPages = lv_bind_block(b, unboundPages, pageAnimation, home->scrollLayer, 5, animationKey);
    uint64_t bindIcons = lv_bind_block(b, unboundIcons, iconAnimation, 0, 6, animationKey);
    uint64_t healList = lv_array(b);
    lv_add(b, healList, wake);
    if (previousHandling >= 0) {
        // SpringBoard may put its own handling back (it owns the setting);
        // asking again is free when nothing changed.
        uint64_t showAll = lv_invocation(b, home->folderView, "setIconVisibilityHandling:", "v@:q");
        lv_set_argument(b, showAll, 2, LV_HANDLING_ALL_PAGES);
        lv_add(b, healList, showAll);
        uint64_t layout = lv_invocation(b, lv_keep(b, home->lists), "makeObjectsPerformSelector:", "v@::");
        lv_set_argument(b, layout, 2, r_sel("layoutIconsIfNeeded"));
        lv_add(b, healList, layout);
    }
    lv_add(b, healList, bindPages);
    for (int k = 0; k < nearCount; k++) {
        uint64_t pick = lv_evaluate(b, nearExpr[k], pageLayers);
        lv_add(b, healList, pick);
        lv_store(b, healList, pick, LV_SLOT_PAGE);
        lv_add(b, healList, bindIcons);
    }
    uint64_t heal = lv_run_all(b, healList);
    if (b->failed || !tick || !heal || !rest || !bindPages || !bindIcons) {
        if (why) *why = @"Could not build the scroll handlers in SpringBoard.";
        r_release(b->keep);
        return false;
    }

    // --- bind every page now -----------------------------------------------
    lv_main(home->scrollLayer, "setValue:forKey:", table, tableKey, 0, 0);
    if (!r_last_main_ok()) {
        if (why) *why = @"Could not attach the animation table.";
        r_release(b->keep);
        return false;
    }
    bool ok = lv_invoke_main(bindPages);
    uint64_t pageCount = lv_send(pageLayers, "count", 0, 0, 0, 0);
    if (pageCount > 64) pageCount = 64;
    for (uint64_t p = 0; p < pageCount; p++) {
        uint64_t layer = lv_send(pageLayers, "objectAtIndex:", p, 0, 0, 0);
        if (!r_is_objc_ptr(layer) || !ch_remote_write64(lv_slot(b, LV_SLOT_PAGE), layer)) continue;
        ok = lv_invoke_main(bindIcons) && ok;
    }
    ch_remote_write64(lv_slot(b, LV_SLOT_PAGE), 0);

    if (!ok) {
        if (why) *why = @"SpringBoard could not add the animations to the pages.";
        r_release(b->keep);
        return false;
    }

    double pull = 0, friction = 0;
    bool paging = lv_paging_read(home->scrollView, &pull, &friction);
    uint64_t pagingText = lv_string(b, paging
        ? [NSString stringWithFormat:@"%.17g %.17g", pull, friction].UTF8String : "-");
    if (!pagingText) {
        if (why) *why = @"Could not store the page turn speed.";
        r_release(b->keep);
        return false;
    }

    // --- let scrolling drive it ----------------------------------------------
    uint64_t state = lv_send(arrayClass, "new", 0, 0, 0, 0);
    lv_send(state, "addObject:", tick, 0, 0, 0);
    lv_send(state, "addObject:", heal, 0, 0, 0);
    lv_send(state, "addObject:", pageLayers, 0, 0, 0);
    lv_send(state, "addObject:", link, 0, 0, 0);
    lv_send(state, "addObject:", wake, 0, 0, 0);
    lv_send(state, "addObject:", rest, 0, 0, 0);
    lv_send(state, "addObject:", pagingText, 0, 0, 0);
    lv_send(state, "addObject:", b->keep, 0, 0, 0);
    uint64_t expected = LV_STATE_BASE_COUNT;
    if (previousHandling >= 0) {
        uint64_t number = lv_send(r_class("NSNumber"), "numberWithInteger:", (uint64_t)previousHandling, 0, 0, 0);
        lv_send(state, "addObject:", home->folderView, 0, 0, 0);
        lv_send(state, "addObject:", number, 0, 0, 0);
        expected = LV_STATE_FULL_COUNT;
    }
    if (!r_is_objc_ptr(state) || lv_send(state, "count", 0, 0, 0, 0) != expected) {
        if (why) *why = @"Could not record the install in SpringBoard.";
        r_release(b->keep);
        return false;
    }
    // From here the scroll view owns everything through the state array.
    lv_call("objc_setAssociatedObject", home->scrollView, lv_state_key(), state, 1);
    ok = r_last_call_ok();
    r_release(b->keep);

    // SpringBoard's own notifications also cover page turns nobody dragged.
    // They come from the folder controller, so they are not tied to an object;
    // one from another folder only wakes the link until that scroll ends.
    const struct { const char *name; uint64_t run, object; } events[] = {
        { "_UIScrollViewWillBeginDraggingNotification", heal, home->scrollView },
        { "SBFolderControllerWillBeginScrollingNotification", wake, 0 },
        { "_UIScrollViewDidEndDeceleratingNotification", rest, home->scrollView },
        { "_UIScrollViewAnimationEndedNotification", rest, home->scrollView },
        { "_UIScrollViewDidEndDraggingNotification", rest, home->scrollView },
        { "SBFolderControllerDidEndScrollingNotification", rest, 0 },
    };
    uint64_t centerClass = r_class("NSNotificationCenter");
    uint64_t center = r_is_objc_ptr(centerClass) ? lv_send(centerClass, "defaultCenter", 0, 0, 0, 0) : 0;
    ok = ok && r_is_objc_ptr(center);
    for (size_t i = 0; ok && i < sizeof(events) / sizeof(events[0]); i++) {
        uint64_t name = r_nsstr_retained(events[i].name);
        ok = name != 0;
        if (!ok) break;
        lv_main(center, "addObserver:selector:name:object:", events[i].run, r_sel("invoke"), name, events[i].object);
        ok = r_last_main_ok();
        r_release(name);
    }

    uint64_t runLoopClass = r_class("NSRunLoop");
    uint64_t runLoop = ok && !update && r_is_objc_ptr(runLoopClass) ? lv_main(runLoopClass, "mainRunLoop", 0, 0, 0, 0) : 0;
    uint64_t modes = r_is_objc_ptr(runLoop) ? r_nsstr_retained("kCFRunLoopCommonModes") : 0;
    if (ok && !update) ok = modes != 0;
    if (ok && !update) {
        lv_main(link, "addToRunLoop:forMode:", runLoop, modes, 0, 0);
        ok = r_last_main_ok();
    }
    if (modes) r_release(modes);

    if (ok && turnSpeed != 1.0) {
        if (paging) {
            double fastPull = pull, fastFriction = friction;
            lv_paging_scale(turnSpeed, &fastPull, &fastFriction);
            ok = lv_paging_write(home->scrollView, fastPull, fastFriction);
            lv_log(@"page turn speed %.2fx", turnSpeed);
        } else {
            lv_log(@"page turn speed not available on this iOS version");
        }
    }

    ok = ok && lv_invoke_main(rest) && !ch_remote_session_is_broken();
    if (!ok) {
        if (why) *why = @"SpringBoard stopped responding while the effect was being switched on.";
        if (!ch_remote_session_is_broken()) lv_remove_state(home, state);
        r_release(state);
        return false;
    }
    r_release(state);
    lv_log(@"installed (%@), %d invocations", update ? @"update link" : @"display link", b->built);
    return true;
}

#pragma mark - Public API

int cl_live_installed(void)
{
    if (!ch_remote_get_session()) return 0;
    LVHome homes[LV_MAX_HOMES];
    int count = lv_find_homes(homes, LV_MAX_HOMES, NULL);
    int installed = 0;
    for (int i = 0; i < count; i++) {
        if (lv_existing_state(homes[i].scrollView)) installed = 1;
    }
    lv_release_homes(homes, count);
    return installed;
}

int cl_live_remove(char *msg, int cap)
{
    if (!ch_remote_get_session()) {
        lv_out(msg, cap, @"No SpringBoard RemoteCall session.");
        return 0;
    }
    int oldMode = r_settle_get_mode();
    r_settle_set_mode(2);
    int rc = 0;
    LVHome homes[LV_MAX_HOMES];
    NSString *why = nil;
    int count = lv_find_homes(homes, LV_MAX_HOMES, &why);
    if (count == 0) {
        lv_out(msg, cap, why ?: @"Home screen not found.");
    } else {
        int removed = 0, partial = 0;
        for (int i = 0; i < count; i++) {
            uint64_t state = lv_existing_state(homes[i].scrollView);
            if (!state) continue;
            if (lv_remove_state(&homes[i], state)) removed++; else partial++;
        }
        if (removed + partial == 0) {
            lv_out(msg, cap, @"Cylinder Live is not installed in this SpringBoard.");
            rc = 2;
        } else if (partial) {
            lv_out(msg, cap, @"Removed the scroll handlers; some animations may remain until a respring.");
            rc = 1;
        } else {
            lv_out(msg, cap, @"Removed Cylinder Live from the home screen.");
            rc = 1;
        }
        lv_release_homes(homes, count);
    }
    r_settle_set_mode(oldMode);
    return rc;
}

/// Applies to one home screen. Returns the number of animated layers, or -1.
static long lv_apply_home(const LVHome *home, CLCylinderEngine *engine, int scriptIndex,
                          int samplesPerSide, double turnSpeed, NSString **why)
{
    uint64_t existing = lv_existing_state(home->scrollView);
    if (existing) {
        lv_remove_state(home, existing);
        lv_log(@"removed the previous install");
    }

    long previousHandling = lv_show_all_icons(home);
    uint64_t firstList = lv_send(home->lists, "firstObject", 0, 0, 0, 0);
    static const char *const kLayoutSels[] = { "layoutIconsNow", "layoutIconsIfNeeded", NULL };
    for (int i = 0; kLayoutSels[i]; i++) {
        if (!r_is_objc_ptr(firstList) || !r_responds_main(firstList, kLayoutSels[i])) continue;
        lv_main(home->lists, "makeObjectsPerformSelector:", r_sel(kLayoutSels[i]), 0, 0, 0);
        break;
    }

    CLLiveSnapshot *snapshot = lv_snapshot(home, why);
    if (!snapshot) return -1;
    NSUInteger icons = 0;
    for (CLLivePage *page in snapshot.pages) icons += page.icons.count;
    lv_log(@"layout: %lu pages, %lu icons, screen %.0fx%.0f, %d page(s) across, grid %dx%d",
           (unsigned long)snapshot.pages.count, (unsigned long)icons,
           snapshot.scrollWidth, snapshot.screenHeight, snapshot.visibleSlots,
           snapshot.columns, snapshot.rows);

    CLLiveBakeResult *bake = CLLiveBake(snapshot, engine, scriptIndex, samplesPerSide);
    if (!bake.archive) {
        if (why) *why = bake.message.length ? bake.message : @"The effect could not be baked.";
        return -1;
    }
    lv_log(@"baked %lu page and %lu icon animations, %lu samples, %lu bytes (%lu packed)",
           (unsigned long)bake.animatedPageCount, (unsigned long)bake.animatedIconCount,
           (unsigned long)bake.sampleCount, (unsigned long)bake.archivedLength,
           (unsigned long)bake.archive.length);
    if (bake.message.length) lv_log(@"script messages: %@", bake.message);

    if (!lv_install(home, snapshot, bake, previousHandling, turnSpeed, why)) return -1;
    return (long)(bake.animatedPageCount + bake.animatedIconCount);
}

int cl_live_apply(const char *const *paths, int count, int randomize,
                  int samplesPerSide, double turnSpeed, char *msg, int cap, char *log, int logCap)
{
    turnSpeed = isfinite(turnSpeed) && turnSpeed > 0 ? fmin(fmax(turnSpeed, 0.25), 4.0) : 1.0;
    gLVTrace = [NSMutableString string];
    int rc = 0;
    NSString *result = nil;
    CLCylinderEngine *engine = NULL;
    LVHome homes[LV_MAX_HOMES];
    int homeCount = 0;
    int oldMode = -1;

    do {
        if (!ch_remote_get_session()) {
            result = @"No SpringBoard RemoteCall session.";
            break;
        }
        if (!paths || count <= 0) {
            result = @"Select at least one effect first.";
            break;
        }
        engine = cl_engine_create(paths, count, 0);
        if (!engine || cl_engine_loaded_count(engine) <= 0) {
            const char *errors = engine ? cl_engine_error_log(engine) : NULL;
            result = errors && errors[0]
                ? [NSString stringWithFormat:@"No effect could be loaded: %s", errors]
                : @"No effect could be loaded.";
            break;
        }
        int loaded = cl_engine_loaded_count(engine);
        // Randomize = per-page live random: CLLiveBake(-2) picks a random
        // selected effect for every page; non-random runs all selected scripts together.
        (void)loaded;
        int scriptIndex = randomize ? -2 : -1;

        oldMode = r_settle_get_mode();
        r_settle_set_mode(2);

        NSString *why = nil;
        homeCount = lv_find_homes(homes, LV_MAX_HOMES, &why);
        if (homeCount == 0) {
            result = why ?: @"Home screen not found.";
            break;
        }

        int applied = 0;
        long animated = 0;
        NSString *firstFailure = nil;
        for (int i = 0; i < homeCount; i++) {
            if (homeCount > 1) lv_log(@"home screen %d of %d", i + 1, homeCount);
            NSString *homeWhy = nil;
            long layers = lv_apply_home(&homes[i], engine, scriptIndex,
                                        samplesPerSide > 0 ? samplesPerSide : 40, turnSpeed, &homeWhy);
            if (layers < 0) {
                lv_log(@"not applied: %@", homeWhy ?: @"unknown reason");
                if (!firstFailure) firstFailure = homeWhy ?: @"Install failed.";
                if (ch_remote_session_is_broken()) break;
                continue;
            }
            applied++;
            animated += layers;
        }
        if (ch_remote_session_is_broken()) {
            // It may have restarted, which removes anything already applied.
            result = firstFailure ?: @"SpringBoard stopped responding.";
            break;
        }
        if (applied == 0) {
            result = firstFailure ?: @"Install failed.";
            break;
        }
        if (homeCount > 1) {
            result = [NSString stringWithFormat:@"Live on %d of %d home screens (%ld pages and icons animated).",
                      applied, homeCount, animated];
        } else {
            result = [NSString stringWithFormat:@"Live on the home screen (%ld pages and icons animated).", animated];
        }
        rc = 1;
    } while (0);

    lv_release_homes(homes, homeCount);
    if (oldMode >= 0) r_settle_set_mode(oldMode);
    if (engine) cl_engine_destroy(engine);
    lv_out(msg, cap, result);
    lv_log(@"%@", result ?: @"");
    lv_out(log, logCap, gLVTrace);
    gLVTrace = nil;
    return rc;
}
