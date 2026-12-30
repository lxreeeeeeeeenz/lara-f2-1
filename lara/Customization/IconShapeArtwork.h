#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

// 0: circle, 1: heart, 2: triple drop. Alpha-only mask rendered as an RGBA image.
// Returns a retained image, or NULL for unsupported shape/size.
CGImageRef LarpCreateIconShapeMask(NSInteger shape, size_t size);
