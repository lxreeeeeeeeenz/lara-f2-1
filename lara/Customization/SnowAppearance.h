#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>

// Bounded Core Animation cell settings shared by the effect and host tests.
NSArray<NSDictionary<NSString *, NSNumber *> *> *LarpSnowCellSettings(
    double height, double density, double size, double speed);
CGImageRef LarpCreateSnowflakeImage(void); // retained; caller releases

// Full-screen spawning avoids waiting for particles to travel from the top edge.
bool LarpSnowEmitterGeometry(double width, double height, bool fillScreen,
                             CGPoint *position, CGSize *area);
