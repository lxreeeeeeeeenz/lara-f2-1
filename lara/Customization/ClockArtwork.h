#import <CoreGraphics/CoreGraphics.h>

// Returns a retained image. Hue/saturation follow the chosen color; source
// luminosity and alpha remain intact. The caller must release the result.
CGImageRef LaraClockTintImage(CGImageRef image, double red, double green, double blue);
