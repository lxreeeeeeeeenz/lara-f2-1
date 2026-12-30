#import <Foundation/Foundation.h>

static BOOL sc_uses_seconds(NSString *format) {
    BOOL quoted = NO;
    for (NSUInteger index = 0; index < format.length; index++) {
        unichar character = [format characterAtIndex:index];
        if (character == '\'') {
            if (index + 1 < format.length && [format characterAtIndex:index + 1] == '\'') index++;
            else quoted = !quoted;
        } else if (!quoted && (character == 's' || character == 'S')) return YES;
    }
    return NO;
}

