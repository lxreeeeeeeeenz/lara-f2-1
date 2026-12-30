//
//  SavedTweaksView.swift
//  lara
//
//  Two-phase respring-aware Re-apply, Panic Guard, Pause Live Tweaks,
//  Backup Manager, JSON Profile Export/Import & one-tap Reset All.
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Home Tab Section

struct SavedTweaksSection: View {
    @ObservedObject var mgr: laramgr
    @ObservedObject private var store = TweakProfileStore.shared

    @State private var confirmReset = false
    @State private var summary: TweakBatchSummary?
    @State private var showSummary = false
    @State private var preparing = false
    @State private var setupStatus = ""

    private var canRunPhase1: Bool { mgr.vfsready || mgr.sbxready }
    private var canRunPhase2: Bool { mgr.rcready || mgr.dsready }

    var body: some View {
        let p1Count = store.reapplyPhase1Items.count
        let p2Count = store.phase2Items.count
        let twoPhase = store.needsTwoPhaseFlow

        Section {
            if preparing {
                HStack(spacing: 10) {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Preparing runtime…"))
                            .font(.subheadline.weight(.semibold))
                        if !setupStatus.isEmpty {
                            Text(setupStatus).font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            if let interrupted = store.interruptedTweakName {
                VStack(alignment: .leading, spacing: 6) {
                    Label(LF("Panic Guard: interrupted during %@", interrupted),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(.orange)
                    HStack(spacing: 12) {
                        Button(L("Skip & Disable"), role: .destructive) {
                            store.disableInterruptedTweak()
                        }
                        .font(.caption.weight(.semibold))
                        Button(L("Dismiss")) {
                            store.dismissInterruptedWarning()
                        }
                        .font(.caption)
                    }
                }
                .padding(.vertical, 2)
            }

            NavigationLink {
                SavedTweaksDetailView(mgr: mgr)
            } label: {
                HStack(spacing: 8) {
                    Text(L("Saved Profile"))
                    Spacer()
                    if twoPhase {
                        Text(store.phase1AppliedThisBoot ? L("Step 2/2") : L("Step 1/2"))
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                    Text(store.activeCount > 0 ? LF("%d active", store.activeCount) : L("No saved tweaks"))
                        .font(.caption)
                        .foregroundColor(store.activeCount > 0 ? .accentColor : .secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            (store.activeCount > 0 ? Color.accentColor.opacity(0.14) : Color(.secondarySystemFill)),
                            in: Capsule()
                        )
                }
            }

            if store.isRunning {
                batchProgressView(store: store)
            } else {
                if let next = store.nextRecommendedPhase {
                    if next == .preRespring {
                        Button {
                            runPhase(.preRespring)
                        } label: {
                            Label(
                                twoPhase
                                    ? LF("Step 1/2: Apply Files & Fonts (%d)", p1Count)
                                    : LF("Re-apply System Tweaks (%d)", p1Count),
                                systemImage: "arrow.clockwise.circle.fill"
                            )
                            .fontWeight(.semibold)
                        }
                        .disabled(preparing || store.isRunning)
                    } else {
                        Button {
                            runPhase(.live)
                        } label: {
                            Label(
                                twoPhase
                                    ? LF("Step 2/2: Apply Live / RC (%d)", p2Count)
                                    : LF("Re-apply Live Tweaks (%d)", p2Count),
                                systemImage: "sparkles"
                            )
                            .fontWeight(.semibold)
                        }
                        .disabled(preparing || store.isRunning)
                    }
                } else if store.activeCount > 0 {
                    Label(L("Saved tweaks are active"), systemImage: "checkmark.circle")
                        .font(.subheadline)
                        .foregroundColor(.green)
                } else {
                    Label(L("No saved tweaks to re-apply"), systemImage: "bookmark.slash")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                Button(role: .destructive) {
                    confirmReset = true
                } label: {
                    Label(L("Reset All to Default"), systemImage: "arrow.uturn.backward.circle.fill")
                }
                .disabled(!store.hasAnyBackupOrTrackedChange)
            }
        } header: {
            HeaderLabel(text: "Saved Tweaks", icon: "bookmark.circle.fill")
        } footer: {
            if twoPhase && !store.phase1AppliedThisBoot {
                Text(L("Apply files & fonts first, then respring so iOS loads them. After respring, come back for Step 2 (live RemoteCall effects)."))
            } else if twoPhase && store.phase1AppliedThisBoot {
                Text(L("Step 1 already applied this boot. Ready to apply live RemoteCall tweaks (no respring needed)."))
            } else {
                Text(L("Selected tweaks are saved automatically for one-tap restore after a reboot or kernel panic."))
            }
        }.laraCardRow()
        .alert(L("Reset all tweaks to default?"), isPresented: $confirmReset) {
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Reset All"), role: .destructive) {
                store.resetAllToDefault(mgr: mgr) { result in
                    summary = result
                    showSummary = true
                }
            }
        } message: {
            Text(L("This reverts active SpringBoard effects, VFS/font/color overwrites, and backed-up system preferences to stock defaults, then clears your saved tweak profile."))
        }
        .alert(alertTitle, isPresented: $showSummary) {
            if let s = summary, s.needsRespring {
                Button(L("Respring")) { mgr.respring() }
                Button(L("Later"), role: .cancel) {}
            } else {
                Button(L("OK"), role: .cancel) {}
            }
        } message: {
            Text(summaryMessage(summary: summary, store: store))
        }
    }

    private var alertTitle: String {
        if store.lastRunWasReset { return L("Reset Complete") }
        if store.lastRunWasPause { return L("Live Tweaks Paused") }
        if let s = summary, s.completedPhase == .preRespring, s.hasPendingLivePhase {
            return L("Step 1 Complete — Respring Now")
        }
        if let s = summary, s.completedPhase == .live {
            return L("All Tweaks Restored")
        }
        return L("Re-apply Complete")
    }

    private func runPhase(_ phase: ReapplyPhase) {
        guard !preparing, !store.isRunning else { return }
        preparing = true
        setupStatus = ""
        store.reapplyWithRuntimeSetup(phase: phase, mgr: mgr, status: { status in
            setupStatus = status
        }, completion: { result in
            preparing = false
            setupStatus = ""
            summary = result
            showSummary = true
        })
    }
}

// MARK: - Full Detail Screen

struct SavedTweaksDetailView: View {
    @ObservedObject var mgr: laramgr
    @ObservedObject private var store = TweakProfileStore.shared

    @State private var confirmReset = false
    @State private var summary: TweakBatchSummary?
    @State private var showSummary = false
    @State private var showImporter = false
    @State private var profileMessage: String?
    @State private var exportURL: URL?
    @State private var preparing = false
    @State private var setupStatus = ""

    private var canRunPhase1: Bool { mgr.vfsready || mgr.sbxready }
    private var canRunPhase2: Bool { mgr.rcready || mgr.dsready }

    var body: some View {
        let volatileP1 = store.volatilePhase1Items
        let persistedP1 = store.persistentPhase1Items
        let p1 = store.reapplyPhase1Items
        let p2 = store.phase2Items
        let backupCount = store.savedBackupCount

        List {
            if let interrupted = store.interruptedTweakName {
                Section(header: HeaderLabel(text: "Panic Guard", icon: "exclamationmark.triangle.fill")) {
                    Text(LF("Last re-apply was interrupted during \"%@\". Skip it if it triggered a panic or respring loop.", interrupted))
                        .font(.footnote)
                        .foregroundColor(.orange)
                    Button(role: .destructive) {
                        store.disableInterruptedTweak()
                    } label: {
                        Label(LF("Disable %@", interrupted), systemImage: "nosign")
                    }
                    Button(L("Dismiss Warning")) {
                        store.dismissInterruptedWarning()
                    }
                }.laraCardRow()
            }

            Section {
                if preparing {
                    HStack(spacing: 10) {
                        ProgressView()
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Preparing runtime…")).font(.subheadline.weight(.semibold))
                            if !setupStatus.isEmpty {
                                Text(setupStatus).font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                }
                if store.isRunning {
                    batchProgressView(store: store)
                } else {
                    if !p1.isEmpty {
                        Button {
                            autoRun(.preRespring)
                        } label: {
                            HStack {
                                Label(LF("Phase 1: Files & Fonts (%d)", p1.count), systemImage: "1.circle.fill")
                                    .fontWeight(.semibold)
                                Spacer()
                                if !volatileP1.isEmpty && store.phase1AppliedThisBoot {
                                    Text(L("Done this boot"))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundColor(.green)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.green.opacity(0.14), in: Capsule())
                                }
                            }
                        }
                        .disabled(preparing || store.isRunning)

                        Button {
                            mgr.respring()
                        } label: {
                            Label(L("Respring Before Phase 2"), systemImage: "arrow.triangle.2.circlepath")
                        }
                    }

                    if !p2.isEmpty {
                        Button {
                            autoRun(.live)
                        } label: {
                            Label(LF("Phase 2: Live / RemoteCall (%d)", p2.count), systemImage: "2.circle.fill")
                                .fontWeight(.semibold)
                        }
                        .disabled(preparing || store.isRunning)

                        Button {
                            store.pauseLiveTweaks(mgr: mgr) { result in
                                summary = result
                                showSummary = true
                            }
                        } label: {
                            Label(L("Pause Live Tweaks (Keep Profile)"), systemImage: "pause.circle")
                        }
                        .disabled(!mgr.rcready)
                    }

                    Button(role: .destructive) {
                        confirmReset = true
                    } label: {
                        Label(L("Reset All to Default"), systemImage: "arrow.uturn.backward.circle.fill")
                    }
                    .disabled(!store.hasAnyBackupOrTrackedChange)
                }
            } header: {
                HeaderLabel(text: "Restore Pipeline", icon: "bolt.circle")
            } footer: {
                statusReadinessFooter
            }.laraCardRow()

            if p1.isEmpty && p2.isEmpty && persistedP1.isEmpty {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "bookmark.slash")
                            .font(.title2)
                            .foregroundColor(.secondary)
                        Text(L("No saved tweaks yet"))
                            .font(.headline)
                        Text(L("Enable tweaks anywhere in the app and they will appear here for two-phase restore after a reboot or panic."))
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }.laraCardRow()
            } else {
                if !volatileP1.isEmpty {
                    Section {
                        ForEach(volatileP1) { item in
                            savedItemRow(item)
                        }
                    } header: {
                        HeaderLabel(text: "Phase 1 · Files & System (Respring)", icon: "1.circle")
                    } footer: {
                        Text(L("Apply these first, then respring so iOS loads the modified files and preferences."))
                    }.laraCardRow()
                }

                if !persistedP1.isEmpty {
                    Section {
                        ForEach(persistedP1) { item in
                            savedItemRow(item)
                        }
                    } header: {
                        HeaderLabel(text: "Persisted · Survives Reboot", icon: "checkmark.seal")
                    } footer: {
                        Text(L("Applied once and kept across reboots; Reset All reverts these. No respring is needed on every boot."))
                    }.laraCardRow()
                }

                if !p2.isEmpty {
                    Section {
                        ForEach(p2) { item in
                            savedItemRow(item)
                        }
                    } header: {
                        HeaderLabel(text: "Phase 2 · Live / RemoteCall", icon: "2.circle")
                    } footer: {
                        Text(L("Apply after respring. A respring clears these in-memory SpringBoard effects."))
                    }.laraCardRow()
                }
            }

            Section {
                NavigationLink {
                    BackupManagerView(mgr: mgr)
                } label: {
                    HStack {
                        Label(L("System Backups"), systemImage: "externaldrive.badge.checkmark")
                        Spacer()
                        Text(LF("%d saved", backupCount))
                            .font(.caption)
                            .foregroundColor(backupCount > 0 ? .green : .secondary)
                    }
                }
            } header: {
                HeaderLabel(text: "Backups", icon: "externaldrive.fill")
            } footer: {
                Text(L("Inspect, create clean snapshots, or restore individual original system backups."))
            }.laraCardRow()

            Section {
                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label(L("Share Exported Profile (.json)"), systemImage: "square.and.arrow.up")
                    }
                } else {
                    Button {
                        exportURL = store.exportProfileFile()
                        if exportURL == nil {
                            profileMessage = L("Could not export profile.")
                        }
                    } label: {
                        Label(L("Prepare Profile Export (.json)"), systemImage: "square.and.arrow.up")
                    }
                }

                Button {
                    showImporter = true
                } label: {
                    Label(L("Import Profile (.json)"), systemImage: "square.and.arrow.down")
                }
            } header: {
                HeaderLabel(text: "Profile File", icon: "doc.badge.gearshape")
            } footer: {
                Text(L("Keep a JSON copy in Files or iCloud so your tweak selections survive app reinstalls or re-signing."))
            }.laraCardRow()

            if !store.lastResults.isEmpty {
                Section(header: HeaderLabel(text: "Last Run Results", icon: "list.bullet.clipboard")) {
                    ForEach(store.lastResults) { res in
                        HStack(spacing: 10) {
                            Image(systemName: iconName(for: res.status))
                                .foregroundColor(iconColor(for: res.status))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L(res.name))
                                    .font(.subheadline)
                                Text(res.detail)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Text(L(res.status.rawValue.capitalized))
                                .font(.caption2)
                                .foregroundColor(iconColor(for: res.status))
                        }
                    }
                }.laraCardRow()
            }
        }
        .laraScreen()
        .navigationTitle(L("Saved Tweaks"))
        .onAppear {
            exportURL = store.exportProfileFile()
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                switch store.importProfile(from: url) {
                case .success(let count):
                    exportURL = store.exportProfileFile()
                    profileMessage = LF("Imported profile (%d active tweak group(s)). Run Phase 1, respring, then Phase 2.", count)
                case .failure(let error):
                    profileMessage = LF("Import failed: %@", error.localizedDescription)
                }
            case .failure(let error):
                profileMessage = error.localizedDescription
            }
        }
        .alert(L("Profile"), isPresented: Binding(get: { profileMessage != nil }, set: { if !$0 { profileMessage = nil } })) {
            Button(L("OK")) { profileMessage = nil }
        } message: {
            Text(profileMessage ?? "")
        }
        .alert(L("Reset all tweaks to default?"), isPresented: $confirmReset) {
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Reset All"), role: .destructive) {
                store.resetAllToDefault(mgr: mgr) { result in
                    summary = result
                    showSummary = true
                }
            }
        } message: {
            Text(L("This reverts active SpringBoard effects, VFS/font/color overwrites, and backed-up system preferences to stock defaults, then clears your saved tweak profile."))
        }
        .alert(detailAlertTitle, isPresented: $showSummary) {
            if let s = summary, s.needsRespring {
                Button(L("Respring")) { mgr.respring() }
                Button(L("Later"), role: .cancel) {}
            } else {
                Button(L("OK"), role: .cancel) {}
            }
        } message: {
            Text(summaryMessage(summary: summary, store: store))
        }
    }

    private var detailAlertTitle: String {
        if store.lastRunWasReset { return L("Reset Complete") }
        if store.lastRunWasPause { return L("Live Tweaks Paused") }
        if let s = summary, s.completedPhase == .preRespring, s.hasPendingLivePhase {
            return L("Phase 1 Complete — Respring Now")
        }
        return L("Re-apply Complete")
    }

    private func savedItemRow(_ item: SavedTweakItem) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(L(item.title))
                    .font(.body)
                Text(L(item.subtitle))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            tierBadge(for: item.tier)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                item.forget()
            } label: {
                Label(L("Forget"), systemImage: "trash")
            }
        }
    }

    private var statusReadinessFooter: some View {
        HStack(spacing: 12) {
            readinessDot("VFS", ready: mgr.vfsready)
            readinessDot("SBX", ready: mgr.sbxready)
            readinessDot("RC", ready: mgr.rcready)
        }
    }

    private func readinessDot(_ label: String, ready: Bool) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(ready ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: 7, height: 7)
            Text("\(label): \(L(ready ? "Ready" : "Off"))")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private func tierBadge(for tier: TweakTier) -> some View {
        let ready: Bool = {
            switch tier {
            case .springBoard: return mgr.rcready || mgr.dsready
            case .vfs: return mgr.vfsready
            case .system: return mgr.sbxready || mgr.vfsready
            }
        }()
        Circle()
            .fill(ready ? Color.green : Color.orange.opacity(0.7))
            .frame(width: 8, height: 8)
            .accessibilityLabel(Text(L(ready ? "Ready" : "Needs setup")))
    }

    private func iconName(for status: TweakBatchResult.Status) -> String {
        switch status {
        case .applied, .restored: return "checkmark.circle.fill"
        case .skipped: return "minus.circle.fill"
        case .failed: return "xmark.circle.fill"
        }
    }

    private func iconColor(for status: TweakBatchResult.Status) -> Color {
        switch status {
        case .applied, .restored: return .green
        case .skipped: return .orange
        case .failed: return .red
        }
    }
    private func autoRun(_ phase: ReapplyPhase) {
        guard !preparing, !store.isRunning else { return }
        preparing = true
        setupStatus = ""
        store.reapplyWithRuntimeSetup(phase: phase, mgr: mgr, status: { status in
            setupStatus = status
        }, completion: { result in
            preparing = false
            setupStatus = ""
            summary = result
            showSummary = true
        })
    }

}

// MARK: - Backup Manager View

struct BackupManagerView: View {
    @ObservedObject var mgr: laramgr
    @ObservedObject private var store = TweakProfileStore.shared

    @State private var entries: [BackupEntry] = []
    @State private var working = false
    @State private var confirmKind: BackupKind?
    @State private var alertTitle = ""
    @State private var alertBody = ""
    @State private var alertRespring = false
    @State private var showAlert = false

    private static let formatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        List {
            Section {
                Button {
                    snapshotBackups()
                } label: {
                    HStack {
                        Label(L("Create Missing Clean Backups"), systemImage: "plus.circle.fill")
                        Spacer()
                        if working { ProgressView() }
                    }
                }
                .disabled(working || (!mgr.vfsready && !mgr.sbxready))
            } header: {
                HeaderLabel(text: "Snapshot", icon: "shield.checkered")
            } footer: {
                Text(L("Only captures backups that do not already exist. Existing original clean backups are never overwritten."))
            }.laraCardRow()

            Section(header: HeaderLabel(text: "Original Backups", icon: "externaldrive.fill")) {
                ForEach(entries) { entry in
                    HStack(spacing: 12) {
                        Image(systemName: entry.exists ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundColor(entry.exists ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L(entry.title))
                                .font(.subheadline)
                            if entry.exists {
                                let sizeStr = Self.formatter.string(fromByteCount: entry.byteSize)
                                let dateStr = entry.modifiedAt.map { Self.dateFormatter.string(from: $0) } ?? ""
                                Text("\(entry.fileCount) file(s) · \(sizeStr)\(dateStr.isEmpty ? "" : " · \(dateStr)")")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            } else {
                                Text(L("No backup yet"))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        if entry.exists {
                            Button(L("Restore")) {
                                confirmKind = entry.id
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                            .disabled(working || !entry.canRestoreNow)
                        } else {
                            Text(L(entry.requiredCapability))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }.laraCardRow()
        }
        .laraScreen()
        .navigationTitle(L("System Backups"))
        .onAppear { reload() }
        .alert(L("Restore original backup?"), isPresented: Binding(get: { confirmKind != nil }, set: { if !$0 { confirmKind = nil } })) {
            Button(L("Cancel"), role: .cancel) { confirmKind = nil }
            Button(L("Restore"), role: .destructive) {
                if let kind = confirmKind {
                    confirmKind = nil
                    restore(kind)
                }
            }
        } message: {
            if let kind = confirmKind {
                Text(LF("This restores \"%@\" from the saved original backup on disk.", L(kind.title)))
            }
        }
        .alert(alertTitle, isPresented: $showAlert) {
            if alertRespring {
                Button(L("Respring")) { mgr.respring() }
                Button(L("Later"), role: .cancel) {}
            } else {
                Button(L("OK"), role: .cancel) {}
            }
        } message: {
            Text(alertBody)
        }
    }

    private func reload() {
        entries = store.inspectBackups(mgr: mgr)
    }

    private func snapshotBackups() {
        working = true
        store.snapshotMissingBackups(mgr: mgr) { _, message in
            working = false
            reload()
            alertTitle = L("Backups")
            alertBody = message
            alertRespring = false
            showAlert = true
        }
    }

    private func restore(_ kind: BackupKind) {
        working = true
        store.restoreBackup(kind, mgr: mgr) { ok, message, needsRespring, needsReboot in
            working = false
            reload()
            alertTitle = ok ? L("Backup Restored") : L("Restore Failed")
            var body = L(message)
            if needsReboot {
                body += "\n" + L("Reboot to apply.")
            } else if needsRespring {
                body += "\n" + L("Respring to apply.")
            }
            alertBody = body
            alertRespring = needsRespring
            showAlert = true
        }
    }
}

// MARK: - Shared Helpers

@ViewBuilder
private func batchProgressView(store: TweakProfileStore) -> some View {
    VStack(alignment: .leading, spacing: 6) {
        HStack {
            ProgressView()
            Text(store.currentStep.isEmpty ? L("Working…") : L(store.currentStep))
                .font(.subheadline)
                .foregroundColor(.secondary)
            Spacer()
            Text("\(store.completedSteps)/\(store.totalSteps)")
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
        }
        ProgressView(value: Double(store.completedSteps), total: Double(max(store.totalSteps, 1)))
    }
    .padding(.vertical, 2)
}

private func summaryMessage(summary: TweakBatchSummary?, store: TweakProfileStore) -> String {
    guard let s = summary else { return "" }
    var lines: [String] = []
    if store.lastRunWasReset || store.lastRunWasPause {
        lines.append(LF("Restored: %d | Skipped: %d | Failed: %d", s.restoredCount, s.skippedCount, s.failedCount))
    } else {
        lines.append(LF("Applied: %d | Skipped: %d | Failed: %d", s.appliedCount, s.skippedCount, s.failedCount))
    }
    if s.completedPhase == .preRespring && s.hasPendingLivePhase {
        lines.append(L("Respring first so fonts and system files load, then return here and run Step 2 (Live / RemoteCall tweaks)."))
    } else if s.needsReboot {
        lines.append(L("A reboot is recommended for all changes to fully take effect."))
    } else if s.needsRespring {
        lines.append(L("Respring to apply visual changes."))
    }
    return lines.joined(separator: "\n")
}
