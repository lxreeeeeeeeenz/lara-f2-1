//
//  TaskManagerView.swift
//  lara
//
//  Process list with pause/resume, kill and SBX-escape helper.
//

import SwiftUI
import Darwin

struct TaskProcess: Identifiable {
    let id = UUID()
    let pid: Int32
    let uid: UInt32
    let gid: UInt32
    let name: String
    let kaddr: UInt64
    let app: CyanideAppInfo?
}

struct TaskManagerView: View {
    @ObservedObject private var mgr = laramgr.shared

    @State private var processes: [TaskProcess] = []
    @State private var pausedPIDs: Set<Int32> = []
    @State private var query: String = ""
    @State private var showSystem: Bool = false
    @State private var loading: Bool = false
    @State private var status: String?
    @State private var confirmKill: TaskProcess?

    private var filtered: [TaskProcess] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return processes.filter { p in
            if !showSystem && p.app == nil { return false }
            if q.isEmpty { return true }
            return p.name.lowercased().contains(q)
                || String(p.pid).contains(q)
                || (p.app?.name.lowercased().contains(q) ?? false)
                || (p.app?.bundleID.lowercased().contains(q) ?? false)
        }
    }

    var body: some View {
        List {
            Section {
                if !mgr.dsready {
                    Text("Kernel R/W is not ready. Run the exploit first.")
                        .foregroundColor(.secondary)
                }
                HStack {
                    Text("Running processes")
                    Spacer()
                    Text("\(processes.count)")
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                }
                Toggle("Show system processes", isOn: $showSystem)
                TextField("Search name, bundle ID or PID", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    reload()
                } label: {
                    HStack {
                        Label("Refresh", systemImage: "arrow.clockwise")
                        Spacer()
                        if loading { ProgressView() }
                    }
                }
                .disabled(!mgr.dsready || loading)
                if let status, !status.isEmpty {
                    Text(L(status))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } header: {
                HeaderLabel(text: "Task Manager", icon: "list.bullet.rectangle.portrait")
            } footer: {
                Text("Pause/Resume uses SIGSTOP/SIGCONT and Kill uses SIGKILL. If lara's sandbox refuses the signal (EPERM), it is retried through the SpringBoard RemoteCall session. System daemons may still refuse. SBX Escape Helper applies lara's sandbox escape to the selected process.")
            }
            .laraCardRow()

            Section {
                if loading && processes.isEmpty {
                    HStack {
                        Text("Reading process list...")
                        Spacer()
                        ProgressView()
                    }
                } else if filtered.isEmpty {
                    Text(L("No matching processes."))
                        .foregroundColor(.secondary)
                } else {
                    ForEach(filtered) { p in
                        processRow(p)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    confirmKill = p
                                } label: {
                                    Label("Kill", systemImage: "xmark.circle")
                                }
                                Button {
                                    togglePause(p)
                                } label: {
                                    Label(pausedPIDs.contains(p.pid) ? "Resume" : "Pause",
                                          systemImage: pausedPIDs.contains(p.pid) ? "play.fill" : "pause.fill")
                                }
                                .tint(pausedPIDs.contains(p.pid) ? .green : .orange)
                            }
                            .contextMenu {
                                Button {
                                    togglePause(p)
                                } label: {
                                    Label(pausedPIDs.contains(p.pid) ? "Resume" : "Pause",
                                          systemImage: pausedPIDs.contains(p.pid) ? "play.fill" : "pause.fill")
                                }
                                Button {
                                    sbxEscape(p)
                                } label: {
                                    Label("SBX Escape Helper", systemImage: "lock.open")
                                }
                                Button {
                                    UIPasteboard.general.string = String(p.pid)
                                    status = "Copied PID \(p.pid)"
                                } label: {
                                    Label("Copy PID", systemImage: "doc.on.doc")
                                }
                                Divider()
                                Button(role: .destructive) {
                                    confirmKill = p
                                } label: {
                                    Label("Kill Process", systemImage: "xmark.circle")
                                }
                            }
                    }
                }
            } header: {
                HeaderLabel(text: showSystem || !query.isEmpty ? "Processes" : "Apps", icon: "cpu")
            }
            .laraCardRow()
        }
        .navigationTitle("Task Manager")
        .onAppear {
            if processes.isEmpty { reload() }
        }
        .refreshable {
            reload()
        }
        .alert("Kill process?",
               isPresented: Binding(get: { confirmKill != nil }, set: { if !$0 { confirmKill = nil } })) {
            Button("Cancel", role: .cancel) { confirmKill = nil }
            Button("Kill", role: .destructive) {
                if let p = confirmKill { killProcess(p) }
                confirmKill = nil
            }
        } message: {
            if let p = confirmKill {
                Text("Send SIGKILL to \(p.app?.name ?? p.name) (pid \(p.pid))?")
            }
        }
    }

    @ViewBuilder
    private func processRow(_ p: TaskProcess) -> some View {
        HStack(spacing: 12) {
            if let icon = p.app?.icon {
                Image(uiImage: icon)
                    .resizable()
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                Image(systemName: p.app != nil ? "app.fill" : "gearshape.fill")
                    .frame(width: 36, height: 36)
                    .foregroundColor(.secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(p.app?.name ?? p.name)
                        .font(.headline)
                        .lineLimit(1)
                    if pausedPIDs.contains(p.pid) {
                        Text("PAUSED")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.orange)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.15), in: Capsule())
                    }
                }
                Text("\(p.name) · pid \(p.pid)" + (p.app.map { " · \($0.bundleID)" } ?? ""))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Menu {
                Button {
                    togglePause(p)
                } label: {
                    Label(pausedPIDs.contains(p.pid) ? "Resume" : "Pause",
                          systemImage: pausedPIDs.contains(p.pid) ? "play.fill" : "pause.fill")
                }
                Button {
                    sbxEscape(p)
                } label: {
                    Label("SBX Escape Helper", systemImage: "lock.open")
                }
                Button {
                    UIPasteboard.general.string = String(p.pid)
                    status = "Copied PID \(p.pid)"
                } label: {
                    Label("Copy PID", systemImage: "doc.on.doc")
                }
                Divider()
                Button(role: .destructive) {
                    confirmKill = p
                } label: {
                    Label("Kill", systemImage: "xmark.circle")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.borderless)
        }
        .opacity(pausedPIDs.contains(p.pid) ? 0.75 : 1.0)
    }

    // MARK: - Actions

    private func reload() {
        guard mgr.dsready else {
            status = "Kernel R/W is not ready."
            return
        }
        loading = true
        status = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let apps = CyanideAppScanner.scanInstalledApps(includeIcons: true)
            var byExecutable: [String: CyanideAppInfo] = [:]
            for app in apps {
                let exe = app.executable.lowercased()
                if !exe.isEmpty { byExecutable[exe] = app }
            }

            var list: [TaskProcess] = []
            var count: Int32 = 0
            if let raw = proclist(nil, &count), count > 0 {
                defer { free_proclist(raw) }
                for i in 0..<Int(count) {
                    let entry = raw[i]
                    let name = withUnsafePointer(to: entry.name) { ptr in
                        ptr.withMemoryRebound(to: CChar.self, capacity: 32) { String(cString: $0) }
                    }
                    guard !name.isEmpty else { continue }
                    let app = byExecutable[name.lowercased()]
                    list.append(TaskProcess(pid: Int32(entry.pid),
                                            uid: entry.uid,
                                            gid: entry.gid,
                                            name: name,
                                            kaddr: entry.kaddr,
                                            app: app))
                }
            }
            // App processes first, then alphabetical by display name.
            list.sort {
                if ($0.app != nil) != ($1.app != nil) { return $0.app != nil }
                let a = ($0.app?.name ?? $0.name).lowercased()
                let b = ($1.app?.name ?? $1.name).lowercased()
                if a != b { return a < b }
                return $0.pid < $1.pid
            }
            let alive = Set(list.map { $0.pid })
            DispatchQueue.main.async {
                processes = list
                pausedPIDs = pausedPIDs.intersection(alive)
                loading = false
                status = list.isEmpty ? "No processes returned (Kernel R/W ready?)." : nil
            }
        }
    }

    private func togglePause(_ p: TaskProcess) {
        let isPaused = pausedPIDs.contains(p.pid)
        let sig = isPaused ? SIGCONT : SIGSTOP
        let result = sendSignal(p, sig)
        if result.ok {
            if isPaused { pausedPIDs.remove(p.pid) } else { pausedPIDs.insert(p.pid) }
            let msg = "\((isPaused ? "Resumed" : "Paused")) \(p.app?.name ?? p.name) (pid \(p.pid)) via \(result.via)"
            mgr.logmsg("[TaskManager] \(msg)")
            status = msg
        } else {
            let msg = "\((isPaused ? "Resume" : "Pause")) failed for \(p.name) (pid \(p.pid)): \(result.detail)"
            mgr.logmsg("[TaskManager] \(msg)")
            status = msg
        }
    }

    private func killProcess(_ p: TaskProcess) {
        let result = sendSignal(p, SIGKILL)
        if result.ok {
            pausedPIDs.remove(p.pid)
            let msg = "Killed \(p.app?.name ?? p.name) (pid \(p.pid)) via \(result.via)"
            mgr.logmsg("[TaskManager] \(msg)")
            status = msg
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { reload() }
        } else {
            let msg = "Kill failed for \(p.name) (pid \(p.pid)): \(result.detail)"
            mgr.logmsg("[TaskManager] \(msg)")
            status = msg
        }
    }

    /// Sends a POSIX signal locally first; if lara's sandbox refuses (EPERM/EACCES),
    /// retries kill(2) inside SpringBoard over RemoteCall, which is allowed to
    /// signal app processes.
    private func sendSignal(_ p: TaskProcess, _ sig: Int32) -> (ok: Bool, via: String, detail: String) {
        guard p.pid > 1 else {
            return (false, "", "refusing to signal pid \(p.pid)")
        }
        errno = 0
        if kill(p.pid, sig) == 0 {
            return (true, "local", "")
        }
        let localErrno = errno
        let localDetail = "errno \(localErrno) \(String(cString: strerror(localErrno)))"

        guard mgr.rcready, mgr.sbProc != nil else {
            return (false, "", "\(localDetail) (RemoteCall not ready for SpringBoard fallback)")
        }
        let rcResult = mgr.rccall(name: "kill",
                                  args: [UInt64(p.pid), UInt64(sig)],
                                  timeout: 3000)
        if rcResult == 0 {
            return (true, "SpringBoard RemoteCall", "")
        }
        if rcResult == UInt64.max {
            return (false, "", "\(localDetail); SpringBoard kill returned -1")
        }
        return (false, "", "\(localDetail); SpringBoard kill returned \(rcResult)")
    }

    private func sbxEscape(_ p: TaskProcess) {
        guard mgr.dsready else {
            status = "Kernel R/W is not ready."
            return
        }
        let proc = p.name.withCString { procbyname($0) }
        guard proc != 0 else {
            status = "SBX escape: process \(p.name) not found in kernel proc list."
            mgr.logmsg("[TaskManager] SBX escape: proc not found for \(p.name)")
            return
        }
        let err = sbx_escape(proc)
        if err == 0 {
            status = "SBX escape helper applied to \(p.name)."
            mgr.logmsg("[TaskManager] SBX escape helper -> \(p.name) ok")
        } else {
            status = "SBX escape helper failed for \(p.name): \(err)"
            mgr.logmsg("[TaskManager] SBX escape helper -> \(p.name) failed err=\(err)")
        }
    }
}
