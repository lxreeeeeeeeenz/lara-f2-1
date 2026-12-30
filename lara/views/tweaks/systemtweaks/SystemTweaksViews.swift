//
//  SystemTweaksViews.swift
//  lara
//
//  Entry points for the preference-backed tweak screens.
//

import SwiftUI

struct SystemTweaksView: View {
    @ObservedObject var mgr: laramgr

    var body: some View {
        PreferenceTweaksView(
            mgr: mgr,
            catalog: SystemTweaksCatalog.tweaks,
            domains: SystemTweaksCatalog.domains,
            groupOrder: SystemTweaksCatalog.groups,
            navigationTitle: "System Tweaks",
            intro: "Hidden SpringBoard and system preference switches. Changes are saved without a respring; feature flags and some keys need a reboot to stick. Keys are based on Nugget and the Samae/Facet catalogs.",
            respringOnApply: false,
            initiallyExpandedGroups: ["Feature Flags"]
        )
    }
}

struct CameraTweaksView: View {
    @ObservedObject var mgr: laramgr

    var body: some View {
        PreferenceTweaksView(
            mgr: mgr,
            catalog: CameraTweaksCatalog.tweaks,
            domains: CameraTweaksCatalog.domains,
            groupOrder: CameraTweaksCatalog.groups,
            navigationTitle: "Camera Tweaks",
            intro: "Hidden Camera switches. Some options are device-gated and only work where the hardware supports them. Apply, then force-quit and reopen Camera.",
            respringOnApply: false
        )
    }
}
