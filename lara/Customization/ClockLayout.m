#import "ClockLayout.h"
#import <math.h>

LarpClockLayout LarpClockMakeLayout(double height, double width,
                                  double digitAspect, double colonAspect, bool seconds) {
    LarpClockLayout empty = {0};
    if (!isfinite(height) || !isfinite(width) || !isfinite(digitAspect) || !isfinite(colonAspect) ||
        height <= 0 || width <= 0 || digitAspect <= 0 || colonAspect <= 0) return empty;
    unsigned digits = seconds ? 6 : 4, colons = seconds ? 2 : 1;
    unsigned count = digits + colons;
    double spacing = height * (4.0 / 92.0);
    double naturalWidth = height * (digits * digitAspect + colons * colonAspect) + (count - 1) * spacing;
    double scale = fmin(1, width / naturalWidth);
    return (LarpClockLayout){height * scale, naturalWidth * scale, spacing * scale, count};
}
