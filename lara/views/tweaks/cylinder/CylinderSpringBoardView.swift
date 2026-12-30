//
//  CylinderSpringBoardView.swift
//  lara-f2 — Cylinder port (MIT, ryannair05/Cylinder-Reborn)
//
//  Cylinder Live (apply the selected effects to the real home screen as
//  baked Core Animation animations that SpringBoard's own scroll view
//  scrubs), plus the RemoteCall probe of Cylinder's SpringBoard hook points,
//  the legacy visibility hook and the SpringBoard prefs plist export.
//

import SwiftUI

struct CylinderSpringBoardView: View {
    @ObservedObject var mgr: laramgr
    @ObservedObject var prefs: CylinderPrefs
    @ObservedObject var catalog: CylinderCatalogModel

    @State private var probes: [CylinderHookProbe] = []
    @State private var status = ""
    @State private var log = ""
    @State private var running = false
    @State private var hookInstalled = false
    @ObservedObject private var runner = CylinderRunner.shared
    @State private var probeSummary = ""

    private var selectedEffects: [CylinderEffect] {
        prefs.selected.compactMap { ref in
            guard let name = ref["effect"], let folder = ref["effectFolder"] else { return nil }
            return catalog.effects.first { $0.name == name && $0.folder == folder }
        }
    }

    private let prefsTarget = "/var/mobile/Library/Preferences/com.ryannair05.cylinder.plist"

    var body: some View {
        List {
            Section(header: HeaderLabel(text: "SpringBoard RemoteCall", icon: "terminal")) {
                HStack {
                    Text(L("SpringBoard RemoteCall"))
                    Spacer()
                    if mgr.rcready {
                        Image(systemName: "checkmark.circle").foregroundColor(.green)
                    } else if mgr.rcrunning {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(L("Not initialized")).foregroundColor(.secondary)
                    }
                }
                if !mgr.rcready {
                    Button(L("Initialize RemoteCall")) {
                        mgr.rcinit(process: "SpringBoard", migbypass: false)
                    }
                    .disabled(!mgr.dsready || mgr.rcrunning || isdebugged())
                }
            }.laraCardRow()

            Section(header: HeaderLabel(text: "Live Home Screen", icon: "sparkles"),
                    footer: Text(L("Home screen pages only. Apply again after changing effects, speed or layout, or after a respring."))) {
                CylinderReapplyRow(mgr: mgr, title: "Apply to Home Screen",
                                   enabled: !running && prefs.enabled && !selectedEffects.isEmpty)

                Button(role: .destructive) {
                    removeLive()
                } label: {
                    Label("Remove from Home Screen", systemImage: "stop.circle")
                }
                .disabled(running || runner.step.busy || !mgr.rcready || !runner.installed)

                HStack {
                    Text(L("Live Effects"))
                    Spacer()
                    Text(runner.installed ? L("Installed") : L("Not installed"))
                        .foregroundColor(runner.installed ? .green : .secondary)
                }
                if selectedEffects.isEmpty {
                    Text(L("Select at least one effect in the Effects Library first."))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                } else {
                    Text(selectedEffects.map { $0.name }.joined(separator: ", "))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                if !prefs.enabled {
                    Text(L("Cylinder is switched off on the previous screen."))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }.laraCardRow()

            Section(header: HeaderLabel(text: "RemoteCall Actions", icon: "wrench.and.screwdriver")) {
                Button {
                    probeHooks()
                } label: {
                    HStack {
                        Label("Probe Cylinder Hook Points", systemImage: "magnifyingglass")
                        Spacer()
                        if running { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(running || runner.step.busy || !mgr.rcready)

                Button {
                    installVisibilityHook()
                } label: {
                    Label("Install Visibility Hook", systemImage: "eye.slash")
                }
                .disabled(running || runner.step.busy || !mgr.rcready || hookInstalled)

                Button {
                    restoreVisibilityHook()
                } label: {
                    Label("Restore Visibility Hook", systemImage: "arrow.uturn.backward")
                }
                .disabled(running || runner.step.busy || !mgr.rcready || !hookInstalled)

                HStack {
                    Text(L("Visibility Hook"))
                    Spacer()
                    Text(hookInstalled ? L("Installed") : L("Not installed"))
                        .foregroundColor(hookInstalled ? .green : .secondary)
                }

                Button {
                    exportPrefsPlist()
                } label: {
                    Label("Write Prefs Plist to SpringBoard Domain", systemImage: "doc.badge.gearshape")
                }
                .disabled(running || runner.step.busy || (!mgr.vfsready && !mgr.sbxready))

                if !mgr.vfsready && !mgr.sbxready {
                    Text(L("VFS or sandbox escape must be initialized to write the prefs plist."))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }.laraCardRow()

            if !status.isEmpty {
                Section {
                    Text(status)
                        .font(.footnote)
                        .textSelection(.enabled)
                }.laraCardRow()
            }

            if !probes.isEmpty {
                Section(header: HeaderLabel(text: "Hook Point Probe", icon: "list.bullet.rectangle")) {
                    ForEach(probes) { probe in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: probe.methodFound ? "checkmark.circle.fill" :
                                    (probe.classFound ? "minus.circle" : "xmark.circle"))
                                .foregroundColor(probe.methodFound ? .green : (probe.classFound ? .orange : .red))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(probe.label)
                                    .font(.system(.caption, design: .monospaced))
                                Text(probe.methodFound ? "IMP \(probe.imp)" :
                                        (probe.classFound ? "method not found" : "class not found"))
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }.laraCardRow()
            }

            if !log.isEmpty {
                Section(header: HeaderLabel(text: "Log", icon: "doc.text.magnifyingglass")) {
                    Text(log)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                }.laraCardRow()
            }
        }
        .navigationTitle("SpringBoard Apply & Hooks")
        .onAppear {
            hookInstalled = mgr.rcready ? CylinderSpringBoardBridge.visibilityInstalled : false
            refreshLiveState()
        }
        .onChange(of: runner.step) { step in
            guard !step.busy, step != .idle else { return }
            hookInstalled = mgr.rcready ? CylinderSpringBoardBridge.visibilityInstalled : false
            for line in runner.details.reversed() { appendLog("  \(line)") }
        }
    }

    /// Asks SpringBoard whether Cylinder Live is installed (a few remote calls).
    private func refreshLiveState() {
        guard mgr.rcready, !mgr.sceneTransitioning, let proc = mgr.sbProc, !running, !runner.step.busy else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let installed = Self.withSession(proc, { CylinderSpringBoardBridge.liveInstalled }) else { return }
            DispatchQueue.main.async { runner.installed = installed }
        }
    }

    private func removeLive() {
        runInSession(name: "Remove from Home Screen") {
            let (code, msg) = CylinderSpringBoardBridge.removeLive()
            return (code == 1 || code == 2, msg)
        } completion: { ok, _ in
            if ok { runner.installed = false }
        }
    }

    private func appendLog(_ line: String) {
        let stamp = Self.formatter.string(from: Date())
        log = "[\(stamp)] \(line)\n" + log
        if log.count > 16000 { log = String(log.prefix(16000)) }
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    /// Holds the RemoteCall session open for the whole of `work`, so leaving
    /// the app waits for it instead of cutting it off part-way.
    private static func withSession<T>(_ proc: RemoteCall, _ work: () -> T) -> T? {
        guard ch_remote_begin_operation() else { return nil }
        defer { ch_remote_end_operation() }
        guard !proc.isBroken else { return nil }
        ch_remote_set_session(proc)
        return work()
    }

    private func runInSession(name: String,
                              work: @escaping () -> (Bool, String),
                              completion: @escaping (Bool, String) -> Void) {
        guard mgr.rcready, !mgr.sceneTransitioning, let proc = mgr.sbProc, !proc.isBroken else {
            Alertinator.shared.alert(title: L("RemoteCall Not Ready"),
                                     body: L("Initialize RemoteCall on SpringBoard first (Applying tab)."))
            return
        }
        running = true
        status = "\(name)…"
        mgr.logmsg("(cyl) \(name)...")
        DispatchQueue.global(qos: .userInitiated).async {
            // Keeps every RemoteCall line if SpringBoard or the phone goes down.
            globallogger.setcrashsafe(true)
            let (ok, msg) = Self.withSession(proc, work) ?? (false, "RemoteCall is shutting down or broken; try again.")
            globallogger.setcrashsafe(false)
            DispatchQueue.main.async {
                running = false
                status = msg
                appendLog("\(name): \(ok ? "OK" : "FAIL") — \(msg)")
                mgr.logmsg("(cyl) \(name) -> \(ok ? "ok" : "failed"): \(msg)")
                completion(ok, msg)
            }
        }
    }

    private func probeHooks() {
        var result: [CylinderHookProbe] = []
        runInSession(name: "Probe Hook Points") {
            result = CylinderSpringBoardBridge.probe()
            if result.isEmpty { return (false, "Probe failed or returned no rows.") }
            let found = result.filter { $0.methodFound }.count
            return (true, "Probe complete: \(found)/\(result.count) hook points resolved.")
        } completion: { ok, msg in
            probes = result
            let found = result.filter { $0.methodFound }.count
            let missing = result.count - found
            probeSummary = ok ? "\(found) methods found, \(missing) missing on this SpringBoard." : msg
        }
    }

    private func installVisibilityHook() {
        runInSession(name: "Install Visibility Hook") {
            let (code, msg) = CylinderSpringBoardBridge.installVisibilityHook()
            return (code == 1 || code == 2, msg)
        } completion: { _, _ in
            hookInstalled = CylinderSpringBoardBridge.visibilityInstalled
        }
    }

    private func restoreVisibilityHook() {
        runInSession(name: "Restore Visibility Hook") {
            let (code, msg) = CylinderSpringBoardBridge.restoreVisibilityHook()
            return (code == 1 || code == 2, msg)
        } completion: { _, _ in
            hookInstalled = CylinderSpringBoardBridge.visibilityInstalled
        }
    }

    private func exportPrefsPlist() {
        guard let data = prefs.springBoardPlistData() else {
            status = "Could not serialize Cylinder prefs plist."
            return
        }
        running = true
        status = "Writing \(prefsTarget)…"
        let target = prefsTarget
        DispatchQueue.global(qos: .userInitiated).async {
            let result = mgr.lara_overwritefile(target: target, data: data)
            DispatchQueue.main.async {
                running = false
                status = result.ok ? "Wrote \(target) (\(data.count) bytes)."
                                   : "Write failed: \(result.message)"
                appendLog("Write prefs plist: \(result.ok ? "OK" : "FAIL") — \(result.message)")
                mgr.logmsg("(cyl) Write prefs plist -> \(result.ok ? "ok" : "failed")")
            }
        }
    }
}
