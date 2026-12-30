//
//  SettingsView.swift
//  lara
//
//  Created by ruter on 29.03.26.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum method: String, CaseIterable {
    case vfs = "VFS"
    case sbx = "SBX"
    case hybrid = "Hybrid"
}

enum fmAppsDisplayMode: String, CaseIterable {
    case UUID = "UUID"
    case bundleID = "Bundle ID"
    case appName = "App Name"
}

enum logsdisplaymode: String, CaseIterable {
    case tabs = "In Tabs"
    case toolbar = "In Toolbar"
    case content = "Directly in ContentView"
}

/// Root of the Settings tab: inherits the animated aurora background and
/// hosts the navigation stack for every pushed screen.
struct SettingsTabView: View {
    @EnvironmentObject private var mgr: laramgr

    var body: some View {
        NavigationStack {
            SettingsView()
        }
        .laraScreen()
    }
}

struct SettingsView: View {
    @EnvironmentObject var mgr: laramgr
    @ObservedObject private var profileStore = TweakProfileStore.shared

    @AppStorage("selectedMethod") private var selectedMethod: method = .hybrid
    @AppStorage("keepAlive") private var keepAlive: Bool = false
    @AppStorage("stashKRW") private var stashKRW: Bool = false
    @AppStorage("keepSpringBoardRemoteCallAliveIOS16") private var keepSpringBoardRemoteCallAliveIOS16: Bool = false

    @State private var showkcachetips: Bool = false
    @State private var stashingKRWNow: Bool = false
    @State private var refreshingProfile: Bool = false

    @AppStorage("logsdisplaymode") private var selectedlogdisplaymode: logsdisplaymode = .toolbar
    @AppStorage("loggerNoBS") private var loggerNoBS: Bool = true

    @AppStorage("showFMInTabs") private var showFMInTabs: Bool = true
    @AppStorage("selectedFMAppsDisplayMode") private var selectedFMAppsDisplayMode: fmAppsDisplayMode = .appName
    @AppStorage("fmRecursiveSearch") private var fmRecursiveSearch: Bool = false

    @AppStorage("rcDockUnlimited") private var rcDockUnlimited: Bool = false
    @AppStorage("appLanguage") private var appLanguage: String = AppLanguage.system.rawValue
    @AppStorage("lara.a18_wired_mb") private var a18WiredMB: Int = 2048
    private var isA18: Bool { String(cString: lara_profile_current_machine()).hasPrefix("iPhone17,") }

    var body: some View {
        List {
            Section {
                AppInfoCell()
                NavigationLink {
                    CreditsView()
                } label: {
                    SettingsHubRow(
                        icon: "heart.text.square.fill",
                        tint: LaraTheme.accent,
                        title: L("Credits"),
                        subtitle: L("Authors, contributors and licenses")
                    )
                }
                NavigationLink {
                    DeviceReportView()
                } label: {
                    SettingsHubRow(
                        icon: "doc.text.magnifyingglass",
                        tint: LaraTheme.accent,
                        title: L("Device Report"),
                        subtitle: L("Diagnostics for your device and runtime")
                    )
                }
            } header: {
                HeaderLabel(text: "About", icon: "info.circle")
            }
            .laraCardRow()

            Section {
                NavigationLink {
                    SavedTweaksDetailView(mgr: mgr)
                } label: {
                    SettingsHubRow(
                        icon: "bookmark.circle.fill",
                        tint: LaraTheme.accent,
                        title: L("Saved Tweaks"),
                        subtitle: profileStore.activeCount > 0
                            ? LF("%d active", profileStore.activeCount)
                            : L("No saved tweaks")
                    )
                }
            } header: {
                HeaderLabel(text: "Saved Tweaks", icon: "bookmark.circle.fill")
            }
            .laraCardRow()

            Section {
                Button {
                    guard !refreshingProfile else { return }
                    refreshingProfile = true
                    RemoteProfileUpdater.shared.refreshProfile { ok, status in
                        DispatchQueue.main.async {
                            refreshingProfile = false
                            Alertinator.shared.alert(
                                title: ok ? "Profile refreshed" : "Profile refresh failed",
                                body: "status=\(status)",
                                showCancel: false
                            ) {}
                        }
                    }
                } label: {
                    HStack(spacing: 12) {
                        SettingsHubRow(
                            icon: "arrow.triangle.2.circlepath",
                            tint: LaraTheme.accent,
                            title: L("Refresh profile"),
                            subtitle: L("Fetch the latest signed offsets profile")
                        )
                        if refreshingProfile { ProgressView() }
                    }
                }
                .buttonStyle(.plain)
                .disabled(refreshingProfile)
            } header: {
                HeaderLabel(text: "Profile", icon: "arrow.triangle.2.circlepath")
            }
            .laraCardRow()

            Section {
                Picker("", selection: $selectedMethod) {
                    ForEach(method.allCases, id: \.self) { method in
                        Text(L(method.rawValue)).tag(method)
                    }
                }
                .pickerStyle(.segmented)

                NavigationLink {
                    OffsetManagementView()
                } label: {
                    SettingsHubRow(
                        icon: "slider.horizontal.3",
                        tint: LaraTheme.accent,
                        title: L("Modify Offsets"),
                        subtitle: L("Kernelcache offsets and manual profile values")
                    )
                }
                if isA18 {
                    VStack(alignment: .leading, spacing: 4) {
                        Picker("A18 wired memory", selection: $a18WiredMB) {
                            Text("512 MB").tag(512)
                            Text("1 GB").tag(1024)
                            Text("1.5 GB").tag(1536)
                            Text("2 GB (default)").tag(2048)
                        }
                        .pickerStyle(.menu)
                        Text(L("A18 devices use a memory-heavy exploit path. Lower this if the exploit gets jetsam-killed; changes apply on the next Run Exploit."))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            } header: {
                HeaderLabel(text: "Exploit", icon: "ant")
            }
            .laraCardRow()

            Section {
                Picker("Language", selection: $appLanguage) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: appLanguage) { newValue in
                    AppLanguage.apply(newValue)
                    Alertinator.shared.alert(
                        title: "Language Changed",
                        body: "Restart lara to apply the new language.",
                        showCancel: false,
                        actionLabel: "OK"
                    ) {}
                }
            } header: {
                HeaderLabel(text: "Language", icon: "globe")
            } footer: {
                Text("Changes take effect after restarting lara.")
            }
            .laraCardRow()

            Section {
                Toggle("Keep Alive", isOn: $keepAlive)
                    .onChange(of: keepAlive) { _ in
                        if keepAlive {
                            if !kaenabled { toggleka() }
                        } else {
                            if kaenabled { toggleka() }
                        }
                    }
                Toggle("Disable Log Dividers", isOn: $loggerNoBS)
            } header: {
                HeaderLabel(text: "App", icon: "gearshape")
            } footer: {
                Text("If keep alive is enabled, the app will continue running even if it is minimized.")
            }
            .laraCardRow()

            Section {
                Picker("Display Mode", selection: $selectedFMAppsDisplayMode) {
                    ForEach(fmAppsDisplayMode.allCases, id: \.self) { mode in
                        Text(L(mode.rawValue)).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                Toggle("Recursive Search in File Manager", isOn: $fmRecursiveSearch)
                Toggle("Show File Manager in Tabs", isOn: $showFMInTabs)
            } header: {
                HeaderLabel(text: "File Manager", icon: "folder")
            } footer: {
                Text("Display Mode lets you change the way app folders get displayed in the file manager.")
            }
            .laraCardRow()

            #if !DISABLE_REMOTECALL
            Section {
                Toggle("Stash KRW primitives", isOn: $stashKRW)
                    .onChange(of: stashKRW) { enabled in
                        if enabled && isIOS16() {
                            Alertinator.shared.alert(
                                title: "iOS 16 Warning",
                                body: "Saving KRW on iOS 16 is currently unstable. If it fails, manually stash KRW a few more times."
                            )
                        }
                    }
                if isIOS16() {
                    Toggle("Keep SpringBoard RemoteCall alive in background", isOn: $keepSpringBoardRemoteCallAliveIOS16)
                    Text("Warning: If Lara exits while RemoteCall is active, SpringBoard may respring.")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(.red)

                    Button {
                        guard !stashingKRWNow else { return }
                        stashingKRWNow = true
                        mgr.stashKRWToLaunchd { success in
                            stashingKRWNow = false
                            if success {
                                Alertinator.shared.alert(
                                    title: "KRW Stashed",
                                    body: "KRW primitives were successfully stashed to launchd."
                                )
                            } else {
                                let error = mgr.rcLastError ?? "Please try manually stashing KRW a few more times."
                                Alertinator.shared.alert(
                                    title: "Failed to Stash KRW",
                                    body: error
                                )
                            }
                        }
                    } label: {
                        if stashingKRWNow {
                            HStack {
                                Text("Stashing KRW to launchd...")
                                Spacer()
                                ProgressView()
                            }
                        } else {
                            Text("Stash KRW to launchd now")
                        }
                    }
                    .disabled(!mgr.dsready || mgr.rcrunning || stashingKRWNow)
                }
                Toggle("Allow >10 dock icons", isOn: $rcDockUnlimited)
            } header: {
                HeaderLabel(text: "RemoteCall", icon: "syringe")
            }
            .laraCardRow()
            #endif
        }
        .laraScreen()
        .navigationTitle(L("Settings"))
        .navigationBarTitleDisplayMode(.large)
    }
}

private struct SettingsHubRow: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint.opacity(0.24))
                .frame(width: 36, height: 36)
                .overlay(
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(tint)
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FileManagerSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            LaraAnimatedBackground()
            SantanderView(startPath: "/")
                .laraScreen()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 1))
            }
            .padding(.top, 8)
            .padding(.trailing, 14)
        }
        .preferredColorScheme(.dark)
    }
}
