//
//  TweakAutoApply.swift
//  lara
//
//  One-tap orchestrator for Saved Tweaks: ensure signed profile, exploit,
//  system initialization (VFS / SBX), and RemoteCall before re-applying.
//

import Foundation

extension TweakProfileStore {
    /// Re-apply a saved phase, automatically bringing up the runtime first:
    /// signed profile -> exploit -> Initialize System -> Initialize RemoteCall
    /// (for live tweaks) -> reapply.
    func reapplyWithRuntimeSetup(phase: ReapplyPhase,
                                 mgr: laramgr,
                                 status: @escaping (String) -> Void,
                                 completion: @escaping (TweakBatchSummary) -> Void) {
        guard !isRunning else { return }

        func fail(_ detail: String) {
            let result = TweakBatchResult(name: "Runtime setup", status: .failed, detail: detail)
            let summary = TweakBatchSummary(appliedCount: 0, restoredCount: 0, skippedCount: 0,
                                            failedCount: 1, needsRespring: false, needsReboot: false,
                                            completedPhase: nil, hasPendingLivePhase: phase == .live,
                                            results: [result])
            DispatchQueue.main.async {
                status("")
                completion(summary)
            }
        }

        func poll(_ condition: @escaping () -> Bool, timeout: TimeInterval,
                  next: @escaping () -> Void, failed: @escaping () -> Void) {
            let start = CFAbsoluteTimeGetCurrent()
            func check() {
                if condition() { next(); return }
                if CFAbsoluteTimeGetCurrent() - start > timeout { failed(); return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: check)
            }
            DispatchQueue.main.async(execute: check)
        }

        func applyNow() {
            status(phase == .preRespring ? L("Applying files & fonts…") : L("Applying live tweaks…"))
            self.reapply(phase: phase, mgr: mgr) { summary in
                DispatchQueue.main.async {
                    status("")
                    completion(summary)
                }
            }
        }

        func ensureRemoteCall() {
            if phase == .preRespring {
                applyNow()
                return
            }
            if mgr.rcready && mgr.sbProc != nil && !(mgr.sbProc?.isBroken ?? true) {
                applyNow()
                return
            }
            if mgr.rcrunning || mgr.sceneTransitioning {
                status(L("Waiting for RemoteCall…"))
                poll({ mgr.rcready || (!mgr.rcrunning && !mgr.sceneTransitioning) }, timeout: 45, next: {
                    if mgr.rcready && mgr.sbProc != nil && !(mgr.sbProc?.isBroken ?? true) {
                        applyNow()
                    } else {
                        fail(mgr.rcLastError ?? "RemoteCall initialization did not complete")
                    }
                }, failed: {
                    fail(mgr.rcLastError ?? "RemoteCall initialization timed out")
                })
                return
            }
            func startRC(attempt: Int) {
                status(attempt > 1 ? L("Retrying RemoteCall…") : L("Initializing RemoteCall…"))
                mgr.rcinit(process: "SpringBoard", migbypass: false) { ok in
                    DispatchQueue.main.async {
                        if ok {
                            poll({ mgr.rcready && mgr.sbProc != nil && !(mgr.sbProc?.isBroken ?? true) },
                                 timeout: 20, next: { applyNow() }, failed: {
                                fail(mgr.rcLastError ?? "RemoteCall session is not ready")
                            })
                            return
                        }
                        if attempt < 2 {
                            // The failed target thread is now blacklisted; the
                            // next attempt selects another candidate.
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                                startRC(attempt: attempt + 1)
                            }
                            return
                        }
                        fail(mgr.rcLastError ?? "RemoteCall initialization failed")
                    }
                }
            }
            startRC(attempt: 1)
        }

        func ensureSystem() {
            let methodRaw = UserDefaults.standard.string(forKey: "selectedMethod") ?? method.hybrid.rawValue
            let needsVFS = methodRaw == method.vfs.rawValue || methodRaw == method.hybrid.rawValue
            let needsSBX = methodRaw == method.sbx.rawValue || methodRaw == method.hybrid.rawValue
            let ready = (!needsVFS || mgr.vfsready) && (!needsSBX || mgr.sbxready)
            if ready {
                ensureRemoteCall()
                return
            }
            if mgr.vfsrunning || mgr.sbxrunning {
                status(L("Waiting for system initialization…"))
                poll({ (!needsVFS || mgr.vfsready) && (!needsSBX || mgr.sbxready) },
                     timeout: 120, next: { ensureRemoteCall() }, failed: {
                    fail("System initialization did not complete")
                })
                return
            }
            status(L("Initializing system…"))
            let finish: (Bool) -> Void = { ok in
                DispatchQueue.main.async {
                    if ok || ((!needsVFS || mgr.vfsready) && (!needsSBX || mgr.sbxready)) {
                        ensureRemoteCall()
                    } else {
                        fail("System initialization failed (VFS=\(mgr.vfsready ? 1 : 0) SBX=\(mgr.sbxready ? 1 : 0))")
                    }
                }
            }
            if needsVFS && needsSBX {
                mgr.vfsinit { _ in
                    mgr.sbxescape { ok in finish(ok) }
                }
            } else if needsVFS {
                mgr.vfsinit { ok in finish(ok) }
            } else if needsSBX {
                mgr.sbxescape { ok in finish(ok) }
            } else {
                finish(true)
            }
        }

        func ensureExploit() {
            if mgr.dsready {
                ensureSystem()
                return
            }
            if mgr.dsrunning {
                status(L("Waiting for exploit…"))
                poll({ mgr.dsready || (!mgr.dsrunning && mgr.dsattempted) }, timeout: 180, next: {
                    if mgr.dsready { ensureSystem() }
                    else { fail(mgr.dsstatus.isEmpty ? "Exploit did not complete" : mgr.dsstatus) }
                }, failed: {
                    fail(mgr.dsstatus.isEmpty ? "Exploit timed out" : mgr.dsstatus)
                })
                return
            }
            status(L("Running exploit…"))
            offsets_init()
            mgr.profileReady = lara_profile_ready()
            guard mgr.profileReady else {
                fail(L("No signed profile for this device/build"))
                return
            }
            mgr.run { ok in
                DispatchQueue.main.async {
                    if ok || mgr.dsready {
                        ensureSystem()
                    } else {
                        fail(mgr.dsstatus.isEmpty ? "Exploit failed" : mgr.dsstatus)
                    }
                }
            }
        }

        DispatchQueue.main.async {
            if !mgr.profileReady {
                offsets_init()
                mgr.profileReady = lara_profile_ready()
            }
            if mgr.profileReady {
                ensureExploit()
                return
            }
            status(L("Fetching signed profile…"))
            RemoteProfileUpdater.shared.refreshProfile { ok, detail in
                DispatchQueue.main.async {
                    offsets_init()
                    mgr.profileReady = lara_profile_ready()
                    if mgr.profileReady {
                        ensureExploit()
                    } else {
                        fail("Signed profile unavailable: \(detail)")
                    }
                }
            }
        }
    }
}
