#import <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>

typedef struct {
    double height;
    double width;
    double spacing;
    unsigned glyphCount;
} LarpClockLayout;

// Fits a HH:mm or HH:mm:ss row within the available portrait screen width.
LarpClockLayout LarpClockMakeLayout(double requestedHeight, double availableWidth,
                                  double digitAspect, double colonAspect, bool seconds);
