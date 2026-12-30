//
//  CLLiveBake.h
//  lara-f2 — Cylinder port (MIT, ryannair05/Cylinder-Reborn)
//
//  Cylinder Live: turns the selected Lua effects into Core Animation keyframe
//  animations for a real home screen layout. The scripts run here, in lara,
//  once per sampled scroll position; SpringBoard only ever receives ordinary
//  CAAnimation objects, which its own scroll view then scrubs (see
//  CLLiveBridge.m). Nothing in this file talks to SpringBoard.
//

#ifndef CLLIVEBAKE_H
#define CLLIVEBAKE_H

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import "CylinderLua.h"

NS_ASSUME_NONNULL_BEGIN

/// Animation key every Cylinder Live animation is added under.
extern NSString *const CLLiveAnimationKey;
/// Key path of the first child of every baked group; that child's fromValue
/// is the group's binding key (a double NSNumber).
extern NSString *const CLLiveBindingKeyName;
/// KVC key on the icon scroll view's layer holding the {binding key: animation} table.
extern NSString *const CLLiveTableKeyName;

/// Layer time while a page is being scrubbed is `CLLiveTimeBase + scrollX / pagePitch`.
/// It is a few seconds, far below any real media time, so an animation
/// SpringBoard starts mid-swipe simply finishes when the swipe ends.
extern const double CLLiveTimeBase;
/// Cell part of a page's own binding key (icons use their quantised centre).
extern const double CLLivePageCellKey;
/// Multiplier that separates the page index from the cell part of a key.
extern const double CLLivePageKeyStride;
/// Multiplier that separates the quantised row from the quantised column.
extern const double CLLiveRowKeyStride;

/// One icon list page as SpringBoard lays it out.
@interface CLLivePage : NSObject
/// Page layer centre and size in the scroll view's content coordinates.
@property (nonatomic) double centerX;
@property (nonatomic) double centerY;
@property (nonatomic) double width;
@property (nonatomic) double height;
/// Each icon is @[centerX, centerY, width, height] in page coordinates.
@property (nonatomic, copy) NSArray<NSArray<NSNumber *> *> *icons;
@end

@interface CLLiveSnapshot : NSObject
/// Width of the icon scroll view.
@property (nonatomic) double scrollWidth;
/// How far the scroll view moves per page. Equal to scrollWidth on an
/// ordinary iPhone; half of it where two pages show side by side (an
/// unfolded iPhone Duo).
@property (nonatomic) double pagePitch;
/// Pages visible at once: scrollWidth / pagePitch, at least 1.
@property (nonatomic) int visibleSlots;
@property (nonatomic) double screenWidth;
@property (nonatomic) double screenHeight;
@property (nonatomic) int columns;
@property (nonatomic) int rows;
@property (nonatomic, copy) NSArray<CLLivePage *> *pages;
@end

@interface CLLiveBakeResult : NSObject
/// zlib-compressed keyed archive of @{ "table": {key: CAAnimationGroup} }.
@property (nonatomic, strong, nullable) NSData *archive;
/// The same table, uncompressed and unarchived (used by tests).
@property (nonatomic, strong, nullable) NSDictionary<NSNumber *, CAAnimation *> *table;
@property (nonatomic) NSUInteger archivedLength;
/// Quantisation used by the binding key: floor((centre + phase) / bucket).
@property (nonatomic) double bucket;
@property (nonatomic) double phaseX;
@property (nonatomic) double phaseY;
@property (nonatomic) NSUInteger pageCount;
@property (nonatomic) NSUInteger animatedPageCount;
@property (nonatomic) NSUInteger iconCount;
@property (nonatomic) NSUInteger animatedIconCount;
@property (nonatomic) NSUInteger sampleCount;
@property (nonatomic, copy) NSString *message;
@end

/// Binding key of an icon whose layer centre is (x, y) on the page whose own
/// layer centre is pageCenterX. Mirrors the expression SpringBoard evaluates.
double CLLiveIconKey(double x, double y, double pageCenterX, double pagePitch,
                     double bucket, double phaseX, double phaseY);
double CLLivePageKey(double pageCenterX, double pagePitch);

/// Runs the engine's scripts over every page of the snapshot. `scriptIndex`
/// < 0 runs all loaded scripts together, otherwise only that one.
/// `samplesPerSide` is the number of keyframes between "page at rest" and
/// "page one full step away" (the animation has 2 * samplesPerSide + 1).
///
/// A page's animation runs over visibleSlots + 1 units of layer time: one
/// unit entering on the trailing side, visibleSlots - 1 units at rest while
/// it crosses the screen, and one unit leaving on the leading side.
CLLiveBakeResult *CLLiveBake(CLLiveSnapshot *snapshot, CLCylinderEngine *engine,
                             int scriptIndex, int samplesPerSide);

NS_ASSUME_NONNULL_END

#endif /* CLLIVEBAKE_H */
