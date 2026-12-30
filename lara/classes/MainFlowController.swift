//
//  MainFlowController.swift
//  Better lara-f2
//
//  Drives the one-tap main screen pipeline:
//  signed profile -> exploit -> system (VFS / sandbox escape) -> RemoteCall
//  -> saved tweaks re-apply, with smooth live percentage progress.
//
//  Also restores an already-initialized system on foreground by
//  re-initializing ONLY RemoteCall (the kernel exploit context stays alive).
//

import Foundation
import Combine
import UIKit

/// Persists whether RemoteCall should be active. The main screen only
/// auto-restores RemoteCall on foreground if it was active when the app was
/// left (or was initialized by the one-tap flow). Tapping "Deactivate
/// RemoteCall" clears this flag, so a deactivated session stays deactivated
/// across background/foreground cycles and app restarts.
enum RemoteCallDesiredState {
    private static let key = "rcDesiredActive"

    static var isActive: Bool {
        get {
            if let value = UserDefaults.standard.object(forKey: key) as? Bool {
                return value
            }
            return true
        }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
        }
    }
}

final class MainFlowController: ObservableObject {
    enum Stage: Equatable {
        case idle
        case running
        case done
        case failed
    }

    private enum Phase: Hashable {
        case none
        case profile
        case exploit
        case vfs
        case sbx
        case rc
        case apply
        case done
    }

    private enum Mode {
        case none
        case full
        case restore
    }

    private struct StepRange {
        let base: Double
        let ceiling: Double
    }

    @Published private(set) var stage: Stage = .idle
    @Published private(set) var progress: Double = 0
    @Published private(set) var statusText: String = ""
    @Published private(set) var logs: [String] = []
    @Published private(set) var isRestoring: Bool = false
    @Published private(set) var lastError: String?
    @Published private(set) var resultSummary: String?
    @Published private(set) var needsRespring: Bool = false

    private let mgr: laramgr
    private var cancellables = Set<AnyCancellable>()
    private var timer: Timer?
    private var phase: Phase = .none
    private var phaseBase: Double = 0
    private var phaseCeiling: Double = 1
    private var phaseStart: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()
    private var ranges: [Phase: StepRange] = [:]
    private var mode: Mode = .none
    private var skipReapply = false
    private var flowToken = UUID()
    private var restoreToken = UUID()
    private var lastLogCount = 0
    private var lastIngestedLine: String?

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    init(mgr: laramgr) {
        self.mgr = mgr
        lastLogCount = globallogger.logs.count

        globallogger.$logs
            .receive(on: RunLoop.main)
            .sink { [weak self] lines in
                guard let self else { return }
                if lines.count < self.lastLogCount {
                    // Logger trimmed its in-memory buffer; resync and keep going.
                    self.lastLogCount = lines.count
                    return
                }
                guard lines.count > self.lastLogCount else { return }
                let newLines = lines[self.lastLogCount..<lines.count]
                self.lastLogCount = lines.count
                for line in newLines {
                    self.ingestLog(line)
                }
            }
            .store(in: &cancellables)

        mgr.$dsstatus
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                guard let self else { return }
                guard self.stage == .running, !self.isRestoring, self.phase == .exploit,
                      !status.isEmpty else { return }
                self.statusText = status
            }
            .store(in: &cancellables)
    }

    deinit {
        timer?.invalidate()
    }

    // MARK: - Public actions

    /// Start (or continue) the full one-tap pipeline. Stages that are already
    /// initialized are skipped automatically; the progress ranges are
    /// normalized across the remaining stages.
    func start(mgr: laramgr, store: TweakProfileStore, skipReapply: Bool) {
        guard !isRestoring else { return }
        guard stage != .running else { return }

        flowToken = UUID()
        let token = flowToken
        restoreToken = UUID()
        mode = .full
        self.skipReapply = skipReapply
        againPrepareUI()
        ranges = makeRanges(mgr: mgr, store: store, skipReapply: skipReapply)

        if ranges.isEmpty {
            // Everything is already initialized and there is nothing to apply.
            appendLog("Runtime already active")
            finishFlow(mgr: mgr, summary: nil)
            return
        }

        appendLog("Loading exploit and runtime…")
        beginProfile(mgr: mgr, store: store, token: token)
    }

    /// Retry after a failed run using the current settings.
    func retry(mgr: laramgr, store: TweakProfileStore, skipReapply: Bool) {
        if isRestoring {
            beginRestore(mgr)
            return
        }
        stage = .idle
        lastError = nil
        progress = 0
        start(mgr: mgr, store: store, skipReapply: skipReapply)
    }

    /// Destroy the SpringBoard RemoteCall session while keeping the kernel
    /// exploit context alive for a fast reconnect on the next tap.
    func deactivate(mgr: laramgr) {
        flowToken = UUID()
        restoreToken = UUID()
        mode = .none
        stopTimer()
        isRestoring = false
        RemoteCallDesiredState.isActive = false
        appendLog("Deactivating RemoteCall…")
        mgr.rcdestroy { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.stage = .idle
                self.phase = .none
                self.progress = 0
                self.statusText = ""
                self.resultSummary = nil
                self.needsRespring = false
                self.lastError = nil
                self.appendLog("RemoteCall deactivated")
            }
        }
    }

    /// Return to a clean idle screen after a failure.
    func resetToIdle() {
        flowToken = UUID()
        restoreToken = UUID()
        mode = .none
        stopTimer()
        stage = .idle
        phase = .none
        progress = 0
        statusText = ""
        resultSummary = nil
        needsRespring = false
        lastError = nil
    }

    /// Called when the app becomes inactive/backgrounded. Any in-flight UI
    /// pipeline is cancelled; the kernel exploit context itself stays alive
    /// in laramgr and is picked up again on the next foreground.
    func handleBackground() {
        restoreToken = UUID()
        guard stage == .running else { return }
        flowToken = UUID()
        stopTimer()
        let wasRestoring = isRestoring
        stage = .idle
        phase = .none
        mode = .none
        isRestoring = false
        progress = 0
        statusText = ""
        lastError = nil
        resultSummary = nil
        needsRespring = false
        if wasRestoring {
            appendLog("RemoteCall restore paused")
        } else {
            appendLog("Paused by background")
        }
    }

    /// Called on launch, on every foreground transition, and whenever the
    /// exploit becomes ready. If the system is already initialized but
    /// RemoteCall was suspended (or never finished), restore ONLY RemoteCall.
    func handleForeground(mgr: laramgr) {
        guard mgr.dsready, !mgr.appInBackground else { return }
        if stage == .running && !isRestoring { return }
        if isRestoring { return }
        if mgr.rcready {
            RemoteCallDesiredState.isActive = true
            if stage == .idle {
                stage = .done
                progress = 1
                statusText = L("All done!")
            }
            return
        }
        // Only bring RemoteCall back automatically if the user had it active
        // when leaving. A manually deactivated session stays deactivated.
        guard RemoteCallDesiredState.isActive else {
            if stage == .done {
                stage = .idle
                progress = 0
                statusText = ""
            }
            return
        }
        beginRestore(mgr)
    }

    // MARK: - Full pipeline

    private func againPrepareUI() {
        stage = .running
        progress = 0
        lastError = nil
        resultSummary = nil
        needsRespring = false
        statusText = L("Preparing profile…")
        phase = .none
        phaseBase = 0
        phaseCeiling = 1
        startTimer()
    }

    private func makeRanges(mgr: laramgr, store: TweakProfileStore, skipReapply: Bool) -> [Phase: StepRange] {
        let methodRaw = UserDefaults.standard.string(forKey: "selectedMethod") ?? method.hybrid.rawValue
        let needsVFS = methodRaw == method.vfs.rawValue || methodRaw == method.hybrid.rawValue
        let needsSBX = methodRaw == method.sbx.rawValue || methodRaw == method.hybrid.rawValue

        var steps: [(Phase, Double)] = []
        if !mgr.dsready {
            steps.append((.profile, 0.02))
            steps.append((.exploit, 0.50))
        }
        if needsVFS && !mgr.vfsready { steps.append((.vfs, 0.09)) }
        if needsSBX && !mgr.sbxready { steps.append((.sbx, 0.08)) }
        if !(mgr.rcready && mgr.sbProc != nil && !(mgr.sbProc?.isBroken ?? true)) {
            steps.append((.rc, 0.25))
        }
        if !skipReapply && store.nextRecommendedPhase != nil {
            steps.append((.apply, 0.12))
        }

        let total = steps.reduce(0.0) { $0 + $1.1 }
        guard total > 0 else { return [:] }
        var out: [Phase: StepRange] = [:]
        var cursor = 0.0
        for (p, weight) in steps {
            let base = cursor / total
            cursor += weight
            let ceiling = cursor / total
            out[p] = StepRange(base: base, ceiling: ceiling)
        }
        return out
    }

    private func beginProfile(mgr: laramgr, store: TweakProfileStore, token: UUID) {
        guard token == flowToken else { return }
        setPhase(.profile, status: L("Preparing profile…"))
        offsets_init()
        mgr.profileReady = lara_profile_ready()
        if mgr.profileReady {
            beginExploit(mgr: mgr, store: store, token: token)
            return
        }
        appendLog("Fetching signed profile…")
        RemoteProfileUpdater.shared.refreshProfile { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, token == self.flowToken else { return }
                offsets_init()
                mgr.profileReady = lara_profile_ready()
                if mgr.profileReady {
                    self.appendLog("Signed profile ready")
                    self.beginExploit(mgr: mgr, store: store, token: token)
                } else {
                    self.fail(L("No signed profile for this device/build"))
                }
            }
        }
    }

    private func beginExploit(mgr: laramgr, store: TweakProfileStore, token: UUID) {
        guard token == flowToken else { return }
        if mgr.dsready {
            beginSystem(mgr: mgr, store: store, token: token)
            return
        }
        if mgr.dsrunning {
            setPhase(.exploit, status: L("Waiting for exploit…"))
            poll(token: token, timeout: 240, condition: {
                mgr.dsready || (!mgr.dsrunning && mgr.dsattempted)
            }, onReady: {
                if mgr.dsready {
                    self.beginSystem(mgr: mgr, store: store, token: token)
                } else {
                    self.fail(mgr.dsstatus.isEmpty ? L("Exploit failed") : mgr.dsstatus)
                }
            }, onTimeout: {
                self.fail(mgr.dsstatus.isEmpty ? L("Exploit timed out") : mgr.dsstatus)
            })
            return
        }

        setPhase(.exploit, status: L("Exploiting…"))
        appendLog("Starting exploit…")
        offsets_init()
        mgr.profileReady = lara_profile_ready()
        guard mgr.profileReady else {
            fail(L("No signed profile for this device/build"))
            return
        }
        mgr.run { [weak self] ok in
            DispatchQueue.main.async {
                guard let self, token == self.flowToken else { return }
                if ok || mgr.dsready {
                    self.appendLog("Exploit successful")
                    self.beginSystem(mgr: mgr, store: store, token: token)
                } else {
                    self.fail(mgr.dsstatus.isEmpty ? L("Exploit failed") : mgr.dsstatus)
                }
            }
        }
    }

    private func beginSystem(mgr: laramgr, store: TweakProfileStore, token: UUID) {
        guard token == flowToken else { return }
        let methodRaw = UserDefaults.standard.string(forKey: "selectedMethod") ?? method.hybrid.rawValue
        let needsVFS = methodRaw == method.vfs.rawValue || methodRaw == method.hybrid.rawValue
        let needsSBX = methodRaw == method.sbx.rawValue || methodRaw == method.hybrid.rawValue

        if needsVFS && !mgr.vfsready {
            if mgr.vfsrunning {
                setPhase(.vfs, status: L("Waiting for system initialization…"))
                poll(token: token, timeout: 120, condition: { !mgr.vfsrunning },
                     onReady: { self.beginSystem(mgr: mgr, store: store, token: token) },
                     onTimeout: { self.fail(L("System initialization timed out")) })
                return
            }
            setPhase(.vfs, status: L("Initializing system…"))
            appendLog("Initializing VFS…")
            mgr.vfsinit { [weak self] ok in
                DispatchQueue.main.async {
                    guard let self, token == self.flowToken else { return }
                    if ok || mgr.vfsready {
                        self.appendLog("VFS ready")
                        self.beginSystem(mgr: mgr, store: store, token: token)
                    } else {
                        self.fail(L("VFS initialization failed"))
                    }
                }
            }
            return
        }

        if needsSBX && !mgr.sbxready {
            if mgr.sbxrunning {
                setPhase(.sbx, status: L("Waiting for system initialization…"))
                poll(token: token, timeout: 120, condition: { !mgr.sbxrunning },
                     onReady: { self.beginSystem(mgr: mgr, store: store, token: token) },
                     onTimeout: { self.fail(L("System initialization timed out")) })
                return
            }
            setPhase(.sbx, status: L("Escaping sandbox…"))
            appendLog("Escaping sandbox…")
            mgr.sbxescape { [weak self] ok in
                DispatchQueue.main.async {
                    guard let self, token == self.flowToken else { return }
                    if ok || mgr.sbxready {
                        self.appendLog("Sandbox escape ready")
                        self.beginSystem(mgr: mgr, store: store, token: token)
                    } else {
                        self.fail(L("Sandbox escape failed"))
                    }
                }
            }
            return
        }

        beginRemoteCall(mgr: mgr, store: store, token: token)
    }

    private func beginRemoteCall(mgr: laramgr, store: TweakProfileStore, token: UUID) {
        guard token == flowToken else { return }
        if mgr.rcready && mgr.sbProc != nil && !(mgr.sbProc?.isBroken ?? true) {
            beginApply(mgr: mgr, store: store, token: token)
            return
        }
        guard !mgr.appInBackground else {
            fail(L("App went to background"))
            return
        }

        if mgr.rcrunning || mgr.sceneTransitioning {
            setPhase(.rc, status: L("Waiting for RemoteCall…"))
            poll(token: token, timeout: 45, condition: {
                !mgr.sceneTransitioning && !mgr.rcrunning && !mgr.appInBackground
            }, onReady: {
                self.beginRemoteCall(mgr: mgr, store: store, token: token)
            }, onTimeout: {
                self.fail(mgr.rcLastError ?? L("RemoteCall initialization timed out"))
            })
            return
        }

        func startRC(attempt: Int) {
            guard token == self.flowToken else { return }
            guard !mgr.appInBackground else {
                self.fail(L("App went to background"))
                return
            }
            if mgr.rcready && mgr.sbProc != nil && !(mgr.sbProc?.isBroken ?? true) {
                self.appendLog("RemoteCall ready")
                self.beginApply(mgr: mgr, store: store, token: token)
                return
            }
            if mgr.rcrunning || mgr.sceneTransitioning {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    startRC(attempt: attempt)
                }
                return
            }
            self.setPhase(.rc, status: attempt > 1 ? L("Retrying RemoteCall…") : L("Initializing RemoteCall…"))
            if attempt == 1 { self.appendLog("Initializing RemoteCall…") }
            mgr.rcinit(process: "SpringBoard", migbypass: false) { [weak self] ok in
                DispatchQueue.main.async {
                    guard let self, token == self.flowToken else { return }
                    if (ok && mgr.rcready) || mgr.rcready {
                        RemoteCallDesiredState.isActive = true
                        self.appendLog("RemoteCall ready")
                        self.beginApply(mgr: mgr, store: store, token: token)
                        return
                    }
                    if attempt < 2 && mgr.dsready && !mgr.appInBackground {
                        self.appendLog("Retrying RemoteCall with another thread…")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                            startRC(attempt: attempt + 1)
                        }
                        return
                    }
                    self.fail(mgr.rcLastError ?? L("RemoteCall initialization failed"))
                }
            }
        }
        startRC(attempt: 1)
    }

    private func beginApply(mgr: laramgr, store: TweakProfileStore, token: UUID) {
        guard token == flowToken else { return }
        if mgr.rcready { RemoteCallDesiredState.isActive = true }
        if skipReapply {
            appendLog("Saved tweaks skipped")
            finishFlow(mgr: mgr, summary: nil, skippedTweaks: true)
            return
        }
        guard let reapplyPhase = store.nextRecommendedPhase else {
            finishFlow(mgr: mgr, summary: nil)
            return
        }
        if store.isRunning {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.beginApply(mgr: mgr, store: store, token: token)
            }
            return
        }

        setPhase(.apply, status: reapplyPhase == .preRespring ? L("Applying files & fonts…") : L("Applying live tweaks…"))
        appendLog(reapplyPhase == .preRespring ? "Applying files & fonts…" : "Applying live tweaks…")
        store.reapply(phase: reapplyPhase, mgr: mgr) { [weak self] summary in
            DispatchQueue.main.async {
                guard let self, token == self.flowToken else { return }
                self.appendLog("[Profile] applied=\(summary.appliedCount) skipped=\(summary.skippedCount) failed=\(summary.failedCount)")
                for result in summary.results where result.status == .failed {
                    self.appendLog("Failed: \(result.name)")
                }
                self.finishFlow(mgr: mgr, summary: summary)
            }
        }
    }

    private func finishFlow(mgr: laramgr, summary: TweakBatchSummary?, skippedTweaks: Bool = false) {
        if mgr.rcready { RemoteCallDesiredState.isActive = true }
        flowToken = UUID()
        stopTimer()
        isRestoring = false
        mode = .none
        phase = .done
        stage = .done
        progress = 1.0
        statusText = L("All done!")
        needsRespring = summary?.needsRespring ?? false
        if let summary {
            var parts: [String] = []
            if summary.appliedCount > 0 { parts.append(LF("Applied: %d", summary.appliedCount)) }
            if summary.skippedCount > 0 { parts.append(LF("Skipped: %d", summary.skippedCount)) }
            if summary.failedCount > 0 { parts.append(LF("Failed: %d", summary.failedCount)) }
            if summary.completedPhase == .preRespring && summary.hasPendingLivePhase {
                needsRespring = true
                parts.append(L("Respring required for Step 2"))
            }
            resultSummary = parts.joined(separator: " · ")
        } else {
            resultSummary = skippedTweaks ? L("Saved tweaks skipped") : nil
        }
        appendLog("All done!")
    }

    private func fail(_ message: String) {
        flowToken = UUID()
        stopTimer()
        mode = .none
        isRestoring = false
        phase = .none
        stage = .failed
        statusText = L("Failed")
        lastError = message
        appendLog("Error: \(message)")
    }

    // MARK: - Foreground RemoteCall restore

    private func beginRestore(_ mgr: laramgr) {
        guard mgr.dsready, !mgr.appInBackground else { return }
        if mgr.rcready {
            if stage == .idle {
                stage = .done
                progress = 1
                statusText = L("All done!")
            }
            return
        }

        restoreToken = UUID()
        let token = restoreToken
        flowToken = UUID()
        mode = .restore
        isRestoring = true
        stage = .running
        progress = 0
        lastError = nil
        resultSummary = nil
        needsRespring = false
        ranges = [.rc: StepRange(base: 0.03, ceiling: 0.94)]
        setPhase(.rc, status: L("Restoring RemoteCall…"))
        appendLog("Restoring RemoteCall session…")
        startTimer()
        waitForResumeThenRestore(mgr: mgr, token: token, started: CFAbsoluteTimeGetCurrent())
    }

    private func waitForResumeThenRestore(mgr: laramgr, token: UUID, started: CFAbsoluteTime) {
        guard token == restoreToken else { return }
        if mgr.appInBackground {
            cancelRestore()
            return
        }
        if mgr.rcready {
            finishRestore()
            return
        }
        if CFAbsoluteTimeGetCurrent() - started > 55 {
            failRestore(mgr.rcLastError ?? L("RemoteCall restore timed out"))
            return
        }
        if !mgr.sceneTransitioning && !mgr.rcrunning {
            // Give laramgr's own foreground recovery (rcinitRecovering) a
            // moment to start before launching an independent attempt.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                guard let self, token == self.restoreToken else { return }
                if mgr.appInBackground {
                    self.cancelRestore()
                    return
                }
                if mgr.rcready {
                    self.finishRestore()
                    return
                }
                if mgr.sceneTransitioning || mgr.rcrunning {
                    self.waitForResumeThenRestore(mgr: mgr, token: token, started: started)
                    return
                }
                self.beginRestoreRC(attempt: 1, mgr: mgr, token: token)
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.waitForResumeThenRestore(mgr: mgr, token: token, started: started)
        }
    }

    private func beginRestoreRC(attempt: Int, mgr: laramgr, token: UUID) {
        guard token == restoreToken else { return }
        if mgr.appInBackground {
            cancelRestore()
            return
        }
        if mgr.rcready {
            finishRestore()
            return
        }
        if mgr.rcrunning || mgr.sceneTransitioning {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, token == self.restoreToken else { return }
                if mgr.rcready {
                    self.finishRestore()
                    return
                }
                self.beginRestoreRC(attempt: attempt, mgr: mgr, token: token)
            }
            return
        }
        if attempt > 1 {
            statusText = L("Retrying RemoteCall…")
        }
        mgr.rcinit(process: "SpringBoard", migbypass: false) { [weak self] ok in
            DispatchQueue.main.async {
                guard let self, token == self.restoreToken else { return }
                if mgr.rcready {
                    self.finishRestore()
                    return
                }
                if attempt < 2 && mgr.dsready && !mgr.appInBackground {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        self.beginRestoreRC(attempt: attempt + 1, mgr: mgr, token: token)
                    }
                    return
                }
                self.failRestore(mgr.rcLastError ?? L("RemoteCall initialization failed"))
            }
        }
    }

    private func finishRestore() {
        guard isRestoring else { return }
        RemoteCallDesiredState.isActive = true
        restoreToken = UUID()
        flowToken = UUID()
        stopTimer()
        isRestoring = false
        mode = .none
        phase = .done
        stage = .done
        progress = 1.0
        statusText = L("All done!")
        resultSummary = nil
        needsRespring = false
        appendLog("RemoteCall restored")
    }

    private func failRestore(_ message: String) {
        restoreToken = UUID()
        flowToken = UUID()
        stopTimer()
        isRestoring = false
        mode = .none
        phase = .none
        stage = .idle
        progress = 0
        statusText = ""
        lastError = message
        appendLog("RemoteCall restore failed")
    }

    private func cancelRestore() {
        restoreToken = UUID()
        guard isRestoring else { return }
        stopTimer()
        isRestoring = false
        mode = .none
        phase = .none
        stage = .idle
        progress = 0
        statusText = ""
        appendLog("RemoteCall restore paused")
    }

    // MARK: - Timer / progress

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func setPhase(_ next: Phase, status: String) {
        phase = next
        phaseStart = CFAbsoluteTimeGetCurrent()
        if let range = ranges[next] {
            phaseBase = range.base
            phaseCeiling = range.ceiling
        } else {
            phaseBase = min(progress + 0.01, 0.95)
            phaseCeiling = min(0.995, phaseBase + 0.08)
        }
        if phaseBase < progress {
            phaseBase = progress
        }
        if phaseCeiling <= phaseBase {
            phaseCeiling = min(0.995, phaseBase + 0.01)
        }
        if progress < phaseBase {
            progress = phaseBase
        }
        statusText = status
    }

    private func tick() {
        guard stage == .running, phase != .none, phase != .done else { return }
        let elapsed = max(0, CFAbsoluteTimeGetCurrent() - phaseStart)
        let span = max(0, phaseCeiling - phaseBase)
        let desired: Double

        switch phase {
        case .exploit:
            let ds = min(1.0, max(0.0, mgr.dsprogress))
            let creep = min(0.55, elapsed * 0.012)
            desired = phaseBase + span * max(ds, creep)
        case .vfs:
            let vp = min(1.0, max(0.0, mgr.vfsprogress))
            let creep = min(0.35, 0.08 + elapsed * 0.06)
            desired = phaseBase + span * max(vp, creep)
        case .sbx:
            desired = phaseBase + min(span, span * elapsed * 0.45)
        case .rc:
            desired = phaseBase + min(span, span * elapsed * 0.085)
        case .apply:
            desired = phaseBase + min(span, span * elapsed * 0.16)
        case .profile:
            desired = phaseBase + min(span, span * elapsed * 0.50)
        case .none, .done:
            return
        }

        let target = min(max(desired, phaseBase), phaseCeiling)
        if target > progress {
            let next = progress + (target - progress) * 0.24
            let minStep = 0.0004
            progress = min(phaseCeiling, max(next, progress + minStep))
            if progress > target {
                progress = target
            }
        }
        if progress > 0.995 { progress = 0.995 }
    }

    // MARK: - Polling helper

    private func poll(token: UUID, timeout: TimeInterval,
                      condition: @escaping () -> Bool,
                      onReady: @escaping () -> Void,
                      onTimeout: @escaping () -> Void) {
        let start = CFAbsoluteTimeGetCurrent()
        func check() {
            guard token == flowToken else { return }
            if condition() {
                onReady()
                return
            }
            if CFAbsoluteTimeGetCurrent() - start > timeout {
                onTimeout()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                check()
            }
        }
        DispatchQueue.main.async(execute: check)
    }

    // MARK: - Logs

    private func appendLog(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if clean == lastIngestedLine { return }
        lastIngestedLine = clean
        let stamp = Self.timeFormatter.string(from: Date())
        logs.append("[\(stamp)] \(clean)")
        if logs.count > 80 {
            logs.removeFirst(logs.count - 80)
        }
    }

    private func ingestLog(_ raw: String) {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        guard line.count < 300 else { return }
        // Skip divider/blank decoration lines.
        if line.allSatisfy({ $0 == "-" || $0 == "=" || $0 == " " || $0 == "\t" || $0 == "\n" }) { return }
        let lower = line.lowercased()
        // Ignore very noisy low-level traces from RemoteCall/libkrw; keep the
        // meaningful milestone lines visible in the compact card.
        let noisyPrefixes = ["(rc.term)", "(rc)", "(krw", "(libkrw)", "(exc)", "(utils)", "(sbx)", "(vfs)", "(ds)", "(crash)", "(aslr)"]
        if noisyPrefixes.contains(where: { lower.hasPrefix($0) }) { return }
        let keywords = [
            "exploit success", "exploit failed", "starting exploit",
            "vfs ready", "vfs init", "sandbox escape ready", "sandbox escape failed",
            "remote call initialized", "remote call init failed", "initializing remote call",
            "carrier resumed", "resumeafterbackground", "respring", "panic",
            "[profile] phase=", "signed profile"
        ]
        guard keywords.contains(where: { lower.contains($0) }) else { return }
        appendLog(line)
    }
}
