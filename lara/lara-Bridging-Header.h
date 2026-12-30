//
//  lara-Bridging-Header.h
//  lara
//

@import UIKit;
#import <Foundation/Foundation.h>

#import "krw_bridge.h"
#import "libkrw.h"
#import "offsets.h"
#import "offsets_profile.h"
#import "utils.h"
#import "vnode.h"
#import "apfs.h"
#import "vfs.h"
#import "dsc_kwrite.h"
#import "sbx.h"
#import "IconServices.h"
#import "rc.h"
#import "MarketplaceEnablerPort.h"
#import "RemoteCall.h"
#import "rctest.h"
#import "decrypt.h"
#import "persistence.h"
#import "ota.h"
#import "screentime.h"
#import "diagclean.h"
#import "classes/cyanide_home/CHome.h"
NSString *lara_flexclock(RemoteCall *proc, bool enabled, bool animated,
                         double height, double offset, NSString *tintHex, bool seconds);
NSString *lara_live_gravity(RemoteCall *proc, bool enabled, double strength, double bounce);
NSString *lara_live_gravity_toggle(RemoteCall *proc);
NSString *lara_live_gravity_motion(RemoteCall *proc);
NSString *lara_home_snow(RemoteCall *proc, bool enabled, double density,
                         double size, double speed, bool fillScreen);
NSString *lara_icon_shapes(RemoteCall *proc, bool enabled, int shape);
NSString *lara_status_clock(RemoteCall *proc, bool enabled, NSString *format);
NSString *status_bar_apply_colors(RemoteCall *proc, bool enabled, NSString *paletteJSON);
NSString *dynamic_island_apply_native(RemoteCall *proc, bool enabled,
                                      double red, double green, double blue,
                                      double radius, double opacity, bool keepVisible);
void cy_clear_external_proc(void);
void cy_clear_external_proc_preserving_theme(bool preserveTheme);
void cy_clear_external_proc_if_matches(RemoteCall * _Nullable proc, bool preserveTheme);
void cy_quiesce_external_proc(void);
void cy_resume_external_proc(void);
void cy_stop_all_status_overlays(void);
bool ch_remote_begin_operation(void);
void ch_remote_end_operation(void);
void ch_remote_begin_drain(void);
void ch_remote_wait_drain(void);
bool ch_remote_session_is_broken(void);

#import <zlib.h>

long findcachedataoff(const char *mgkey);
void LaraClearIconCache(void);

@interface UIDevice(Private)
+ (BOOL)_hasHomeButton;
@end

void test(NSString *path);

NS_ASSUME_NONNULL_BEGIN

@interface VarCleanBridge : NSObject

+ (NSDictionary *)loadRulesNamed:(NSString *)resourceName
                        inBundle:(NSBundle *)bundle
                           error:(NSError * _Nullable * _Nullable)error;

+ (BOOL)probePathExists:(NSString *)path
            isDirectory:(BOOL *)isDirectory
              isSymlink:(BOOL *)isSymlink;

@end

NS_ASSUME_NONNULL_END
