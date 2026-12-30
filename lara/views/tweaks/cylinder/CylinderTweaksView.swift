//
//  CylinderTweaksView.swift
//  lara-f2 — Cylinder port hub (MIT, ryannair05/Cylinder-Reborn)
//
//  Cylinder animates Home Screen icons on page swipe using Lua scripts in
//  /Library/Cylinder. This port includes the embedded Lua 5.5 runtime, the
//  bundled script catalog, effect/formula selection and an in-app page
//  preview. Full SpringBoard per-frame hooking is not possible with lara's
//  current RemoteCall-only primitives; see SpringBoard Apply & Hooks.
//

import SwiftUI

struct CylinderTweaksView: View {
    @ObservedObject var mgr: laramgr
    @StateObject private var prefs = CylinderPrefs()
    @StateObject private var catalog = CylinderCatalogModel()

    var body: some View {
        NavigationStack {
            List {
                Section(header: HeaderLabel(text: "Cylinder", icon: "circle.dashed"),
                        footer: Text(L("Randomize gives each page its own random selected effect on Apply."))) {
                    Toggle(L("Enable Cylinder"), isOn: $prefs.enabled)
                    Toggle(L("Randomize Effects"), isOn: $prefs.randomized)
                        .disabled(!prefs.enabled)
                    HStack {
                        Text(L("Selected Effects"))
                        Spacer()
                        Text("\(prefs.selected.count)")
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                    Text(prefs.selectedSummary)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }.laraCardRow()

                Section(footer: Text(L("Connects to SpringBoard first if needed. Use after changing effects or speed, or after a restart."))) {
                    CylinderReapplyRow(mgr: mgr, enabled: prefs.enabled && !prefs.selected.isEmpty)
                }.laraCardRow()

                Section(header: HeaderLabel(text: "Page Turn Speed", icon: "speedometer"),
                        footer: Text(L("How fast a page settles after you let go. Reapply to use a new speed."))) {
                    HStack {
                        Slider(value: $prefs.turnSpeed, in: 0.5...3, step: 0.25)
                        Text(String(format: "%.2f×", prefs.turnSpeed))
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                    if prefs.turnSpeed != 1 {
                        Button(L("Reset to Normal")) { prefs.turnSpeed = 1 }
                    }
                }.laraCardRow()

                Section(header: HeaderLabel(text: "Effects", icon: "sparkles")) {
                    NavigationLink("Effects Library", destination: CylinderEffectsView(mgr: mgr, prefs: prefs, catalog: catalog))
                    NavigationLink("Formulas", destination: CylinderFormulasView(prefs: prefs, catalog: catalog))
                    NavigationLink("Lua Preview", destination: CylinderPreviewView(prefs: prefs, catalog: catalog))
                }.laraCardRow()

                Section(header: HeaderLabel(text: "SpringBoard", icon: "square.stack.3d.up"),
                        footer: Text(L("Apply to Home Screen lives here. Apply again after changing layout or after a respring."))) {
                    NavigationLink("SpringBoard Apply & Hooks", destination: CylinderSpringBoardView(mgr: mgr, prefs: prefs, catalog: catalog))
                }.laraCardRow()

                Section(header: HeaderLabel(text: "Bundled Scripts", icon: "doc.text")) {
                    HStack {
                        Text(L("Effects"))
                        Spacer()
                        Text("\(catalog.effects.count)")
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                    if catalog.loading {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Loading…").foregroundColor(.secondary)
                        }
                    }
                    if !catalog.status.isEmpty {
                        Text(catalog.status)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    if !catalog.broken.isEmpty {
                        Text("\(catalog.broken.count) script(s) reported errors during validation.")
                            .font(.footnote)
                            .foregroundColor(.orange)
                    }
                }.laraCardRow()

            }
            .navigationTitle("Cylinder")
            .onAppear {
                if catalog.effects.isEmpty && !catalog.loading {
                    catalog.reload()
                }
            }
        }
    }
}

#Preview {
    CylinderTweaksView(mgr: laramgr.shared)
}
