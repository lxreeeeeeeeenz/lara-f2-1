// Native status clock formatting with a session-owned, one-second refresh.
// Uses the existing cosmetic bridge; no app-side background polling.
#include "StatusClockFormat.h"

static uint64_t sc_ivar(RemoteCall *proc, uint64_t object, const char *name) {
    uint64_t cls = RemoteArbCall(proc, object_getClass, object);
    uint64_t text = ig_string(proc, name);
    uint64_t pointer = ig_msg(proc, text, "UTF8String", 0, 0);
    uint64_t ivar = pointer ? RemoteArbCall(proc, class_getInstanceVariable, cls, pointer) : 0;
    ig_release(proc, text);
    return ivar ? RemoteArbCall(proc, object_getIvar, object, ivar) : 0;
}

static void sc_invalidate(IGDiagnosticBridge *bridge, uint64_t state) {
    uint64_t timer = ig_diag_value(bridge, state, "timer");
    if (timer) [bridge readOnMain:timer selector:"invalidate" argument:0];
    uint64_t key = ig_string(bridge.proc, "timer");
    [bridge send:state selector:"removeObjectForKey:" a:key b:0 c:0];
    ig_release(bridge.proc, key);
}

static BOOL sc_restore(IGDiagnosticBridge *bridge, uint64_t state, uint64_t aggregator) {
    if (!state) return YES;
    sc_invalidate(bridge, state);
    const char *names[] = {"normal", "short"};
    const char *originals[] = {"normalFormat", "shortFormat"};
    for (unsigned index = 0; index < 2; index++) {
        uint64_t formatter = ig_diag_value(bridge, state, names[index]);
        uint64_t format = ig_diag_value(bridge, state, originals[index]);
        if (formatter && format) [bridge readOnMain:formatter selector:"setDateFormat:" argument:format];
    }
    [bridge readOnMain:aggregator selector:"_updateTimeItems" argument:0];
    return !bridge.failed;
}

NSString *lara_status_clock(RemoteCall *proc, bool enabled, NSString *format) {
    if (!proc) return @"Status clock: RemoteCall is not ready.";
    if (enabled && (!format.length || format.length > 128)) return @"Status clock: enter a format up to 128 characters.";
    IGDiagnosticBridge *bridge = [IGDiagnosticBridge new];
    bridge.proc = proc;
    bridge.selectors = [NSMutableDictionary dictionary];
    uint64_t pool = ig_msg(proc, ig_msg(proc, remote_getClass(proc, "NSAutoreleasePool"), "alloc", 0, 0), "init", 0, 0);
    bridge.operations = ig_msg(proc, ig_msg(proc, remote_getClass(proc, "NSMutableArray"), "alloc", 0, 0), "init", 0, 0);
    uint64_t app = 0, state = 0, aggregator = 0;
    uint64_t sessionKey = remote_sel(proc, "com.lumid.larp.statusClock.v1");
    BOOL installing = NO;
    @try {
        app = [bridge readOnMain:remote_getClass(proc, "UIApplication") selector:"sharedApplication" argument:0];
        aggregator = [bridge readOnMain:app selector:"statusBarStateAggregator" argument:0];
        if (!aggregator || ![bridge send:aggregator selector:"respondsToSelector:" a:remote_sel(proc, "_updateTimeItems") b:0 c:0]) return @"Status clock: native time updater is unavailable.";
        state = RemoteArbCall(proc, objc_getAssociatedObject, app, sessionKey);
        if (!enabled) {
            if (!sc_restore(bridge, state, aggregator)) return @"Status clock: restoration failed; retry Restore.";
            RemoteArbCall(proc, objc_setAssociatedObject, app, sessionKey, 0, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return @"Original status clock restored.";
        }
        if (!state) {
            state = ig_msg(proc, remote_getClass(proc, "NSMutableDictionary"), "dictionary", 0, 0);
            const char *ivars[] = {"_timeItemDateFormatter", "_shortTimeItemDateFormatter"};
            const char *names[] = {"normal", "short"};
            const char *originals[] = {"normalFormat", "shortFormat"};
            unsigned found = 0;
            for (unsigned index = 0; index < 2; index++) {
                uint64_t formatter = sc_ivar(proc, aggregator, ivars[index]);
                if (!formatter || ![bridge send:formatter selector:"respondsToSelector:" a:remote_sel(proc, "setDateFormat:") b:0 c:0]) continue;
                uint64_t original = [bridge readOnMain:formatter selector:"dateFormat" argument:0];
                if (!original || !ig_put(proc, state, names[index], formatter) || !ig_put(proc, state, originals[index], original)) return @"Status clock: could not save the original format.";
                found++;
            }
            if (!found || bridge.failed) return @"Status clock: native time formatters are unavailable.";
            RemoteArbCall(proc, objc_setAssociatedObject, app, sessionKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        installing = YES;
        sc_invalidate(bridge, state);
        uint64_t newFormat = ig_string(proc, format.UTF8String);
        const char *names[] = {"normal", "short"};
        for (unsigned index = 0; index < 2; index++) {
            uint64_t formatter = ig_diag_value(bridge, state, names[index]);
            if (formatter) [bridge readOnMain:formatter selector:"setDateFormat:" argument:newFormat];
        }
        ig_release(proc, newFormat);
        [bridge readOnMain:aggregator selector:"_updateTimeItems" argument:0];
        if (bridge.failed) return @"Status clock: applying the format failed.";
        if (sc_uses_seconds(format)) {
            uint64_t driver = gm_inv(bridge, aggregator, NULL, "_updateTimeItems", @[]);
            uint64_t invoke = remote_sel(proc, "invoke"), nilObject = 0, timer = 0;
            double interval = 1.0;
            BOOL repeats = YES;
            if (!driver || !gr_call(bridge, remote_getClass(proc, "NSTimer"), "scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:", @[GR_ARG(interval), GR_ARG(driver), GR_ARG(invoke), GR_ARG(nilObject), GR_ARG(repeats)], &timer, sizeof(timer)) || !timer) return @"Status clock: second timer setup failed.";
            ig_put(proc, state, "timer", timer);
            uint64_t loop = [bridge readOnMain:remote_getClass(proc, "NSRunLoop") selector:"mainRunLoop" argument:0];
            uint64_t mode = ig_string(proc, NSRunLoopCommonModes.UTF8String);
            BOOL common = ig_main_two_objects(bridge, loop, "addTimer:forMode:", timer, mode);
            ig_release(proc, mode);
            if (!common || bridge.failed) return @"Status clock: timer run-loop setup failed.";
        }
        installing = NO;
        return sc_uses_seconds(format) ? @"Status clock applied; refreshes every second in SpringBoard." : @"Status clock applied; using the system minute refresh.";
    } @finally {
        if (installing) {
            bridge.failed = NO;
            if (sc_restore(bridge, state, aggregator)) RemoteArbCall(proc, objc_setAssociatedObject, app, sessionKey, 0, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        ig_msg(proc, pool, "drain", 0, 0);
        if (bridge.operations) [bridge send:bridge.operations selector:"performSelectorOnMainThread:withObject:waitUntilDone:" a:remote_sel(proc, "release") b:0 c:1];
    }
}
