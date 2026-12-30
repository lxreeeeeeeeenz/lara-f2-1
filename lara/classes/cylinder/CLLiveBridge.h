//
//  CLLiveBridge.h
//  lara-f2 — Cylinder port (MIT, ryannair05/Cylinder-Reborn)
//
//  Cylinder Live: makes the selected effects play on the real home screen.
//
//  lara has no way to run Cylinder's Lua inside SpringBoard, so the effect is
//  baked here (CLLiveBake) into ordinary CAAnimation objects and SpringBoard is
//  left to play them itself:
//
//    * every baked animation covers one page travelling from one page-width
//      right of centre to one page-width left of centre;
//    * while the icon scroll view sits between two pages, each page layer is
//      paused (speed 0) and its timeOffset is set from the scroll position, so
//      Core Animation shows the keyframe that belongs to that position;
//    * at rest the page layers run normally again and the baked animations lie
//      in the past, so they change nothing.
//
//  The "set timeOffset from the scroll position" step is a short list of
//  NSInvocations that an update link fires while the home screen scrolls,
//  using only system methods that already exist there. No code is injected
//  and nothing is hooked; where SpringBoard has no icon visibility setting to
//  use, the existing swap in CLSpringBoardBridge is applied instead.
//

#ifndef CLLIVEBRIDGE_H
#define CLLIVEBRIDGE_H

#ifdef __cplusplus
extern "C" {
#endif

/// Bakes the scripts at `paths` for the current home screen and installs them
/// in SpringBoard, replacing an earlier install. `randomize` picks one of the
/// scripts at random instead of combining them. `turnSpeed` is how fast a page
/// settles after the finger lifts, 1 being the system's own speed. Requires
/// ch_remote_set_session() first. Returns 1 on success, 0 on failure; `msg`
/// receives a one-line result and `log` (optional) a step-by-step trace.
int cl_live_apply(const char *const *paths, int count, int randomize,
                  int samplesPerSide, double turnSpeed, char *msg, int cap, char *log, int logCap);

/// Removes everything cl_live_apply installed from the running SpringBoard.
/// Returns 1 when something was removed, 2 when nothing was installed, 0 on failure.
int cl_live_remove(char *msg, int cap);

/// 1 when this SpringBoard currently has Cylinder Live installed.
int cl_live_installed(void);

#ifdef __cplusplus
}
#endif

#endif /* CLLIVEBRIDGE_H */
