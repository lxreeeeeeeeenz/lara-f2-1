//
//  PulloverLiteView.swift
//  lara-f2 — Pullover Lite: swipe from a screen edge to pick one of up to
//  4 apps. The app opens in a small floating window over the current app.
//  Left-handed mode puts the edge and app list on the right. No bottom dot.
//

import SwiftUI

private struct PulloverSlot: Identifiable {
    let id: Int
}

struct PulloverLiteView: View {
    @ObservedObject var mgr: laramgr
    @ObservedObject private var themeManager = IconThemeManager.shared
    @AppStorage("pullover.leftHanded") private var leftHanded: Bool = false
    @State private var slots: [String] = []
    @State private var editingSlot: PulloverSlot?
    @State private var running = false
    @State private var status = ""
    @State private var search = ""

    private let storageKey = "pullover.slots"

    var body: some View {
        List {
            Section(header: HeaderLabel(text: L("Apps"), icon: "square.stack.3d.up"),
                    footer: Text(L("Choose up to 4 apps. Swipe in from the side edge, then tap an app to float it over the current app. The thin edge strip sits over that edge, so it can block an edge swipe in apps. While Pullover Lite runs, lara keeps its SpringBoard connection alive in the background. Stop Pullover Lite before force-quitting lara."))) {
                ForEach(0..<4, id: \.self) { i in
                    Button {
                        editingSlot = PulloverSlot(id: i)
                    } label: {
                        HStack {
                            Text("App \(i + 1)")
                            Spacer()
                            Text(slotTitle(i))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                Button(role: .destructive) {
                    slots = []
                    saveSlots()
                } label: {
                    Text(L("Clear Apps"))
                }
                .disabled(slots.isEmpty)
            }

            Section(header: HeaderLabel(text: L("Options"), icon: "slider.horizontal.3")) {
                Toggle(L("Left-handed mode (panel on right edge)"), isOn: $leftHanded)
            }

            Section(header: HeaderLabel(text: L("Actions"), icon: "wrench.and.screwdriver")) {
                CyanideHomeRunButton(title: "Apply Pullover Lite", systemImage: "sidebar.left",
                                     disabled: !mgr.rcready || slots.isEmpty, running: running) {
                    apply()
                }
                CyanideHomeRunButton(title: "Stop Pullover Lite", systemImage: "stop.circle",
                                     disabled: !mgr.rcready, running: running) {
                    stop()
                }
            }
            CyanideHomeStatusBanner(text: status)
        }
        .navigationTitle("Pullover Lite")
        .onAppear {
            CyanideHomeRuntime.bootstrap()
            loadSlots()
            try? themeManager.refreshApps()
        }
        .sheet(item: $editingSlot) { slot in
            PulloverAppPicker(slot: slot.id, currentSlots: slots, search: $search) { bid, name in
                setSlot(slot.id, bid: bid, name: name)
                editingSlot = nil
            }
        }
    }

    private func loadSlots() {
        slots = UserDefaults.standard.stringArray(forKey: storageKey) ?? []
        while slots.count < 4 { slots.append("") }
    }

    private func saveSlots() {
        var padded = slots
        while padded.count < 4 { padded.append("") }
        UserDefaults.standard.set(padded, forKey: storageKey)
    }

    private func setSlot(_ index: Int, bid: String, name: String) {
        loadSlots()
        let cleanName = name.replacingOccurrences(of: "|", with: " ").replacingOccurrences(of: "\n", with: " ")
        slots[index] = "\(bid)|\(cleanName)"
        saveSlots()
    }

    private func slotTitle(_ index: Int) -> String {
        let raw = index < slots.count ? slots[index] : ""
        guard !raw.isEmpty, let bar = raw.firstIndex(of: "|") else { return L("None") }
        return String(raw[raw.index(after: bar)...])
    }

    private func spec() -> String {
        slots.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private func apply() {
        let text = spec()
        guard !text.isEmpty else { status = L("Choose at least one app."); return }
        let rightSide = leftHanded
        running = true
        status = L("Installing Pullover Lite…")
        CyanideHomeRuntime.runSpringBoardWithSession(mgr, name: "Pullover Lite", work: { _ in
            text.withCString { ch_pullover_apply($0, rightSide) }
        }, completion: { ok in
            running = false
            status = ok ? L("Pullover Lite installed. Swipe in from the edge, then pick an app.") : L("Install failed. Check the log.")
            if ok {
                ch_pullover_start_loop()
                mgr.stageStripBackgroundHold = true
                AudioKeepAlive.shared.start()
                mgr.logmsg("lifecycle background: Pullover Lite hold active")
            }
            mgr.logmsg("[PulloverLite] apply ok=\(ok) leftHanded=\(rightSide)")
        })
    }

    private func stop() {
        running = true
        status = L("Stopping Pullover Lite…")
        CyanideHomeRuntime.runSpringBoardWithSession(mgr, name: "Pullover Lite stop", work: { _ in
            ch_pullover_stop()
        }, completion: { ok in
            running = false
            AudioKeepAlive.shared.stop()
            mgr.releaseStageStripBackgroundHold()
            status = ok ? L("Stopped.") : L("Stop failed. Respring to clear.")
            mgr.logmsg("[PulloverLite] stop ok=\(ok)")
        })
    }
}

private struct PulloverAppPicker: View {
    let slot: Int
    let currentSlots: [String]
    @Binding var search: String
    let choose: (String, String) -> Void

    @ObservedObject private var themeManager = IconThemeManager.shared
    @Environment(\.dismiss) private var dismiss

    private var chosen: Set<String> {
        Set(currentSlots.compactMap { raw in
            raw.firstIndex(of: "|").map { String(raw[..<$0]) }
        })
    }

    private var apps: [LaraThemedApp] {
        let all = themeManager.installedApps.filter { !$0.hiddenFromSpringboard }
        let sorted = all.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !search.isEmpty else { return sorted }
        return sorted.filter {
            $0.name.localizedCaseInsensitiveContains(search) ||
            $0.bundleIdentifier.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            List(apps) { app in
                Button {
                    choose(app.bundleIdentifier, app.name)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name)
                            Text(app.bundleIdentifier)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if chosen.contains(app.bundleIdentifier) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.accentColor)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .searchable(text: $search, prompt: L("Search apps"))
            .navigationTitle("App \(slot + 1)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close")) { dismiss() }
                }
            }
            .onAppear { try? themeManager.refreshApps() }
        }
    }
}
