//
//  CylinderRunner.swift
//  lara-f2 — Cylinder port (MIT, ryannair05/Cylinder-Reborn)
//
//  Applies the saved effects from wherever lara currently is: runs the exploit
//  if it has not run, renews access that is about to expire, connects to
//  SpringBoard if needed, then applies. Nothing here starts without a tap.
//

import Combine
import SwiftUI

@MainActor
final class CylinderRunner: ObservableObject {
    static let shared = CylinderRunner()

    enum Step: Equatable {
        case idle
        case waiting(Int)
        case exploit, renewing, connecting, applying
        case done(String)
        case failed(String)

        var busy: Bool {
            switch self {
            case .idle, .done, .failed: return false
            default: return true
            }
        }
    }

    @Published private(set) var step: Step = .idle
    /// Whether this SpringBoard has the effects, as far as lara knows.
    @Published var installed = false
    /// Steps of the last apply, oldest first.
    @Published private(set) var details: [String] = []

    private static let bootKey = "cylinder_lastExploitBoot"
    private var task: Task<Void, Never>?

    private struct Stop: Error { let message: String }

    /// The exploit already ran since the last restart, but not in this lara.
    func needsRestart(_ mgr: laramgr) -> Bool {
        guard !mgr.dsready, let boot = Self.bootSession else { return false }
        return UserDefaults.standard.string(forKey: Self.bootKey) == boot
    }

    func start(_ mgr: laramgr) {
        guard !step.busy else { return }
        details = []
        step = mgr.rcready ? .applying : (mgr.dsready ? .connecting : .waiting(0))
        task = Task { [weak self] in await self?.run(mgr) }
    }

    /// Only the wait can be cancelled; a step that touches the system finishes.
    func cancelWait() {
        if case .waiting = step { task?.cancel() }
    }

    private func run(_ mgr: laramgr) async {
        Self.keepAwake(true)
        defer { Self.keepAwake(false) }
        do {
            let prefs = CylinderPrefs()
            guard prefs.enabled else { throw Stop(message: "Cylinder is switched off.") }
            let paths = await Self.paths(for: prefs.selected)
            guard !paths.isEmpty else { throw Stop(message: "Select at least one effect first.") }
            guard !isdebugged() else { throw Stop(message: "Open lara without a debugger attached.") }

            if !mgr.dsready {
                try await waitForSpringBoard()
                try await runExploit(mgr)
            }
            if !mgr.rcready || mgr.sbProc?.isBroken == true {
                try await connect(mgr)
            }

            step = .applying
            mgr.logmsg("(cyl) Apply to Home Screen...")
            let result = await Self.apply(mgr, paths: paths, randomize: prefs.randomized, turnSpeed: prefs.turnSpeed)
            details = result.log.split(separator: "\n").map(String.init)
            installed = result.ok
            mgr.logmsg("(cyl) Apply to Home Screen -> \(result.ok ? "ok" : "failed"): \(result.message)")
            step = result.ok ? .done(result.message) : .failed(result.message)
        } catch let stop as Stop {
            mgr.logmsg("(cyl) stopped: \(stop.message)")
            step = .failed(stop.message)
        } catch {
            step = .idle
        }
    }

    private func waitForSpringBoard() async throws {
        // lara-f2 does not gate RemoteCall on the arm64e.x1 post-restart settle timer.
        try Task.checkCancellation()
    }

    private func runExploit(_ mgr: laramgr) async throws {
        try Task.checkCancellation()
        step = .exploit
        offsets_init()
        mgr.profileReady = lara_profile_ready()
        if let boot = Self.bootSession { UserDefaults.standard.set(boot, forKey: Self.bootKey) }
        let ok = await withCheckedContinuation { done in
            mgr.run { done.resume(returning: $0) }
        }
        guard ok else { throw Stop(message: "The exploit did not finish. Restart the phone before trying again.") }
        await settle(mgr)
    }

    private func connect(_ mgr: laramgr) async throws {
        await settle(mgr)
        step = .connecting
        let ok = await withCheckedContinuation { done in
            mgr.rcinit(process: "SpringBoard", migbypass: false) { done.resume(returning: $0) }
        }
        guard ok, mgr.rcready else {
            throw Stop(message: mgr.rcLastError ?? "Could not connect to SpringBoard. Keep lara open while it connects.")
        }
    }

    /// Leaving or returning to lara finishes in the background.
    private func settle(_ mgr: laramgr) async {
        for _ in 0..<50 where mgr.sceneTransitioning || mgr.rcrunning {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    /// Off the main thread, the way the rest of lara runs its long steps.
    private static func background<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: work()) }
        }
    }

    private static func paths(for refs: [[String: String]]) async -> [String] {
        await background {
            let effects = CylinderCatalogModel.loadAllEffects().effects
            return refs.compactMap { ref in
                effects.first { $0.name == ref["effect"] && $0.folder == ref["effectFolder"] }?.path
            }
        }
    }

    private static func apply(_ mgr: laramgr, paths: [String], randomize: Bool, turnSpeed: Double) async
        -> (ok: Bool, message: String, log: String) {
        guard let proc = mgr.sbProc, !mgr.sceneTransitioning else {
            return (false, "The connection to SpringBoard closed. Keep lara open and try again.", "")
        }
        return await background {
            guard ch_remote_begin_operation() else {
                return (false, "RemoteCall is shutting down; try again.", "")
            }
            defer { ch_remote_end_operation() }
            guard !proc.isBroken else { return (false, "The connection to SpringBoard broke; try again.", "") }
            ch_remote_set_session(proc)
            return CylinderSpringBoardBridge.applyLive(paths: paths, randomize: randomize, turnSpeed: turnSpeed)
        }
    }

    private static func keepAwake(_ on: Bool) {
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = on
        #endif
    }

    private static var bootSession: String? {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &buffer, &size, nil, 0) == 0 else { return nil }
        let text = String(cString: buffer)
        return text.isEmpty ? nil : text
    }
}
