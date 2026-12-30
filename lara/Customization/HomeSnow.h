// Home Screen-only Core Animation decoration. Uses the existing cosmetic bridge.
// No window overlay, gesture interception, injected library or polling timer.
#import "SnowAppearance.h"
#import <QuartzCore/QuartzCore.h>

static uint64_t snow_key(RemoteCall *p) { return remote_sel(p, "com.lumid.larp.homeSnow.session"); }

static BOOL snow_remove(IGDiagnosticBridge *b, uint64_t app) {
    uint64_t state = RemoteArbCall(b.proc, objc_getAssociatedObject, app, snow_key(b.proc));
    if (!state) return YES;
    uint64_t layers = ig_diag_value(b, state, "layers");
    uint64_t count = [b send:layers selector:"count" a:0 b:0 c:0];
    if (count > 8) return NO;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t layer = [b send:layers selector:"objectAtIndex:" a:i b:0 c:0];
        [b readOnMain:layer selector:"removeFromSuperlayer" argument:0];
    }
    if (b.failed) return NO;
    RemoteArbCall(b.proc, objc_setAssociatedObject, app, snow_key(b.proc), 0, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}

NSString *lara_home_snow(RemoteCall *proc, bool enabled, double density, double size, double speed, bool fillScreen) {
    if (!proc) return @"Snow failed: RemoteCall is not ready.";
    if (enabled && !LarpSnowCellSettings(800, density, size, speed)) return @"Snow failed: invalid settings.";
    IGDiagnosticBridge *b = [IGDiagnosticBridge new];
    b.proc = proc; b.selectors = [NSMutableDictionary dictionary];
    uint64_t pool = ig_msg(proc, ig_msg(proc, remote_getClass(proc, "NSAutoreleasePool"), "alloc", 0, 0), "init", 0, 0);
    b.operations = ig_msg(proc, ig_msg(proc, remote_getClass(proc, "NSMutableArray"), "alloc", 0, 0), "init", 0, 0);
    uint64_t app = 0;
    BOOL installing = NO;
    @try {
        app = [b readOnMain:remote_getClass(proc, "UIApplication") selector:"sharedApplication" argument:0];
        if (!app || !snow_remove(b, app)) return @"Snow failed: could not remove the previous effect.";
        if (!enabled) return @"Snow removed.";
        if (!remote_getClass(proc, "CAEmitterLayer") || !remote_getClass(proc, "CAEmitterCell"))
            return @"Snow failed: particle layers unavailable.";
        uint64_t roots = remote_getClass(proc, "SBRootFolderView"), fallback = remote_getClass(proc, "SBIconContentView");
        if (!roots && !fallback) return @"Snow failed: Home Screen classes unavailable.";
        uint64_t windows = [b readOnMain:app selector:"windows" argument:0];
        uint64_t count = [b send:windows selector:"count" a:0 b:0 c:0], queue[2048];
        unsigned head = 0, tail = 0;
        if (count > 64) return @"Snow failed: unexpected window count.";
        for (uint64_t i = 0; i < count; i++) queue[tail++] = [b send:windows selector:"objectAtIndex:" a:i b:0 c:0];
        NSMutableArray<NSNumber *> *preferred = [NSMutableArray array], *alternates = [NSMutableArray array];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:20];
        while (head < tail && !b.failed && deadline.timeIntervalSinceNow > 0) {
            uint64_t view = queue[head++];
            BOOL isRoot = roots && [b send:view selector:"isKindOfClass:" a:roots b:0 c:0];
            BOOL isFallback = fallback && [b send:view selector:"isKindOfClass:" a:fallback b:0 c:0];
            if (isRoot || isFallback) {
                NSMutableArray *list = isRoot ? preferred : alternates;
                if (![list containsObject:@(view)]) [list addObject:@(view)];
                if (preferred.count > 8 || alternates.count > 8) return @"Snow failed: unexpected Home Screen hierarchy.";
                if (isRoot) continue;
            }
            uint64_t children = [b readOnMain:view selector:"subviews" argument:0];
            count = [b send:children selector:"count" a:0 b:0 c:0];
            if (count > 256 || tail + count > 2048) return @"Snow failed: Home Screen hierarchy limit reached.";
            for (uint64_t i = 0; i < count; i++) queue[tail++] = [b send:children selector:"objectAtIndex:" a:i b:0 c:0];
        }
        if (b.failed || head < tail) return @"Snow failed: could not inspect the Home Screen.";
        NSArray<NSNumber *> *hosts = preferred.count ? preferred : alternates;
        if (!hosts.count) return @"Snow failed: Home Screen view unavailable. Visit Home, reopen Better lara-f2 and apply again.";
        CGImageRef texture = LarpCreateSnowflakeImage();
        if (!texture) return @"Snow failed: could not draw the snowflake.";
        uint64_t image = fc_png_image(b, texture, nil), contents = 0;
        CGImageRelease(texture);
        if (!image || !gr_call(b, image, "CGImage", @[], &contents, sizeof(contents)) || !contents)
            return @"Snow failed: could not load the snowflake texture.";
        uint64_t state = ig_msg(proc, remote_getClass(proc, "NSMutableDictionary"), "dictionary", 0, 0), layers = gt_array(b);
        ig_put(proc, state, "layers", layers); ig_put(proc, state, "image", image);
        RemoteArbCall(proc, objc_setAssociatedObject, app, snow_key(proc), state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        installing = YES;
        unsigned attached = 0;
        for (NSNumber *host in hosts) {
            uint64_t view = host.unsignedLongLongValue;
            CGRect bounds = CGRectZero;
            if (!view || !gr_call(b, view, "bounds", @[], &bounds, sizeof(bounds)))
                return @"Snow failed: could not read Home Screen geometry.";
            if (bounds.size.width < 100 || bounds.size.height < 100) continue;
            NSArray *settings = LarpSnowCellSettings(bounds.size.height, density, size, speed);
            if (!settings) return @"Snow failed: unsupported Home Screen dimensions.";
            uint64_t parent = [b readOnMain:view selector:"layer" argument:0];
            uint64_t emitter = gr_new(b, "CAEmitterLayer", "init", @[]), cells = gt_array(b);
            if (!parent || !emitter) return @"Snow failed: could not create the particle layer.";
            [b send:layers selector:"addObject:" a:emitter b:0 c:0];
            CGPoint position = CGPointZero;
            CGSize line = CGSizeZero;
            if (!LarpSnowEmitterGeometry(bounds.size.width, bounds.size.height, fillScreen, &position, &line))
                return @"Snow failed: invalid emitter area.";

            if (!gr_call(b, emitter, "setFrame:", @[GR_ARG(bounds)], NULL, 0) ||
                !gr_call(b, emitter, "setEmitterPosition:", @[GR_ARG(position)], NULL, 0) ||
                !gr_call(b, emitter, "setEmitterSize:", @[GR_ARG(line)], NULL, 0) ||
                !gr_values(b, emitter, @{@"masksToBounds": @YES, @"birthRate": @1, @"zPosition": @1000}))
                return @"Snow failed: could not configure the particle layer.";
            uint64_t shape = ig_string(proc, fillScreen ? "rectangle" : "line"), name = ig_string(proc, "com.lumid.larp.snow");
            [b readOnMain:emitter selector:"setEmitterShape:" argument:shape];
            [b readOnMain:emitter selector:"setName:" argument:name];
            ig_release(proc, shape); ig_release(proc, name);
            uint64_t mode = ig_string(proc, "volume");
            [b readOnMain:emitter selector:"setEmitterMode:" argument:mode];
            ig_release(proc, mode);
            for (NSDictionary *values in settings) {
                uint64_t cell = gr_new(b, "CAEmitterCell", "init", @[]);
                if (!cell || !gr_values(b, cell, values)) return @"Snow failed: could not configure a snowflake.";
                [b readOnMain:cell selector:"setContents:" argument:contents];
                [b send:cells selector:"addObject:" a:cell b:0 c:0];
            }
            [b readOnMain:emitter selector:"setEmitterCells:" argument:cells];
            // Align the emitter clock with its actual parent rather than uptime zero.
            double now = CACurrentMediaTime(), localTime = 0;
            uint64_t noLayer = 0;
            if (!gr_call(b, parent, "convertTime:fromLayer:", @[GR_ARG(now), GR_ARG(noLayer)], &localTime, sizeof(localTime)) ||
                !isfinite(localTime) || !gr_values(b, emitter, @{@"beginTime": @(localTime - 2)}))
                return @"Snow failed: could not start the particle clock.";
            [b readOnMain:parent selector:"addSublayer:" argument:emitter];
            uint64_t actualParent = [b readOnMain:emitter selector:"superlayer" argument:0];
            uint64_t actualCells = [b readOnMain:emitter selector:"emitterCells" argument:0];
            if (b.failed || actualParent != parent || [b send:actualCells selector:"count" a:0 b:0 c:0] != 2)
                return @"Snow failed: particle attachment verification failed.";
            attached++;
        }
        if (!attached) return @"Snow failed: Home Screen layout is not ready.";
        installing = NO;
        return @"Snow applied. Return to the Home Screen.";
    } @finally {
        if (installing && app) { b.failed = NO; snow_remove(b, app); }
        ig_msg(proc, pool, "drain", 0, 0);
        if (b.operations) [b send:b.operations selector:"performSelectorOnMainThread:withObject:waitUntilDone:"
            a:remote_sel(proc, "release") b:0 c:1];
    }
}
