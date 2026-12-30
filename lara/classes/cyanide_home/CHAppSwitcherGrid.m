//
//  appswitchergrid.m
//  Cyanide
//

#import "CHome.h"
#import "CHInternal.h"
#import <stdio.h>

// Manually flip to true when collecting detailed App Switcher Grid logs.
static const bool kAppSwitcherGridDebugLogging = true;

#define ASG_DEBUG_LOG(fmt, ...) do { \
    if (kAppSwitcherGridDebugLogging) ch_logf(fmt, ##__VA_ARGS__); \
} while (0)

static uint64_t gASGSwitcherStyleMethod = 0;
static uint64_t gASGOriginalSwitcherStyleImp = 0;
static bool gASGApplied = false;

static uint64_t asg_instance_method(uint64_t cls, uint64_t sel)
{
    if (!r_is_objc_ptr(cls) || sel == 0) return 0;
    return r_dlsym_call(R_TIMEOUT, "class_getInstanceMethod",
                        cls, sel, 0, 0, 0, 0, 0, 0);
}

// Keep the stock switcherStyle IMP in SpringBoard, not only in lara's
// process. After lara restarts, Restore Stock still works without a respring.
static uint64_t asg_stored_original(uint64_t cls)
{
    uint64_t key = r_sel("chASGOriginalSwitcherStyleImp");
    if (!r_is_objc_ptr(cls) || !key) return 0;
    uint64_t num = r_dlsym_call(R_TIMEOUT, "objc_getAssociatedObject",
                                cls, key, 0, 0, 0, 0, 0, 0);
    if (!r_is_objc_ptr(num)) return 0;
    return r_msg2_main(num, "unsignedLongLongValue", 0, 0, 0, 0);
}

static void asg_store_original(uint64_t cls, uint64_t imp)
{
    uint64_t key = r_sel("chASGOriginalSwitcherStyleImp");
    if (!r_is_objc_ptr(cls) || !key) return;
    if (!imp) {
        r_dlsym_call(R_TIMEOUT, "objc_setAssociatedObject",
                     cls, key, 0, 1, 0, 0, 0, 0);
        return;
    }
    uint64_t numbers = r_class("NSNumber");
    uint64_t num = r_is_objc_ptr(numbers) ? r_msg2_main(numbers, "alloc", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(num)) return;
    num = r_msg2_main_raw(num, "initWithUnsignedLongLong:",
                          &imp, sizeof(imp), NULL, 0, NULL, 0, NULL, 0);
    if (!r_is_objc_ptr(num)) return;
    r_dlsym_call(R_TIMEOUT, "objc_setAssociatedObject",
                 cls, key, num, 1, 0, 0, 0, 0);
    r_msg2_main(num, "release", 0, 0, 0, 0);
}

// Patching switcherStyle changes the multitasking modifier at once, but the
// switcher's content view controller is only rebuilt when it is asked to.
// Without this, grid modifier runs with the old deck controller and no app
// cards are shown.
static bool asg_refresh_switcher(void)
{
    uint64_t appCls = r_class("UIApplication");
    uint64_t app = r_is_objc_ptr(appCls)
        ? r_msg2_main(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
    uint64_t ctrl = (r_is_objc_ptr(app) && r_responds(app, "_switcherController"))
        ? r_msg2_main(app, "_switcherController", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(ctrl)) {
        uint64_t coordCls = r_class("SBMainSwitcherControllerCoordinator");
        uint64_t coord = r_is_objc_ptr(coordCls)
            ? r_msg2_main(coordCls, "sharedInstance", 0, 0, 0, 0) : 0;
        for (int i = 0; i < 2 && !r_is_objc_ptr(ctrl); i++) {
            const char *sel = i == 0 ? "_defaultSwitcherController" : "_activeDisplaySwitcherController";
            if (r_is_objc_ptr(coord) && r_responds(coord, sel))
                ctrl = r_msg2_main(coord, sel, 0, 0, 0, 0);
        }
    }
    if (!r_is_objc_ptr(ctrl) || !r_responds(ctrl, "_updateContentViewControllerIfNeeded")) {
        ch_logf("[ASG] switcher controller unavailable; style applies on next respring\n");
        return false;
    }
    r_msg2_main(ctrl, "_updateContentViewControllerIfNeeded", 0, 0, 0, 0);
    bool ok = r_last_main_ok();
    ch_logf("[ASG] content view controller refresh ctrl=0x%llx ok=%d\n", ctrl, ok ? 1 : 0);
    return ok;
}

bool ch_appswitchergrid_apply(void)
{
    uint64_t settingsCls = r_class("SBAppSwitcherSettings");
    uint64_t deckModifierCls = r_class("SBDeckSwitcherModifier");
    uint64_t switcherStyleSel = r_sel("switcherStyle");
    uint64_t dockUpdateModeSel = r_sel("dockUpdateMode");

    if (!r_is_objc_ptr(settingsCls) ||
        !r_is_objc_ptr(deckModifierCls) ||
        switcherStyleSel == 0 ||
        dockUpdateModeSel == 0) {
        ch_logf("[ASG] missing classes/selectors settings=0x%llx deck=0x%llx switcherStyle=0x%llx dockUpdateMode=0x%llx\n",
               settingsCls, deckModifierCls, switcherStyleSel, dockUpdateModeSel);
        ch_logf("[ASG] Grid App Switcher is not available on this SpringBoard build.\n");
        return false;
    }

    uint64_t switcherStyleMethod = asg_instance_method(settingsCls, switcherStyleSel);
    uint64_t dockUpdateModeMethod = asg_instance_method(deckModifierCls, dockUpdateModeSel);
    if (!switcherStyleMethod || !dockUpdateModeMethod) {
        ch_logf("[ASG] missing methods switcherStyle=0x%llx dockUpdateMode=0x%llx\n",
               switcherStyleMethod, dockUpdateModeMethod);
        ch_logf("[ASG] Grid App Switcher methods were not found.\n");
        return false;
    }

    uint64_t return2Imp = r_dlsym_call(R_TIMEOUT, "method_getImplementation",
                                       dockUpdateModeMethod, 0, 0, 0, 0, 0, 0, 0);
    if (!return2Imp) {
        ch_logf("[ASG] dockUpdateMode IMP unavailable\n");
        ch_logf("[ASG] Could not resolve the grid switcher implementation.\n");
        return false;
    }

    if (!gASGOriginalSwitcherStyleImp || gASGSwitcherStyleMethod != switcherStyleMethod) {
        uint64_t currentImp = r_dlsym_call(R_TIMEOUT, "method_getImplementation",
                                           switcherStyleMethod, 0, 0, 0, 0, 0, 0, 0);
        uint64_t saved = asg_stored_original(settingsCls);
        if (currentImp == return2Imp) {
            // Still on from before lara was closed. Use the saved stock IMP
            // when we have it, so Restore works later.
            if (saved && saved != return2Imp) gASGOriginalSwitcherStyleImp = saved;
            ch_logf("[ASG] Grid App Switcher is already on. savedOriginal=0x%llx\n",
                   gASGOriginalSwitcherStyleImp);
            asg_refresh_switcher();
            return true;
        }
        gASGOriginalSwitcherStyleImp = saved ? saved : currentImp;
        gASGSwitcherStyleMethod = switcherStyleMethod;
        if (currentImp != return2Imp) asg_store_original(settingsCls, currentImp);
    }
    if (!gASGOriginalSwitcherStyleImp) {
        ch_logf("[ASG] original switcherStyle IMP unavailable\n");
        ch_logf("[ASG] Could not save the original App Switcher style.\n");
        return false;
    }

    uint64_t oldImp = r_dlsym_call(R_TIMEOUT, "method_setImplementation",
                                   switcherStyleMethod, return2Imp, 0, 0, 0, 0, 0, 0);
    if (!oldImp) {
        ch_logf("[ASG] method_setImplementation failed\n");
        ch_logf("[ASG] Failed to enable Grid App Switcher.\n");
        return false;
    }

    gASGApplied = true;
    ch_logf("[ASG] switcherStyle method=0x%llx original=0x%llx grid=0x%llx old=0x%llx\n",
           switcherStyleMethod, gASGOriginalSwitcherStyleImp, return2Imp, oldImp);
    ASG_DEBUG_LOG("[ASG][DEBUG] switcherStyle method=0x%llx original=0x%llx grid=0x%llx old=0x%llx\n",
                  switcherStyleMethod, gASGOriginalSwitcherStyleImp, return2Imp, oldImp);
    asg_refresh_switcher();
    ch_logf("[ASG] Grid App Switcher enabled. Respring restores stock.\n");
    return true;
}

bool ch_appswitchergrid_stop(void)
{
    uint64_t settingsCls = r_class("SBAppSwitcherSettings");
    if (!gASGSwitcherStyleMethod) {
        uint64_t switcherStyleSel = r_sel("switcherStyle");
        if (r_is_objc_ptr(settingsCls) && switcherStyleSel) {
            gASGSwitcherStyleMethod = asg_instance_method(settingsCls, switcherStyleSel);
        }
    }
    if (!gASGOriginalSwitcherStyleImp && r_is_objc_ptr(settingsCls)) {
        gASGOriginalSwitcherStyleImp = asg_stored_original(settingsCls);
    }
    if (!gASGSwitcherStyleMethod || !gASGOriginalSwitcherStyleImp) {
        gASGApplied = false;
        return false;
    }

    uint64_t oldImp = r_dlsym_call(R_TIMEOUT, "method_setImplementation",
                                   gASGSwitcherStyleMethod,
                                   gASGOriginalSwitcherStyleImp,
                                   0, 0, 0, 0, 0, 0);
    bool ok = oldImp != 0;
    ch_logf("[ASG] restore switcherStyle method=0x%llx original=0x%llx old=0x%llx ok=%d\n",
           gASGSwitcherStyleMethod, gASGOriginalSwitcherStyleImp, oldImp, ok);
    gASGApplied = false;
    if (ok) {
        if (r_is_objc_ptr(settingsCls)) asg_store_original(settingsCls, 0);
        asg_refresh_switcher();
        ch_logf("[ASG] Stock App Switcher style restored for this SpringBoard session.\n");
    } else {
        ch_logf("[ASG] Restore did not complete; respring will restore stock App Switcher.\n");
    }
    return ok;
}

void ch_appswitchergrid_forget(void)
{
    gASGSwitcherStyleMethod = 0;
    gASGOriginalSwitcherStyleImp = 0;
    gASGApplied = false;
}
