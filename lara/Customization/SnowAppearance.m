#import "SnowAppearance.h"
#import <math.h>

NSArray<NSDictionary<NSString *, NSNumber *> *> *LarpSnowCellSettings(
    double height, double density, double size, double speed) {
    if (!isfinite(height) || !isfinite(density) || !isfinite(size) || !isfinite(speed) ||
        height < 100 || height > 3000 || density < 8 || density > 40 ||
        size < 2 || size > 8 || speed < 25 || speed > 120) return nil;
    double velocities[] = {speed * .65, speed};
    double lives[2], maxLife = 0;
    for (unsigned i = 0; i < 2; i++) {
        lives[i] = fmin(90, (height + 64) / (velocities[i] * .85) + 2);
        maxLife = fmax(maxLife, lives[i] * 1.1);
    }
    // Keep at most 480 live particles even at slow speed / maximum density.
    double rate = fmin(density, 480 / maxLife);
    NSMutableArray *cells = [NSMutableArray array];
    for (unsigned i = 0; i < 2; i++) {
        double scale = size * (i ? 1 : .6) / 32;
        [cells addObject:@{
            @"birthRate": @(rate * (i ? .4 : .6)),
            @"lifetime": @(lives[i]), @"lifetimeRange": @(lives[i] * .1),
            @"velocity": @(velocities[i]), @"velocityRange": @(velocities[i] * .15),
            @"emissionLongitude": @(M_PI_2), @"emissionRange": @(M_PI / 12),
            @"scale": @(scale), @"scaleRange": @(scale * .15),
            @"spin": @0, @"spinRange": @.4,
            @"alphaSpeed": @(-.25 / lives[i])
        }];
    }
    return cells;
}

CGImageRef LarpCreateSnowflakeImage(void) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(NULL, 32, 32, 8, 128, space,
        ((CGBitmapInfo)kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast));
    CGColorSpaceRelease(space);
    if (!ctx) return NULL;
    CGContextSetRGBStrokeColor(ctx, 1, 1, 1, .85);
    CGContextSetLineWidth(ctx, 1.5);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    for (unsigned i = 0; i < 3; i++) {
        double angle = i * M_PI / 3, dx = cos(angle) * 9, dy = sin(angle) * 9;
        CGContextMoveToPoint(ctx, 16 - dx, 16 - dy);
        CGContextAddLineToPoint(ctx, 16 + dx, 16 + dy);
        CGContextStrokePath(ctx);
    }
    CGContextSetRGBFillColor(ctx, 1, 1, 1, .9);
    CGContextFillEllipseInRect(ctx, CGRectMake(14.5, 14.5, 3, 3));
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return image;
}

bool LarpSnowEmitterGeometry(double width, double height, bool fillScreen,
                             CGPoint *position, CGSize *area) {
    if (!position || !area || !isfinite(width) || !isfinite(height) ||
        width < 100 || width > 3000 || height < 100 || height > 3000) return false;
    *position = CGPointMake(width * .5, fillScreen ? height * .5 : -12);
    *area = CGSizeMake(width + 64, fillScreen ? height : 0);
    return true;
}
