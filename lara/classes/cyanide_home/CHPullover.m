//
//  CHPullover.m
//  lara-f2 — Pullover Lite: swipe from a screen edge to pick one of up to
//  4 apps. The chosen app opens in a small floating window hosted by
//  SpringBoard, so the app behind it stays visible. Left-handed mode puts
//  the swipe edge and app list on the right. No bottom dot.
//
//  The SpringBoard UI only records the chosen bundle id in a hidden label.
//  A lara-side background loop reads that label and attaches the app scene
//  through the existing stage strip helpers.
//

#import "CHome.h"
#import "CHInternal.h"
#import "CHRemote.h"
#import "../cyanide_status/stagestrip.h"
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import <math.h>
#import <stdio.h>
#import <string.h>

static volatile int g_ch_pl_loop_run = 0;
static volatile int g_ch_pl_loop_started = 0;
static double g_ch_pl_app_x = 0.0, g_ch_pl_app_y = 0.0;
static double g_ch_pl_app_w = 0.0, g_ch_pl_app_h = 0.0;

static uint64_t ch_pl_make_invocation(uint64_t target, const char *selName,
                                      const void *arg, size_t argSize)
{
    if (!r_is_objc_ptr(target) || !selName) return 0;
    uint64_t sel = r_sel(selName);
    if (!sel) return 0;
    uint64_t sig = r_msg2_main(target, "methodSignatureForSelector:", sel, 0, 0, 0);
    uint64_t NSInvocation = r_class("NSInvocation");
    uint64_t inv = (r_is_objc_ptr(NSInvocation) && r_is_objc_ptr(sig))
        ? r_msg2_main(NSInvocation, "invocationWithMethodSignature:", sig, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(inv)) return 0;
    r_msg2_main(inv, "setTarget:", target, 0, 0, 0);
    r_msg2_main(inv, "setSelector:", sel, 0, 0, 0);
    if (arg && argSize > 0) {
        uint64_t buf = r_dlsym_call(R_TIMEOUT, "malloc", argSize, 0, 0, 0, 0, 0, 0, 0);
        if (buf) {
            ch_remote_write(buf, arg, argSize);
            r_msg2_main(inv, "setArgument:atIndex:", buf, 2, 0, 0);
            r_free(buf);
        }
    }
    r_msg2_main(inv, "retainArguments", 0, 0, 0, 0);
    return inv;
}

static uint64_t ch_pl_bool_invocation(uint64_t target, const char *selName, bool value)
{
    uint8_t b = value ? 1 : 0;
    return ch_pl_make_invocation(target, selName, &b, sizeof(b));
}

static uint64_t ch_pl_object_invocation(uint64_t target, const char *selName, uint64_t object)
{
    return ch_pl_make_invocation(target, selName, &object, sizeof(object));
}

static void ch_pl_retain_action(uint64_t owner, uint64_t target)
{
    if (!r_is_objc_ptr(owner) || !r_is_objc_ptr(target)) return;
    uint64_t key = r_sel("chPulloverActionTargets");
    if (!key) return;
    uint64_t arr = r_dlsym_call(R_TIMEOUT, "objc_getAssociatedObject",
                                owner, key, 0, 0, 0, 0, 0, 0);
    if (!r_is_objc_ptr(arr)) {
        uint64_t NSMutableArray = r_class("NSMutableArray");
        arr = r_is_objc_ptr(NSMutableArray)
            ? r_msg2_main(NSMutableArray, "array", 0, 0, 0, 0) : 0;
        if (!r_is_objc_ptr(arr)) return;
        r_dlsym_call(R_TIMEOUT, "objc_setAssociatedObject",
                     owner, key, arr, 1, 0, 0, 0, 0);
    }
    r_msg2_main(arr, "addObject:", target, 0, 0, 0);
}

static void ch_pl_add_action(uint64_t control, uint64_t inv)
{
    if (!r_is_objc_ptr(control) || !r_is_objc_ptr(inv)) return;
    uint64_t invokeSel = r_sel("invoke");
    if (!invokeSel) return;
    r_msg2_main(control, "addTarget:action:forControlEvents:",
                inv, invokeSel, 64 /* UIControlEventTouchUpInside */, 0);
    ch_pl_retain_action(control, inv);
}

static void ch_pl_send_double(uint64_t obj, const char *selName, double v)
{
    if (!r_is_objc_ptr(obj)) return;
    r_msg2_main_raw(obj, selName, &v, sizeof(v), NULL, 0, NULL, 0, NULL, 0);
}

static void ch_pl_set_frame(uint64_t view, double x, double y, double w, double h)
{
    double rect[4] = { x, y, w, h };
    r_msg2_main_raw(view, "setFrame:", rect, sizeof(rect), NULL, 0, NULL, 0, NULL, 0);
}

static uint64_t ch_pl_window_scene(uint64_t app)
{
    uint64_t win = r_is_objc_ptr(app) ? r_msg2_main(app, "keyWindow", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(win)) {
        uint64_t wins = r_is_objc_ptr(app) ? r_msg2_main(app, "windows", 0, 0, 0, 0) : 0;
        uint64_t count = r_is_objc_ptr(wins) ? r_msg2_main(wins, "count", 0, 0, 0, 0) : 0;
        if (count > 0 && count < 64)
            win = r_msg2_main(wins, "objectAtIndex:", 0, 0, 0, 0);
    }
    return r_is_objc_ptr(win) ? r_msg2_main(win, "windowScene", 0, 0, 0, 0) : 0;
}

static uint64_t ch_pl_make_window(uint64_t scene, double level)
{
    uint64_t UIWindow = r_class("UIWindow");
    uint64_t alloc = r_is_objc_ptr(UIWindow) ? r_msg2_main(UIWindow, "alloc", 0, 0, 0, 0) : 0;
    uint64_t win = (r_is_objc_ptr(alloc) && r_is_objc_ptr(scene))
        ? r_msg2_main(alloc, "initWithWindowScene:", scene, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(win)) return 0;
    ch_pl_send_double(win, "setWindowLevel:", level);
    uint64_t UIColor = r_class("UIColor");
    uint64_t clear = r_is_objc_ptr(UIColor) ? r_msg2_main(UIColor, "clearColor", 0, 0, 0, 0) : 0;
    if (r_is_objc_ptr(clear)) r_msg2_main(win, "setBackgroundColor:", clear, 0, 0, 0);
    if (r_responds_main(win, "setOpaque:")) r_msg2_main(win, "setOpaque:", 0, 0, 0, 0);
    r_msg2_main(win, "setUserInteractionEnabled:", 1, 0, 0, 0);
    return win;
}

static uint64_t ch_pl_color(double white, double alpha)
{
    uint64_t UIColor = r_class("UIColor");
    if (!r_is_objc_ptr(UIColor)) return 0;
    return r_msg2_main_raw(UIColor, "colorWithWhite:alpha:",
                           &white, sizeof(white), &alpha, sizeof(alpha),
                           NULL, 0, NULL, 0);
}

static uint64_t ch_pl_get_associated(uint64_t app, const char *keyName)
{
    uint64_t key = r_sel(keyName);
    if (!r_is_objc_ptr(app) || !key) return 0;
    return r_dlsym_call(R_TIMEOUT, "objc_getAssociatedObject",
                        app, key, 0, 0, 0, 0, 0, 0);
}

static void ch_pl_set_associated(uint64_t app, const char *keyName, uint64_t value)
{
    uint64_t key = r_sel(keyName);
    if (!r_is_objc_ptr(app) || !key) return;
    r_dlsym_call(R_TIMEOUT, "objc_setAssociatedObject",
                 app, key, value, 1, 0, 0, 0, 0);
}

static uint64_t ch_pl_make_command_label(uint64_t app)
{
    uint64_t UILabel = r_class("UILabel");
    uint64_t label = r_is_objc_ptr(UILabel)
        ? r_msg2_main(r_msg2_main(UILabel, "alloc", 0, 0, 0, 0), "init", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(label)) return 0;
    r_msg2_main(label, "setHidden:", 1, 0, 0, 0);
    ch_pl_set_associated(app, "chPulloverCommandLabel", label);
    return label;
}

static void ch_pl_set_label_text(uint64_t label, const char *text)
{
    if (!r_is_objc_ptr(label) || !text) return;
    uint64_t str = r_nsstr_retained(text);
    if (!r_is_objc_ptr(str)) return;
    r_msg2_main(label, "setText:", str, 0, 0, 0);
    r_msg2_main(str, "release", 0, 0, 0, 0);
}

static uint64_t ch_pl_command_invocation(uint64_t label, const char *command)
{
    uint64_t str = r_nsstr_retained(command);
    if (!r_is_objc_ptr(str)) return 0;
    uint64_t inv = ch_pl_object_invocation(label, "setText:", str);
    r_msg2_main(str, "release", 0, 0, 0, 0);
    return inv;
}

static bool ch_pl_open_floating_app(uint64_t app, const char *bid)
{
    uint64_t win = ch_pl_get_associated(app, "chPulloverFloatWindow");
    uint64_t content = ch_pl_get_associated(app, "chPulloverFloatContent");
    if (!r_is_objc_ptr(win) || !r_is_objc_ptr(content)) win = 0;
    if (!r_is_objc_ptr(win)) {
        // The lara process was restarted and lost the cached window pointers.
        printf("[PULLOVER] float window missing\n");
        return false;
    }
    bool ok = stagestrip_pullover_open(bid, content,
                                       g_ch_pl_app_x, g_ch_pl_app_y,
                                       g_ch_pl_app_w, g_ch_pl_app_h);
    r_msg2_main(win, "setHidden:", ok ? 0 : 1, 0, 0, 0);
    printf("[PULLOVER] open bid=%s ok=%d\n", bid, ok ? 1 : 0);
    return ok;
}

static void ch_pl_close_floating_app(uint64_t app)
{
    stagestrip_pullover_close();
    uint64_t win = ch_pl_get_associated(app, "chPulloverFloatWindow");
    if (r_is_objc_ptr(win)) r_msg2_main(win, "setHidden:", 1, 0, 0, 0);
}

// Runs on a background queue in lara. It only polls the hidden SpringBoard
// label and calls the stage strip helpers when the label changes.
static void ch_pl_loop_body(void)
{
    usleep(350000);
    while (__atomic_load_n(&g_ch_pl_loop_run, __ATOMIC_SEQ_CST)) {
        uint64_t UIApplication = r_class("UIApplication");
        uint64_t app = r_is_objc_ptr(UIApplication)
            ? r_msg2_main(UIApplication, "sharedApplication", 0, 0, 0, 0) : 0;
        uint64_t label = r_is_objc_ptr(app)
            ? ch_pl_get_associated(app, "chPulloverCommandLabel") : 0;
        char cmd[256] = {0};
        if (r_is_objc_ptr(label)) {
            uint64_t text = r_msg2_main(label, "text", 0, 0, 0, 0);
            if (r_is_objc_ptr(text)) {
                uint64_t cstr = r_msg2_main(text, "UTF8String", 0, 0, 0, 0);
                if (cstr) ch_remote_read(cstr, cmd, sizeof(cmd) - 1);
            }
        }
        if (cmd[0]) {
            // Clear first so a slow open does not repeat on the next tick.
            ch_pl_set_label_text(label, "");
            if (strcmp(cmd, "close") == 0) {
                ch_pl_close_floating_app(app);
            } else if (strncmp(cmd, "open|", 5) == 0 && cmd[5]) {
                ch_pl_open_floating_app(app, cmd + 5);
            } else {
                printf("[PULLOVER] unknown command\n");
            }
        }
        usleep(120000);
    }
    __atomic_store_n(&g_ch_pl_loop_started, 0, __ATOMIC_SEQ_CST);
}

void ch_pullover_start_loop(void)
{
    if (!__sync_bool_compare_and_swap(&g_ch_pl_loop_started, 0, 1)) return;
    __atomic_store_n(&g_ch_pl_loop_run, 1, __ATOMIC_SEQ_CST);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        ch_pl_loop_body();
    });
    printf("[PULLOVER] command loop started\n");
}

bool ch_pullover_loop_running(void)
{
    return __atomic_load_n(&g_ch_pl_loop_started, __ATOMIC_SEQ_CST) != 0;
}

static void ch_pl_stop_loop(void)
{
    __atomic_store_n(&g_ch_pl_loop_run, 0, __ATOMIC_SEQ_CST);
    for (int i = 0; i < 220 && __atomic_load_n(&g_ch_pl_loop_started, __ATOMIC_SEQ_CST); i++)
        usleep(20000);
}

bool ch_pullover_stop(void)
{
    ch_pl_stop_loop();
    uint64_t UIApplication = r_class("UIApplication");
    uint64_t app = r_is_objc_ptr(UIApplication)
        ? r_msg2_main(UIApplication, "sharedApplication", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(app)) return false;

    ch_pl_close_floating_app(app);
    const char *keys[] = {
        "chPulloverEdgeWindow", "chPulloverPanelWindow",
        "chPulloverFloatWindow", "chPulloverCommandLabel", NULL
    };
    for (int i = 0; keys[i]; i++) {
        uint64_t obj = ch_pl_get_associated(app, keys[i]);
        if (r_is_objc_ptr(obj)) {
            r_msg2_main(obj, "setHidden:", 1, 0, 0, 0);
            ch_pl_set_associated(app, keys[i], 0);
        }
    }
    ch_logf("[PULLOVER] stopped\n");
    return true;
}

bool ch_pullover_apply(const char *spec, bool leftHanded)
{
    uint64_t UIApplication = r_class("UIApplication");
    uint64_t app = r_is_objc_ptr(UIApplication)
        ? r_msg2_main(UIApplication, "sharedApplication", 0, 0, 0, 0) : 0;
    uint64_t scene = r_is_objc_ptr(app) ? ch_pl_window_scene(app) : 0;
    if (!r_is_objc_ptr(app) || !r_is_objc_ptr(scene)) {
        ch_logf("[PULLOVER] SpringBoard window scene unavailable\n");
        return false;
    }
    if (!spec || !*spec) {
        ch_logf("[PULLOVER] no apps configured\n");
        return false;
    }

    // Remove old windows from an earlier apply before building new ones.
    const char *oldKeys[] = {
        "chPulloverEdgeWindow", "chPulloverPanelWindow",
        "chPulloverFloatWindow", "chPulloverCommandLabel", NULL
    };
    for (int i = 0; oldKeys[i]; i++) {
        uint64_t old = ch_pl_get_associated(app, oldKeys[i]);
        if (r_is_objc_ptr(old)) {
            r_msg2_main(old, "setHidden:", 1, 0, 0, 0);
            r_msg2_main(old, "removeFromSuperview", 0, 0, 0, 0);
            ch_pl_set_associated(app, oldKeys[i], 0);
        }
    }

    CGRect b = UIScreen.mainScreen.bounds;
    double sw = isfinite(b.size.width)  && b.size.width  >= 200.0 ? b.size.width  : 390.0;
    double sh = isfinite(b.size.height) && b.size.height >= 200.0 ? b.size.height : 844.0;
    bool panelOnRight = leftHanded;

    char bids[4][128] = {{0}};
    char names[4][128] = {{0}};
    int count = 0;
    char copy[1024] = {0};
    strncpy(copy, spec, sizeof(copy) - 1);
    for (char *save = NULL, *line = strtok_r(copy, "\n", &save);
         line && count < 4;
         line = strtok_r(NULL, "\n", &save)) {
        char *bar = strchr(line, '|');
        if (bar) {
            *bar = '\0';
            snprintf(bids[count], sizeof(bids[count]), "%s", line);
            snprintf(names[count], sizeof(names[count]), "%s", bar + 1);
        } else {
            snprintf(bids[count], sizeof(bids[count]), "%s", line);
            snprintf(names[count], sizeof(names[count]), "%s", line);
        }
        if (bids[count][0]) count++;
    }
    if (count <= 0) {
        ch_logf("[PULLOVER] no apps configured\n");
        return false;
    }

    uint64_t cmdLabel = ch_pl_make_command_label(app);
    if (!r_is_objc_ptr(cmdLabel)) {
        ch_logf("[PULLOVER] command label failed\n");
        return false;
    }

    // --- Floating app window (small; app behind stays visible). ---
    double fw = sw * 0.82;
    if (fw > 350.0) fw = 350.0;
    if (fw < 220.0) fw = fmax(sw - 24.0, 180.0);
    double fh = sh * 0.62;
    if (fh < 300.0) fh = fmax(sh * 0.5, 260.0);
    double fx = panelOnRight ? 10.0 : (sw - fw - 10.0);
    double fy = fmax(64.0, (sh - fh) / 2.0);
    g_ch_pl_app_x = fx; g_ch_pl_app_y = fy; g_ch_pl_app_w = fw; g_ch_pl_app_h = fh;

    uint64_t floatWin = ch_pl_make_window(scene, 1000002.0);
    if (!r_is_objc_ptr(floatWin)) {
        ch_logf("[PULLOVER] float UIWindow failed\n");
        return false;
    }
    ch_pl_set_frame(floatWin, fx, fy, fw, fh);
    uint64_t black = ch_pl_color(0.02, 1.0);
    if (r_is_objc_ptr(black)) r_msg2_main(floatWin, "setBackgroundColor:", black, 0, 0, 0);
    r_msg2_main(floatWin, "setClipsToBounds:", 1, 0, 0, 0);
    uint64_t floatLayer = r_msg2_main(floatWin, "layer", 0, 0, 0, 0);
    if (r_is_objc_ptr(floatLayer)) {
        ch_pl_send_double(floatLayer, "setCornerRadius:", 22.0);
        r_msg2_main(floatLayer, "setMasksToBounds:", 1, 0, 0, 0);
        uint64_t white = ch_pl_color(1.0, 0.25);
        if (r_is_objc_ptr(white)) {
            uint64_t cg = r_msg2_main(white, "CGColor", 0, 0, 0, 0);
            if (r_is_objc_ptr(cg)) r_msg2_main(floatLayer, "setBorderColor:", cg, 0, 0, 0);
        }
        ch_pl_send_double(floatLayer, "setBorderWidth:", 1.0);
    }

    uint64_t content = r_msg2_main(r_class("UIView"), "new", 0, 0, 0, 0);
    if (!r_is_objc_ptr(content)) {
        ch_logf("[PULLOVER] float content view failed\n");
        return false;
    }
    ch_pl_set_frame(content, 0.0, 0.0, fw, fh);
    r_msg2_main(content, "setClipsToBounds:", 1, 0, 0, 0);
    r_msg2_main(content, "setUserInteractionEnabled:", 1, 0, 0, 0);
    r_msg2_main(floatWin, "addSubview:", content, 0, 0, 0);

    // Small close button on top of the floating app.
    uint64_t UIButton = r_class("UIButton");
    uint64_t closeBtn = r_is_objc_ptr(UIButton)
        ? r_msg2_main(UIButton, "buttonWithType:", 0, 0, 0, 0) : 0;
    if (r_is_objc_ptr(closeBtn)) {
        ch_pl_set_frame(closeBtn, fw - 40.0, 8.0, 32.0, 32.0);
        uint64_t xObj = r_nsstr_retained("×");
        if (r_is_objc_ptr(xObj)) {
            r_msg2_main(closeBtn, "setTitle:forState:", xObj, 0, 0, 0);
            r_msg2_main(xObj, "release", 0, 0, 0, 0);
        }
        uint64_t wcol = ch_pl_color(1.0, 1.0);
        if (r_is_objc_ptr(wcol)) r_msg2_main(closeBtn, "setTitleColor:forState:", wcol, 0, 0, 0);
        uint64_t bg = ch_pl_color(0.0, 0.65);
        if (r_is_objc_ptr(bg)) r_msg2_main(closeBtn, "setBackgroundColor:", bg, 0, 0, 0);
        r_msg2_main(closeBtn, "setClipsToBounds:", 1, 0, 0, 0);
        uint64_t cl = r_msg2_main(closeBtn, "layer", 0, 0, 0, 0);
        if (r_is_objc_ptr(cl)) ch_pl_send_double(cl, "setCornerRadius:", 16.0);
        uint64_t closeInv = ch_pl_command_invocation(cmdLabel, "close");
        if (r_is_objc_ptr(closeInv)) ch_pl_add_action(closeBtn, closeInv);
        r_msg2_main(floatWin, "addSubview:", closeBtn, 0, 0, 0);
    }
    r_msg2_main(floatWin, "setHidden:", 1, 0, 0, 0);

    // --- App list panel window (hidden until the edge swipe). ---
    uint64_t panelWin = ch_pl_make_window(scene, 1000003.0);
    if (!r_is_objc_ptr(panelWin)) {
        ch_logf("[PULLOVER] panel UIWindow failed\n");
        return false;
    }
    ch_pl_set_frame(panelWin, 0.0, 0.0, sw, sh);
    uint64_t hideInv = ch_pl_bool_invocation(panelWin, "setHidden:", true);

    uint64_t dim = r_is_objc_ptr(UIButton)
        ? r_msg2_main(UIButton, "buttonWithType:", 0, 0, 0, 0) : 0;
    if (r_is_objc_ptr(dim)) {
        ch_pl_set_frame(dim, 0.0, 0.0, sw, sh);
        uint64_t dimColor = ch_pl_color(0.0, 0.10);
        if (r_is_objc_ptr(dimColor)) r_msg2_main(dim, "setBackgroundColor:", dimColor, 0, 0, 0);
        if (r_is_objc_ptr(hideInv)) ch_pl_add_action(dim, hideInv);
        r_msg2_main(panelWin, "addSubview:", dim, 0, 0, 0);
    }

    double panelW = sw * 0.78;
    if (panelW > 310.0) panelW = 310.0;
    if (panelW < 220.0) panelW = fmax(sw - 32.0, 180.0);
    double panelH = 54.0 + (double)count * 64.0 + 6.0;
    double panelX = panelOnRight ? (sw - panelW - 8.0) : 8.0;
    double panelY = fmax(80.0, (sh - panelH) / 2.0);

    uint64_t panel = r_msg2_main(r_class("UIView"), "new", 0, 0, 0, 0);
    if (!r_is_objc_ptr(panel)) {
        ch_logf("[PULLOVER] panel view failed\n");
        return false;
    }
    ch_pl_set_frame(panel, panelX, panelY, panelW, panelH);
    uint64_t bgColor = ch_pl_color(0.08, 0.94);
    if (r_is_objc_ptr(bgColor)) r_msg2_main(panel, "setBackgroundColor:", bgColor, 0, 0, 0);
    r_msg2_main(panel, "setClipsToBounds:", 1, 0, 0, 0);
    uint64_t panelLayer = r_msg2_main(panel, "layer", 0, 0, 0, 0);
    if (r_is_objc_ptr(panelLayer)) {
        ch_pl_send_double(panelLayer, "setCornerRadius:", 22.0);
        r_msg2_main(panelLayer, "setMasksToBounds:", 1, 0, 0, 0);
    }

    uint64_t UILabel = r_class("UILabel");
    uint64_t label = r_is_objc_ptr(UILabel)
        ? r_msg2_main(r_msg2_main(UILabel, "alloc", 0, 0, 0, 0), "init", 0, 0, 0, 0) : 0;
    if (r_is_objc_ptr(label)) {
        ch_pl_set_frame(label, 16.0, 12.0, panelW - 32.0, 28.0);
        uint64_t title = r_nsstr_retained("Pullover");
        if (r_is_objc_ptr(title)) {
            r_msg2_main(label, "setText:", title, 0, 0, 0);
            r_msg2_main(title, "release", 0, 0, 0, 0);
        }
        uint64_t white = ch_pl_color(1.0, 0.9);
        if (r_is_objc_ptr(white)) r_msg2_main(label, "setTextColor:", white, 0, 0, 0);
        r_msg2_main(panel, "addSubview:", label, 0, 0, 0);
    }

    for (int i = 0; i < count; i++) {
        uint64_t btn = r_is_objc_ptr(UIButton)
            ? r_msg2_main(UIButton, "buttonWithType:", 0, 0, 0, 0) : 0;
        if (!r_is_objc_ptr(btn)) continue;
        ch_pl_set_frame(btn, 12.0, 48.0 + (double)i * 64.0, panelW - 24.0, 56.0);
        uint64_t nameObj = r_nsstr_retained(names[i]);
        if (r_is_objc_ptr(nameObj)) {
            r_msg2_main(btn, "setTitle:forState:", nameObj, 0, 0, 0);
            r_msg2_main(nameObj, "release", 0, 0, 0, 0);
        }
        uint64_t white = ch_pl_color(1.0, 1.0);
        if (r_is_objc_ptr(white)) r_msg2_main(btn, "setTitleColor:forState:", white, 0, 0, 0);
        uint64_t btnBg = ch_pl_color(1.0, 0.14);
        if (r_is_objc_ptr(btnBg)) r_msg2_main(btn, "setBackgroundColor:", btnBg, 0, 0, 0);
        r_msg2_main(btn, "setClipsToBounds:", 1, 0, 0, 0);
        uint64_t btnLayer = r_msg2_main(btn, "layer", 0, 0, 0, 0);
        if (r_is_objc_ptr(btnLayer)) {
            ch_pl_send_double(btnLayer, "setCornerRadius:", 14.0);
            r_msg2_main(btnLayer, "setMasksToBounds:", 1, 0, 0, 0);
        }
        if (r_is_objc_ptr(hideInv)) ch_pl_add_action(btn, hideInv);
        char command[160];
        snprintf(command, sizeof(command), "open|%s", bids[i]);
        uint64_t cmdInv = ch_pl_command_invocation(cmdLabel, command);
        if (r_is_objc_ptr(cmdInv)) ch_pl_add_action(btn, cmdInv);
        r_msg2_main(panel, "addSubview:", btn, 0, 0, 0);
    }
    r_msg2_main(panelWin, "addSubview:", panel, 0, 0, 0);
    r_msg2_main(panelWin, "setHidden:", 1, 0, 0, 0);

    // --- Thin edge strip that catches the edge swipe and shows the list. ---
    uint64_t edgeWin = ch_pl_make_window(scene, 1000.0);
    if (!r_is_objc_ptr(edgeWin)) {
        ch_logf("[PULLOVER] edge UIWindow failed\n");
        return false;
    }
    double edgeW = 16.0;
    double edgeX = panelOnRight ? (sw - edgeW) : 0.0;
    double edgeInset = 88.0;
    ch_pl_set_frame(edgeWin, edgeX, edgeInset, edgeW, fmax(120.0, sh - edgeInset * 2.0));

    uint64_t edgeView = r_msg2_main(r_class("UIView"), "new", 0, 0, 0, 0);
    if (r_is_objc_ptr(edgeView)) {
        ch_pl_set_frame(edgeView, 0.0, 0.0, edgeW, fmax(120.0, sh - edgeInset * 2.0));
        r_msg2_main(edgeView, "setUserInteractionEnabled:", 1, 0, 0, 0);
        uint64_t clear = ch_pl_color(0.0, 0.0);
        if (r_is_objc_ptr(clear)) r_msg2_main(edgeView, "setBackgroundColor:", clear, 0, 0, 0);

        uint64_t showInv = ch_pl_bool_invocation(panelWin, "setHidden:", false);
        uint64_t invokeSel = r_sel("invoke");
        uint64_t UIScreenEdgePan = r_class("UIScreenEdgePanGestureRecognizer");
        uint64_t alloc = r_is_objc_ptr(UIScreenEdgePan)
            ? r_msg2_main(UIScreenEdgePan, "alloc", 0, 0, 0, 0) : 0;
        uint64_t gr = (r_is_objc_ptr(alloc) && r_is_objc_ptr(showInv) && invokeSel)
            ? r_msg2_main(alloc, "initWithTarget:action:", showInv, invokeSel, 0, 0) : 0;
        if (r_is_objc_ptr(gr)) {
            r_msg2_main(gr, "setEdges:", panelOnRight ? 8 /* right */ : 2 /* left */, 0, 0, 0);
            r_msg2_main(edgeView, "addGestureRecognizer:", gr, 0, 0, 0);
            ch_pl_retain_action(edgeView, showInv);
        } else {
            ch_logf("[PULLOVER] edge gesture recognizer unavailable\n");
        }
        r_msg2_main(edgeWin, "addSubview:", edgeView, 0, 0, 0);
    }

    r_msg2_main(edgeWin, "setHidden:", 0, 0, 0, 0);
    ch_pl_set_associated(app, "chPulloverEdgeWindow", edgeWin);
    ch_pl_set_associated(app, "chPulloverPanelWindow", panelWin);
    ch_pl_set_associated(app, "chPulloverFloatWindow", floatWin);
    ch_pl_set_associated(app, "chPulloverFloatContent", content);
    ch_logf("[PULLOVER] applied apps=%d side=%s edgeWin=0x%llx panelWin=0x%llx floatWin=0x%llx\n",
            count, panelOnRight ? "right" : "left", edgeWin, panelWin, floatWin);
    return true;
}

void ch_pullover_forget(void)
{
    __atomic_store_n(&g_ch_pl_loop_run, 0, __ATOMIC_SEQ_CST);
    __atomic_store_n(&g_ch_pl_loop_started, 0, __ATOMIC_SEQ_CST);
}
