//
//  CLLiveBake.m
//  lara-f2 — Cylinder port (MIT, ryannair05/Cylinder-Reborn)
//
//  See CLLiveBake.h. Pure Foundation/QuartzCore; no SpringBoard access.
//

#import "CLLiveBake.h"
#import <UIKit/UIKit.h>
#import <math.h>

NSString *const CLLiveAnimationKey = @"cylinderLive";
NSString *const CLLiveBindingKeyName = @"cylinderLiveKey";
NSString *const CLLiveTableKeyName = @"cylinderLiveTable";

const double CLLiveTimeBase = 4.0;
const double CLLivePageCellKey = 16777215.0;      // 2^24 - 1
const double CLLivePageKeyStride = 16777216.0;    // 2^24
const double CLLiveRowKeyStride = 4096.0;

@implementation CLLivePage
@end

@implementation CLLiveSnapshot
@end

@implementation CLLiveBakeResult
@end

double CLLiveIconKey(double x, double y, double pageCenterX, double pagePitch,
                     double bucket, double phaseX, double phaseY)
{
    return floor((x + phaseX) / bucket)
         + CLLiveRowKeyStride * floor((y + phaseY) / bucket)
         + CLLivePageKeyStride * floor(pageCenterX / pagePitch);
}

double CLLivePageKey(double pageCenterX, double pagePitch)
{
    return CLLivePageCellKey + CLLivePageKeyStride * floor(pageCenterX / pagePitch);
}

#pragma mark - Layout helpers

typedef struct {
    double cx, cy, w, h;
} CLLiveIconGeom;

/// Distance of `value / bucket` from the nearest bucket edge, in buckets (0…0.5).
static double CLLiveEdgeDistance(double value, double bucket)
{
    double q = value / bucket;
    double frac = q - floor(q);
    return frac < 0.5 ? frac : 1.0 - frac;
}

/// Picks the quantisation phase that keeps every icon centre furthest from a
/// bucket edge, so a centre read back as text never lands in another bucket.
static double CLLiveBestPhase(NSArray<NSNumber *> *values, double bucket)
{
    double best = 0, bestScore = -1;
    for (int step = 0; step < 32; step++) {
        double phase = bucket * step / 32.0;
        double score = 0.5;
        for (NSNumber *v in values) {
            double d = CLLiveEdgeDistance(v.doubleValue + phase, bucket);
            if (d < score) score = d;
        }
        if (score > bestScore) {
            bestScore = score;
            best = phase;
        }
    }
    return best;
}

/// Smallest gap between two distinct sorted values that is larger than `minimum`.
static double CLLivePitch(NSArray<NSNumber *> *sorted, double minimum)
{
    double pitch = 0;
    for (NSUInteger i = 1; i < sorted.count; i++) {
        double gap = sorted[i].doubleValue - sorted[i - 1].doubleValue;
        if (gap > minimum && (pitch == 0 || gap < pitch)) pitch = gap;
    }
    return pitch;
}

#pragma mark - Keyframe building

static BOOL CLLiveTransformIsIdentity(const double *m)
{
    static const double identity[16] = {1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1};
    for (int i = 0; i < 16; i++) {
        if (fabs(m[i] - identity[i]) > 1e-9) return NO;
    }
    return YES;
}

/// One entry's samples: `count` rows of transform[16], posX, posY, alpha.
static const int kCLLiveRow = 19;

/// What every animation of one bake shares: its length, how the samples map
/// onto it, and the keyframe animations already built.
@interface CLLiveKeyframeCache : NSObject
@property (nonatomic, strong) NSMutableDictionary<NSData *, CAKeyframeAnimation *> *animations;
/// Length of every animation in layer time (visible slots + 1).
@property (nonatomic) double duration;
/// Sample index for each keyframe, in order.
@property (nonatomic, copy) NSArray<NSNumber *> *order;
/// Key time for each keyframe, or nil when they are evenly spaced.
@property (nonatomic, copy, nullable) NSArray<NSNumber *> *keyTimes;
@end

@implementation CLLiveKeyframeCache
- (instancetype)initWithSamplesPerSide:(int)samplesPerSide visibleSlots:(int)slots
{
    if ((self = [super init])) {
        _animations = [NSMutableDictionary dictionary];
        _duration = slots + 1.0;
        NSMutableArray<NSNumber *> *order = [NSMutableArray array];
        if (slots <= 1) {
            for (int s = 0; s <= 2 * samplesPerSide; s++) [order addObject:@(s)];
        } else {
            // The page is at rest between its entering and leaving halves, so
            // the resting sample is held from the end of one to the start of
            // the other.
            NSMutableArray<NSNumber *> *times = [NSMutableArray array];
            for (int s = 0; s <= samplesPerSide; s++) {
                [order addObject:@(s)];
                [times addObject:@(((double)s / samplesPerSide) / _duration)];
            }
            for (int s = samplesPerSide; s <= 2 * samplesPerSide; s++) {
                [order addObject:@(s)];
                [times addObject:@((slots + (double)(s - samplesPerSide) / samplesPerSide) / _duration)];
            }
            _keyTimes = times;
        }
        _order = order;
    }
    return self;
}
@end

static CAKeyframeAnimation *CLLiveKeyframes(NSString *keyPath, NSArray *values, CLLiveKeyframeCache *cache)
{
    CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath:keyPath];
    animation.values = values;
    animation.keyTimes = cache.keyTimes;
    animation.calculationMode = kCAAnimationLinear;
    animation.duration = cache.duration;
    animation.removedOnCompletion = NO;
    return animation;
}

/// Returns the keyframe animations an entry needs, sharing identical ones
/// (every icon doing the same spin uses a single CAKeyframeAnimation).
static NSArray<CAAnimation *> *CLLiveEntryAnimations(const double *samples, int count,
                                                     double baseX, double baseY,
                                                     CLLiveKeyframeCache *cache)
{
    BOOL anyTransform = NO, anyAlpha = NO, anyPosition = NO;
    for (int s = 0; s < count; s++) {
        const double *row = samples + s * kCLLiveRow;
        if (!CLLiveTransformIsIdentity(row)) anyTransform = YES;
        if (fabs(row[16] - baseX) > 1e-6 || fabs(row[17] - baseY) > 1e-6) anyPosition = YES;
        if (fabs(row[18] - 1.0) > 1e-9) anyAlpha = YES;
    }

    NSMutableArray<CAAnimation *> *result = [NSMutableArray array];
    if (anyTransform) {
        NSMutableData *signature = [NSMutableData dataWithBytes:"T" length:1];
        NSMutableArray *values = [NSMutableArray arrayWithCapacity:cache.order.count];
        for (NSNumber *index in cache.order) {
            const double *m = samples + index.intValue * kCLLiveRow;
            CATransform3D t = {
                m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7],
                m[8], m[9], m[10], m[11], m[12], m[13], m[14], m[15]
            };
            [values addObject:[NSValue valueWithCATransform3D:t]];
            [signature appendBytes:m length:16 * sizeof(double)];
        }
        CAKeyframeAnimation *shared = cache.animations[signature];
        if (!shared) {
            shared = CLLiveKeyframes(@"transform", values, cache);
            cache.animations[signature] = shared;
        }
        [result addObject:shared];
    }
    if (anyAlpha) {
        NSMutableData *signature = [NSMutableData dataWithBytes:"A" length:1];
        NSMutableArray *values = [NSMutableArray arrayWithCapacity:cache.order.count];
        for (NSNumber *index in cache.order) {
            double a = samples[index.intValue * kCLLiveRow + 18];
            if (a < 0) a = 0;
            if (a > 1) a = 1;
            [values addObject:@(a)];
            [signature appendBytes:&a length:sizeof(a)];
        }
        CAKeyframeAnimation *shared = cache.animations[signature];
        if (!shared) {
            shared = CLLiveKeyframes(@"opacity", values, cache);
            cache.animations[signature] = shared;
        }
        [result addObject:shared];
    }
    if (anyPosition) {
        // Moves are added to wherever SpringBoard has the layer, which on a
        // two-page screen shifts as the page crosses it.
        NSMutableData *signature = [NSMutableData dataWithBytes:"P" length:1];
        NSMutableArray *values = [NSMutableArray arrayWithCapacity:cache.order.count];
        for (NSNumber *index in cache.order) {
            const double *row = samples + index.intValue * kCLLiveRow;
            double delta[2] = { row[16] - baseX, row[17] - baseY };
            [values addObject:[NSValue valueWithCGPoint:CGPointMake(delta[0], delta[1])]];
            [signature appendBytes:delta length:sizeof(delta)];
        }
        CAKeyframeAnimation *shared = cache.animations[signature];
        if (!shared) {
            shared = CLLiveKeyframes(@"position", values, cache);
            shared.additive = YES;
            cache.animations[signature] = shared;
        }
        [result addObject:shared];
    }
    return result;
}

static CAAnimationGroup *CLLiveGroup(NSArray<CAAnimation *> *animations, double beginTime,
                                     double duration, double key)
{
    // The first child only carries the binding key. Extra keys set on an
    // animation are not archived, while fromValue is, and the key path names
    // no layer property, so it animates nothing.
    CABasicAnimation *tag = [CABasicAnimation animationWithKeyPath:CLLiveBindingKeyName];
    tag.fromValue = @(key);
    tag.toValue = @(key);
    tag.duration = duration;

    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.animations = [@[tag] arrayByAddingObjectsFromArray:animations];
    group.beginTime = beginTime;
    group.duration = duration;
    group.removedOnCompletion = NO;
    return group;
}

#pragma mark - Bake

CLLiveBakeResult *CLLiveBake(CLLiveSnapshot *snapshot, CLCylinderEngine *engine,
                             int scriptIndex, int samplesPerSide)
{
    CLLiveBakeResult *result = [[CLLiveBakeResult alloc] init];
    result.message = @"";
    if (!snapshot || !engine || snapshot.pages.count == 0 || snapshot.scrollWidth <= 1) {
        result.message = @"No home screen pages to bake.";
        return result;
    }
    if (cl_engine_loaded_count(engine) <= 0) {
        result.message = @"No Cylinder effect loaded.";
        return result;
    }
    if (samplesPerSide < 4) samplesPerSide = 4;
    if (samplesPerSide > 120) samplesPerSide = 120;
    const int sampleCount = samplesPerSide * 2 + 1;
    const double pitch = snapshot.pagePitch > 1 ? snapshot.pagePitch : snapshot.scrollWidth;
    const int slots = snapshot.visibleSlots > 1 ? snapshot.visibleSlots : 1;

    // Binding-key quantisation, chosen from every icon centre on every page.
    NSMutableArray<NSNumber *> *allX = [NSMutableArray array];
    NSMutableArray<NSNumber *> *allY = [NSMutableArray array];
    NSMutableArray<NSNumber *> *originX = [NSMutableArray array];
    NSMutableArray<NSNumber *> *originY = [NSMutableArray array];
    double smallestW = 0, smallestH = 0;
    for (CLLivePage *page in snapshot.pages) {
        for (NSArray<NSNumber *> *icon in page.icons) {
            if (icon.count < 4) continue;
            [allX addObject:icon[0]];
            [allY addObject:icon[1]];
            double w = icon[2].doubleValue, h = icon[3].doubleValue;
            if (w > 1 && (smallestW == 0 || w < smallestW)) smallestW = w;
            if (h > 1 && (smallestH == 0 || h < smallestH)) smallestH = h;
        }
    }
    for (CLLivePage *page in snapshot.pages) {
        for (NSArray<NSNumber *> *icon in page.icons) {
            if (icon.count < 4) continue;
            // Grid pitch comes from ordinary (smallest) icons only; widgets span cells.
            if (icon[2].doubleValue > smallestW * 1.5 || icon[3].doubleValue > smallestH * 1.5) continue;
            [originX addObject:@(icon[0].doubleValue - icon[2].doubleValue / 2.0)];
            [originY addObject:@(icon[1].doubleValue - icon[3].doubleValue / 2.0)];
        }
    }
    const double bucket = 8.0;
    result.bucket = bucket;
    result.phaseX = CLLiveBestPhase(allX, bucket);
    result.phaseY = CLLiveBestPhase(allY, bucket);

    NSArray<NSNumber *> *sortedX = [originX sortedArrayUsingSelector:@selector(compare:)];
    NSArray<NSNumber *> *sortedY = [originY sortedArrayUsingSelector:@selector(compare:)];
    double pitchX = CLLivePitch(sortedX, 8.0);
    double pitchY = CLLivePitch(sortedY, 8.0);
    double firstX = sortedX.count ? sortedX.firstObject.doubleValue : 0;
    double firstY = sortedY.count ? sortedY.firstObject.doubleValue : 0;
    int columns = snapshot.columns > 0 ? snapshot.columns : 4;
    int rows = snapshot.rows > 0 ? snapshot.rows : 6;

    NSMutableDictionary<NSNumber *, CAAnimation *> *table = [NSMutableDictionary dictionary];
    CLLiveKeyframeCache *cache = [[CLLiveKeyframeCache alloc] initWithSamplesPerSide:samplesPerSide
                                                                        visibleSlots:slots];
    NSUInteger animatedPages = 0, animatedIcons = 0, iconTotal = 0;

    for (CLLivePage *page in snapshot.pages) {
        if (page.width <= 1 || page.height <= 1) continue;

        // Cylinder indexes icons in SpringBoard's icon order, which reads
        // left to right, top to bottom.
        NSArray<NSArray<NSNumber *> *> *ordered =
            [page.icons sortedArrayUsingComparator:^NSComparisonResult(NSArray<NSNumber *> *a, NSArray<NSNumber *> *b) {
                double ay = a[1].doubleValue - a[3].doubleValue / 2.0;
                double by = b[1].doubleValue - b[3].doubleValue / 2.0;
                if (fabs(ay - by) > 4.0) return ay < by ? NSOrderedAscending : NSOrderedDescending;
                double ax = a[0].doubleValue - a[2].doubleValue / 2.0;
                double bx = b[0].doubleValue - b[2].doubleValue / 2.0;
                if (ax == bx) return NSOrderedSame;
                return ax < bx ? NSOrderedAscending : NSOrderedDescending;
            }];
        int iconCount = (int)ordered.count;
        iconTotal += (NSUInteger)iconCount;

        CLLiveIconGeom *geometry = calloc((size_t)MAX(iconCount, 1), sizeof(CLLiveIconGeom));
        int *grid = calloc((size_t)MAX(iconCount, 1) * 2, sizeof(int));
        if (!geometry || !grid) {
            free(geometry);
            free(grid);
            continue;
        }
        // Where the icon list is narrower than a page turn (two pages side by
        // side), scripts see a page as wide as the turn with the icons
        // centred in it, so "one page width" is still one full swipe.
        const double scriptWidth = page.width < pitch - 1.0 ? pitch : page.width;
        const double inset = (scriptWidth - page.width) / 2.0;
        for (int i = 0; i < iconCount; i++) {
            NSArray<NSNumber *> *icon = ordered[(NSUInteger)i];
            geometry[i] = (CLLiveIconGeom){ icon[0].doubleValue + inset, icon[1].doubleValue,
                                            icon[2].doubleValue, icon[3].doubleValue };
            double ox = icon[0].doubleValue - geometry[i].w / 2.0;
            double oy = geometry[i].cy - geometry[i].h / 2.0;
            int row = pitchY > 0 ? (int)llround((oy - firstY) / pitchY) : i / columns;
            int col = pitchX > 0 ? (int)llround((ox - firstX) / pitchX) : i % columns;
            if (row < 0) row = 0;
            if (col < 0) col = 0;
            if (row >= rows) row = rows - 1;
            if (col >= columns) col = columns - 1;
            grid[i * 2] = row;
            grid[i * 2 + 1] = col;
        }

        if (!cl_engine_set_layout(engine, scriptWidth, page.height, columns, rows,
                                  iconCount, (const double *)geometry, grid)) {
            free(geometry);
            free(grid);
            continue;
        }

        // scriptIndex == -2 means live-random mode: pick one of the loaded
        // selected effects for each page, so swiping to another page shows a
        // different (randomly chosen) effect than its neighbours.
        int pageScript = scriptIndex;
        if (scriptIndex == -2) {
            int loaded = (int)cl_engine_loaded_count(engine);
            pageScript = loaded > 1 ? (int)arc4random_uniform((uint32_t)loaded) : 0;
        }

        const int entryCount = iconCount + 1;
        double *samples = calloc((size_t)entryCount * (size_t)sampleCount * kCLLiveRow, sizeof(double));
        if (!samples) {
            free(geometry);
            free(grid);
            continue;
        }
        for (int s = 0; s < sampleCount; s++) {
            double u = (double)(s - samplesPerSide) / (double)samplesPerSide;
            cl_engine_run_layout_frame(engine, u * scriptWidth,
                                       snapshot.screenWidth, snapshot.screenHeight, pageScript);
            int available = cl_engine_entry_count(engine);
            for (int e = 0; e < entryCount; e++) {
                double *row = samples + ((size_t)e * (size_t)sampleCount + (size_t)s) * kCLLiveRow;
                double snap[26];
                if (e < available && cl_engine_entry_snapshot(engine, e, snap)) {
                    memcpy(row, snap, 16 * sizeof(double));
                    row[16] = snap[16];
                    row[17] = snap[17];
                    row[18] = snap[22];
                } else {
                    static const double identity[16] = {1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1};
                    memcpy(row, identity, sizeof(identity));
                    row[16] = e == 0 ? scriptWidth / 2.0 : geometry[e - 1].cx;
                    row[17] = e == 0 ? page.height / 2.0 : geometry[e - 1].cy;
                    row[18] = 1.0;
                }
            }
        }

        // The page's own layer is positioned in the scroll view, not in page
        // coordinates, so a script that moves the page moves it relative to
        // where SpringBoard put it.
        //
        // The page rests in the leading slot when the scroll view is at
        // `slot * pitch`; it starts to enter `slots` steps before that.
        const double beginTime = CLLiveTimeBase + floor(page.centerX / pitch) - slots;
        {
            NSArray<CAAnimation *> *animations =
                CLLiveEntryAnimations(samples, sampleCount, scriptWidth / 2.0, page.height / 2.0, cache);
            if (animations.count) {
                double key = CLLivePageKey(page.centerX, pitch);
                table[@(key)] = CLLiveGroup(animations, beginTime, cache.duration, key);
                animatedPages++;
            }
        }
        for (int i = 0; i < iconCount; i++) {
            const double *rowsI = samples + (size_t)(i + 1) * (size_t)sampleCount * kCLLiveRow;
            NSArray<CAAnimation *> *animations =
                CLLiveEntryAnimations(rowsI, sampleCount, geometry[i].cx, geometry[i].cy, cache);
            if (!animations.count) continue;
            double key = CLLiveIconKey(geometry[i].cx - inset, geometry[i].cy, page.centerX, pitch,
                                       bucket, result.phaseX, result.phaseY);
            table[@(key)] = CLLiveGroup(animations, beginTime, cache.duration, key);
            animatedIcons++;
        }

        free(samples);
        free(geometry);
        free(grid);
    }

    const char *errors = cl_engine_error_log(engine);
    NSString *errorText = errors && errors[0] ? [NSString stringWithUTF8String:errors] : @"";
    if (cl_engine_loaded_count(engine) <= 0) {
        result.message = errorText.length ? errorText : @"Every selected effect failed to run.";
        return result;
    }

    result.pageCount = snapshot.pages.count;
    result.animatedPageCount = animatedPages;
    result.iconCount = iconTotal;
    result.animatedIconCount = animatedIcons;
    result.sampleCount = (NSUInteger)sampleCount;
    result.table = table;

    if (table.count == 0) {
        result.message = @"The selected effect does not move anything on these pages.";
        return result;
    }

    NSError *error = nil;
    NSData *raw = [NSKeyedArchiver archivedDataWithRootObject:@{ @"version": @1, @"table": table }
                                        requiringSecureCoding:NO
                                                        error:&error];
    if (!raw) {
        result.message = [NSString stringWithFormat:@"Could not archive animations: %@",
                          error.localizedDescription ?: @"unknown error"];
        return result;
    }
    NSData *packed = [raw compressedDataUsingAlgorithm:NSDataCompressionAlgorithmZlib error:&error];
    if (!packed) {
        result.message = [NSString stringWithFormat:@"Could not compress animations: %@",
                          error.localizedDescription ?: @"unknown error"];
        return result;
    }
    result.archive = packed;
    result.archivedLength = raw.length;
    result.message = errorText;
    return result;
}
