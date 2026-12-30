import Combine
import SwiftUI

struct DiagReportsView: View {
    @ObservedObject private var mgr = laramgr.shared
    @State private var working = false
    @State private var status: String?

    var body: some View {
        List {
            Section("Status") {
                Text(mgr.sbxready
                     ? "Ready. Diagnostic Reports cleanup uses the active sandbox escape."
                     : "Run the exploit and escape the sandbox first.")
                    .foregroundColor(.secondary)
                if let status, !status.isEmpty {
                    Text(status)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }

            Section {
                Button {
                    clear()
                } label: {
                    if working {
                        HStack {
                            Text("Clearing…")
                            Spacer()
                            ProgressView()
                        }
                    } else {
                        Text("Clear Diagnostic Reports")
                    }
                }
                .disabled(working || !mgr.sbxready)
            } footer: {
                Text("Empties the system CrashReporter, DiagnosticReports, Analytics, RTCReporting and analytics database logs. The folders themselves are kept and their ownership and modes are restored.")
            }
        }
        .navigationTitle("Diagnostic Reports")
    }

    private func clear() {
        guard !working else { return }
        working = true
        status = nil
        DispatchQueue.global(qos: .userInitiated).async {
            var removed: UInt64 = 0
            var failed: UInt64 = 0
            let ok = diagnostic_reports_clear(&removed, &failed)
            DispatchQueue.main.async {
                working = false
                if ok {
                    status = "Removed \(removed) item\(removed == 1 ? "" : "s")."
                } else {
                    status = "Cleanup failed (removed \(removed), failed \(failed)). Check logs."
                }
            }
        }
    }
}

final class ANEProgressModel: ObservableObject {
    @Published var phase: String = ""
    @Published var fraction: Double = -1
    @Published var doneBytes: UInt64 = 0
    @Published var totalBytes: UInt64 = 0
    @Published var doneItems: UInt64 = 0
    @Published var totalItems: UInt64 = 0
}

struct ANECacheView: View {
    @ObservedObject private var mgr = laramgr.shared
    @State private var stats = ane_cache_stats_t()
    @State private var scanning = false
    @State private var cleaning = false
    @State private var status: String?
    @State private var showCleanConfirm = false
    @StateObject private var progress = ANEProgressModel()

    private var ready: Bool {
        mgr.dsready && mgr.sbxready &&
        !mgr.dsrunning && !mgr.rcrunning && !mgr.vfsrunning && !mgr.sbxrunning &&
        !mgr.appInBackground && !mgr.sceneTransitioning &&
        !mgr.lifecycleTeardownInFlight
    }

    private var cleanableBytes: UInt64 {
        stats.lara_clone_bytes + stats.lara_asset_bytes + stats.container_bytes
    }

    private var cleanableItems: UInt64 {
        stats.lara_clone_files + stats.lara_clone_entries +
        stats.lara_asset_files + stats.lara_asset_entries +
        stats.container_files
    }

    var body: some View {
        List {
            Section("Status") {
                Text(ready
                     ? "Ready. Uses kernel R/W + sandbox escape to inspect aned's protected cache."
                     : "Run the exploit, initialize VFS/System, and finish the sandbox escape first.")
                    .foregroundColor(.secondary)
                if let status, !status.isEmpty {
                    Text(status)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                if scanning || cleaning {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(progress.phase.isEmpty
                                 ? (scanning ? "Scanning ANE cache" : "Cleaning lara ANE cache")
                                 : progress.phase)
                                .font(.footnote)
                            Spacer()
                            if progress.fraction >= 0 {
                                Text("\(Int((min(max(progress.fraction, 0), 1) * 100).rounded()))%")
                                    .font(.footnote.monospacedDigit())
                                    .foregroundColor(.secondary)
                            }
                        }
                        if progress.fraction >= 0 {
                            ProgressView(value: min(max(progress.fraction, 0), 1))
                        } else {
                            ProgressView()
                        }
                        HStack {
                            Text(cyFormatBytes(progress.doneBytes) +
                                 (progress.totalBytes > 0 ? " / \(cyFormatBytes(progress.totalBytes))" : ""))
                            Spacer()
                            Text(fmtCount(progress.doneItems) +
                                 (progress.totalItems > 0 ? " / \(fmtCount(progress.totalItems))" : " items"))
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }.laraCardRow()

            Section(header: HeaderLabel(text: "Storage", icon: "internaldrive")) {
                statRow(title: "ANE DataVault total",
                        value: stats.ane_vfs_available != 0
                            ? cyFormatBytes(stats.ane_total_bytes)
                            : "Unavailable",
                        detail: stats.ane_vfs_available != 0
                            ? "\(stats.ane_total_files) files\(stats.ane_scan_complete == 0 ? " · scan limited" : "")"
                            : "Kernel R/W / VFS naming cache unavailable")
                statRow(title: "Lara ANE clones (cleanable)",
                        value: cyFormatBytes(stats.lara_clone_bytes),
                        detail: "\(stats.lara_clone_entries) clone package\(stats.lara_clone_entries == 1 ? "" : "s")")
                statRow(title: "Lara ANE model cache (cleanable)",
                        value: cyFormatBytes(stats.lara_asset_bytes),
                        detail: "\(stats.lara_asset_entries) com.roooot.lara* cache dir\(stats.lara_asset_entries == 1 ? "" : "s")")
                statRow(title: "Other ANE clones (kept)",
                        value: cyFormatBytes(stats.other_clone_bytes),
                        detail: "Not touched by cleanup")
                statRow(title: "App container leftovers",
                        value: cyFormatBytes(stats.container_bytes),
                        detail: "\(stats.container_files) file\(stats.container_files == 1 ? "" : "s") in krw_tmp / krw_leak / krw-models")
            }.laraCardRow()

            Section {
                Button {
                    scan()
                } label: {
                    HStack {
                        Label("Scan ANE Cache", systemImage: "magnifyingglass")
                        Spacer()
                        if scanning { ProgressView() }
                    }
                }
                .disabled(scanning || cleaning || !ready)

                Button(role: .destructive) {
                    showCleanConfirm = true
                } label: {
                    HStack {
                        Label("Clean Lara ANE Cache", systemImage: "trash")
                        Spacer()
                        if cleaning { ProgressView() }
                    }
                }
                .disabled(scanning || cleaning || !ready)
            } header: {
                HeaderLabel(text: "Actions", icon: "wrench.and.screwdriver")
            } footer: {
                Text("Cleanup removes only lara-created ANE clone packages (lara-* and legacy NNNN-kr/krb/kw/krw/zero/max/exact/read-UUID .anepackage inside aned's clones folder), lara-owned ModelAssetsCache directories (com.roooot.lara*) and app-container krw_tmp, krw_leak, debug_leak_* and krw-models leftovers. System/Apple ANE models and other apps' entries are never touched. Existing purgeable cache may also be reclaimed by iOS after the device idles on charger + Wi-Fi + locked screen.")
            }.laraCardRow()
        }
        .navigationTitle("ANE Cache")
        .task {
            if ready { scan() }
        }
        .alert("Clean Lara ANE Cache?", isPresented: $showCleanConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Clean", role: .destructive) { clean() }
        } message: {
            Text("This deletes only lara-owned ANE clone packages, lara ModelAssetsCache directories and app-container work files. System ANE models are kept. Continue?")
        }
    }

    @ViewBuilder
    private func statRow(title: String, value: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Text(value)
                .font(.system(.body, design: .monospaced))
                .foregroundColor(.secondary)
        }
    }

    private func fmtCount(_ v: UInt64) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }

    private func resetProgress(phase: String) {
        progress.phase = phase
        progress.fraction = 0
        progress.doneBytes = 0
        progress.totalBytes = 0
        progress.doneItems = 0
        progress.totalItems = 0
    }

    private func applyProgress(_ phase: UnsafePointer<CChar>?,
                               _ fraction: Double,
                               _ doneBytes: UInt64, _ totalBytes: UInt64,
                               _ doneItems: UInt64, _ totalItems: UInt64) {
        let p = phase.map { String(cString: $0) } ?? ""
        DispatchQueue.main.async { [progress] in
            progress.phase = p
            progress.fraction = fraction
            progress.doneBytes = doneBytes
            progress.totalBytes = totalBytes
            progress.doneItems = doneItems
            progress.totalItems = totalItems
        }
    }

    private func scan() {
        guard ready, !scanning, !cleaning else { return }
        scanning = true
        status = "Scanning…"
        resetProgress(phase: "Indexing ANE cache")
        ane_cache_clear_cancel()
        mgr.runANEExclusive {
            var out = ane_cache_stats_t()
            _ = ane_cache_scan_progress(&out) { phase, fraction, doneBytes, totalBytes, doneItems, totalItems in
                applyProgress(phase, fraction, doneBytes, totalBytes, doneItems, totalItems)
            }
            DispatchQueue.main.async {
                stats = out
                scanning = false
                progress.fraction = 1.0
                if out.ane_vfs_available == 0 {
                    status = mgr.dsready
                        ? "Scanned app container only; ANE DataVault requires active kernel R/W."
                        : "Scanned app container only; run exploit for ANE DataVault."
                } else if out.ane_scan_complete == 0 {
                    status = "Scan cancelled or incomplete — see log."
                } else {
                    status = "Scan complete."
                }
            }
        }
    }

    private func clean() {
        guard ready, !cleaning else { return }
        cleaning = true
        status = "Cleaning lara ANE cache…"
        let totalBytes = cleanableBytes
        let totalItems = cleanableItems
        resetProgress(phase: "Cleaning lara ANE cache")
        progress.totalBytes = totalBytes
        progress.totalItems = totalItems
        ane_cache_clear_cancel()
        mgr.runANEExclusive {
            var out = ane_cache_stats_t()
            let rc = ane_cache_clean_progress(&out, totalBytes, totalItems) { phase, fraction, doneBytes, tBytes, doneItems, tItems in
                applyProgress(phase, fraction, doneBytes, tBytes, doneItems, tItems)
            }
            DispatchQueue.main.async {
                if rc == 0 && out.failed_items == 0 {
                    let old = stats
                    var updated = old
                    let vaultBytes = old.lara_clone_bytes + old.lara_asset_bytes
                    let vaultFiles = old.lara_clone_files + old.lara_asset_files
                    updated.ane_total_bytes = old.ane_total_bytes > vaultBytes
                        ? old.ane_total_bytes - vaultBytes : 0
                    updated.ane_total_files = old.ane_total_files > vaultFiles
                        ? old.ane_total_files - vaultFiles : 0
                    updated.lara_clone_bytes = 0
                    updated.lara_clone_files = 0
                    updated.lara_clone_entries = 0
                    updated.lara_asset_bytes = 0
                    updated.lara_asset_files = 0
                    updated.lara_asset_entries = 0
                    updated.container_bytes = 0
                    updated.container_files = 0
                    updated.cleaned_bytes = out.cleaned_bytes
                    updated.cleaned_items = out.cleaned_items
                    stats = updated
                } else if rc == 0 {
                    var updated = stats
                    updated.container_bytes = 0
                    updated.container_files = 0
                    stats = updated
                }
                cleaning = false
                progress.fraction = 1.0
                if rc != 0 {
                    status = "Cleanup failed: kernel R/W or VFS not ready."
                } else if out.failed_items > 0 {
                    status = "Clean finished with \(out.failed_items) failed item\(out.failed_items == 1 ? "" : "s") — see log."
                } else {
                    status = "Cleaned \(cyFormatBytes(out.cleaned_bytes)) (\(out.cleaned_items) items). Press Scan to recount."
                }
            }
        }
    }
}