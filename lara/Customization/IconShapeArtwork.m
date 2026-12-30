#import "IconShapeArtwork.h"

CGImageRef LarpCreateIconShapeMask(NSInteger shape, size_t size) {
    if ((shape < 0 || shape > 2) || size < 16 || size > 1024) return NULL;
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, size, size, 8, size * 4,
        colorSpace, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(colorSpace);
    if (!context) return NULL;
    CGContextScaleCTM(context, size, size);
    CGContextTranslateCTM(context, 0, 1);
    CGContextScaleCTM(context, 1, -1);
    CGContextSetRGBFillColor(context, 1, 1, 1, 1);
    if (shape == 0) {
        CGContextFillEllipseInRect(context, CGRectMake(.01, .01, .98, .98));
    } else if (shape == 1) {
        // Draw in top-left coordinates so the exported heart points down.
        CGContextMoveToPoint(context, .5, .94);
        CGContextAddCurveToPoint(context, .39, .84, .06, .60, .06, .32);
        CGContextAddCurveToPoint(context, .06, .08, .36, .01, .5, .23);
        CGContextAddCurveToPoint(context, .64, .01, .94, .08, .94, .32);
        CGContextAddCurveToPoint(context, .94, .60, .61, .84, .5, .94);
        CGContextClosePath(context);
        CGContextFillPath(context);
    } else {
        // A clean, symmetric triple-drop silhouette: a tall rounded drop flowing
        // into two lower lobes with a soft centered notch.
        CGContextMoveToPoint(context, .50, .035);
        CGContextAddCurveToPoint(context, .40, .045, .33, .15, .33, .25);
        CGContextAddCurveToPoint(context, .33, .30, .35, .33, .39, .33);
        CGContextAddLineToPoint(context, .39, .69);
        CGContextAddLineToPoint(context, .61, .69);
        CGContextAddLineToPoint(context, .61, .33);
        CGContextAddCurveToPoint(context, .65, .33, .67, .30, .67, .25);
        CGContextAddCurveToPoint(context, .67, .15, .60, .045, .50, .035);
        CGContextClosePath(context);
        CGContextFillPath(context);
        CGContextFillEllipseInRect(context, CGRectMake(.19, .67, .32, .32));
        CGContextFillEllipseInRect(context, CGRectMake(.49, .67, .32, .32));
        CGContextFillRect(context, CGRectMake(.35, .67, .30, .15));
    }
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}
