#import "ClockArtwork.h"
#import <math.h>

CGImageRef LaraClockTintImage(CGImageRef image, double red, double green, double blue) {
    if (!image || !isfinite(red) || !isfinite(green) || !isfinite(blue) ||
        red < 0 || red > 1 || green < 0 || green > 1 || blue < 0 || blue > 1) return NULL;
    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    if (!width || !height || width > 4096 || height > 4096) return NULL;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, width * 4,
        space, (CGBitmapInfo)(kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast));
    CGColorSpaceRelease(space);
    if (!context) return NULL;
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
    unsigned char *pixels = CGBitmapContextGetData(context);
    // Nonseparable Color blend (SetLum + ClipColor), as used by Core Graphics.
    // Working on unpremultiplied RGB and restoring the original alpha avoids
    // turning translucent artwork edges into an opaque colored rectangle.
    const double tintLuminosity = .30 * red + .59 * green + .11 * blue;
    for (size_t i = 0; i < width * height; i++) {
        unsigned char *p = pixels + i * 4;
        if (!p[3]) { p[0] = p[1] = p[2] = 0; continue; }
        double alphaByte = p[3];
        double luminosity = .30 * fmin(1, p[0] / alphaByte) +
                            .59 * fmin(1, p[1] / alphaByte) +
                            .11 * fmin(1, p[2] / alphaByte);
        double shift = luminosity - tintLuminosity;
        double color[3] = { red + shift, green + shift, blue + shift };
        double minimum = fmin(color[0], fmin(color[1], color[2]));
        double maximum = fmax(color[0], fmax(color[1], color[2]));
        if (minimum < 0 && luminosity > minimum)
            for (unsigned c = 0; c < 3; c++) color[c] = luminosity + (color[c] - luminosity) * luminosity / (luminosity - minimum);
        if (maximum > 1 && maximum > luminosity)
            for (unsigned c = 0; c < 3; c++) color[c] = luminosity + (color[c] - luminosity) * (1 - luminosity) / (maximum - luminosity);
        for (unsigned c = 0; c < 3; c++) p[c] = (unsigned char)llround(fmax(0, fmin(1, color[c])) * alphaByte);
    }
    CGImageRef output = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return output;
}
