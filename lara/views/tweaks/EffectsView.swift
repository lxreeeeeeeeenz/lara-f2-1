//
//  EffectsView.swift
//  Better lara-f2
//
//  Unified user-facing Effects & Customization screen. Replaces the old
//  developer-heavy RemoteView as the primary entry in Tweaks.
//

import SwiftUI

struct EffectsView: View {
    @ObservedObject var mgr: laramgr
    @ObservedObject private var profileStore = TweakProfileStore.shared
    @State private var running = false
    @State private var status: String = ""

    @AppStorage("nativeIslandGlowRadius") private var islandGlowRadius = 18.0
    @AppStorage("nativeIslandGlowOpacity") private var islandGlowOpacity = 0.8
    @AppStorage("nativeIslandGlowKeepVisible") private var islandGlowKeepVisible = true

    @AppStorage("statusTintWiFi") private var statusTintWiFi = "#39D5FF"
    @AppStorage("statusTintCellular") private var statusTintCellular = "#A783FF"
    @AppStorage("statusTintNetwork") private var statusTintNetwork = "#FFB755"
    @AppStorage("statusTintBattery") private var statusTintBattery = "#4BDF88"
    @State private var statusColorsResult = ""

    @AppStorage("animeClockAnimated") private var animeClockAnimated = true
    @AppStorage("animeClockSeconds") private var animeClockSeconds = false
    @AppStorage("animeClockScale") private var animeClockScale = 1.0
    @AppStorage("animeClockTintEnabled") private var animeClockTintEnabled = false
    @AppStorage("animeClockTintHex") private var animeClockTintHex = "#FF9500"
    @AppStorage("animeClockOffset") private var animeClockOffset = 0.0
    @State private var animeClockResult = ""

    @AppStorage("homeSnowDensity") private var homeSnowDensity = 20.0
    @AppStorage("homeSnowSize") private var homeSnowSize = 4.0
    @AppStorage("homeSnowSpeed") private var homeSnowSpeed = 55.0
    @AppStorage("homeSnowFillScreen") private var homeSnowFillScreen = true
    @State private var homeSnowResult = ""

    @AppStorage("statusBarTimeFormat") private var statusBarTimeFormat = "HH:mm"
    @State private var statusClockResult = ""

    private var glowOn: Binding<Bool> {
        Binding(
            get: { profileStore.profile.islandGlowEnabled },
            set: { v in profileStore.update { $0.islandGlowEnabled = v }; applyIslandGlow(enabled: v) }
        )
    }
    private var snowOn: Binding<Bool> {
        Binding(
            get: { profileStore.profile.snowEnabled },
            set: { v in profileStore.update { $0.snowEnabled = v }; applyHomeSnow(enabled: v) }
        )
    }
    private var clockOn: Binding<Bool> {
        Binding(
            get: { profileStore.profile.animeClockEnabled },
            set: { v in profileStore.update { $0.animeClockEnabled = v }; applyAnimeClock(enabled: v) }
        )
    }
    private var colorsOn: Binding<Bool> {
        Binding(
            get: { profileStore.profile.statusBarColorsEnabled },
            set: { v in profileStore.update { $0.statusBarColorsEnabled = v }; applyStatusBarColors(enabled: v) }
        )
    }
    private var clockFmtOn: Binding<Bool> {
        Binding(
            get: { profileStore.profile.statusClockFormatEnabled },
            set: { v in
                profileStore.update { $0.statusClockFormatEnabled = v }
                run(v ? "Status Bar Time Format" : "Restore Status Clock") {
                    let result = lara_status_clock(mgr.sbProc, v, statusBarTimeFormat) ?? "No result"
                    DispatchQueue.main.async { statusClockResult = result }
                    return result
                }
            }
        )
    }
    private var islandGlowColorHexBinding: Binding<String> {
        Binding(
            get: { profileStore.profile.islandGlowColorHex },
            set: { hex in profileStore.update { $0.islandGlowColorHex = hex } }
        )
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(colors: [.purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 48, height: 48)
                        .overlay(Image(systemName: "wand.and.stars")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(.white))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("Effects & Customization"))
                            .font(.headline)
                        Text(L("Live Home Screen, Lock Screen and Status Bar effects"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(mgr.rcready ? L("Ready") : L("RC required"))
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(mgr.rcready ? .green : .orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background((mgr.rcready ? Color.green : Color.orange).opacity(0.14), in: Capsule())
                }
                .padding(.vertical, 4)
            }
            .laraCardRow()

            if !mgr.rcready {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("RemoteCall is not initialized"))
                                    .font(.subheadline.weight(.semibold))
                                Text(L("Use Saved Tweaks one-tap apply to start exploit, system and RemoteCall automatically."))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "info.circle.fill").foregroundColor(.orange)
                        }
                        NavigationLink {
                            SavedTweaksDetailView(mgr: mgr)
                        } label: {
                            Label(L("Open Saved Tweaks (auto setup)"), systemImage: "play.circle.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                }
                .laraCardRow()
            }

            homeSnowSection
            animeClockSection
            gravitySection
            statusBarColorsSection
            islandGlowSection
            statusTimeFormatSection

            Section {
                NavigationLink {
                    IconShapesView(mgr: mgr)
                } label: {
                    Label(L("Icon Shapes"), systemImage: "app.dashed")
                }
                .disabled(!mgr.rcready || running)
            } header: {
                HeaderLabel(text: "Icons", icon: "square.grid.2x2")
            } footer: {
                Text(L("Circle, Heart and Triple Drop masks applied to live Home Screen icons."))
            }
            .laraCardRow()
        }
        .laraScreen()
        .navigationTitle(L("Effects"))
    }

    private var homeSnowSection: some View {
        Section {
            Toggle(L("Snow on"), isOn: snowOn)
            sliderRow(L("Density"), $homeSnowDensity, 8...40, 1, "\(Int(homeSnowDensity))")
            sliderRow(L("Flake size"), $homeSnowSize, 2...8, 1, "\(Int(homeSnowSize)) pt")
            sliderRow(L("Fall speed"), $homeSnowSpeed, 25...120, 5, "\(Int(homeSnowSpeed))")
            Toggle(L("Fill whole screen"), isOn: $homeSnowFillScreen)
            if profileStore.profile.snowEnabled {
                Button(L("Apply changes")) { applyHomeSnow(enabled: true) }
            }
            if !homeSnowResult.isEmpty { Text(homeSnowResult).font(.footnote) }
        } header: {
            HeaderLabel(text: "Home Screen Snow", icon: "snowflake")
        } footer: {
            Text(L("Snow does not block touches. Apply, then return Home."))
        }
        .laraCardRow()
        .disabled(!mgr.rcready || running)
    }

    private var animeClockSection: some View {
        Section {
            Toggle(L("Anime clock on"), isOn: clockOn)
            Toggle(L("Animated characters"), isOn: $animeClockAnimated)
            Toggle(L("Show seconds"), isOn: $animeClockSeconds)
            sliderRow(L("Size"), $animeClockScale, 0.6...1.6, 0.05, "\(Int((animeClockScale * 100).rounded()))%")
            Toggle(L("Tint characters"), isOn: $animeClockTintEnabled)
            if animeClockTintEnabled {
                ColorPicker(L("Tint color"), selection: colorBinding($animeClockTintHex), supportsOpacity: false)
            }
            sliderRow(L("Vertical offset"), $animeClockOffset, -100...140, 2, "\(Int(animeClockOffset)) pt")
            if profileStore.profile.animeClockEnabled {
                Button(L("Apply changes")) { applyAnimeClock(enabled: true) }
            }
            if !animeClockResult.isEmpty { Text(animeClockResult).font(.footnote).textSelection(.enabled) }
        } header: {
            HeaderLabel(text: "Anime Clock", icon: "clock")
        } footer: {
            Text(L("Animated lock-screen characters with optional seconds and adjustable size, position, and tint."))
        }
        .laraCardRow()
        .disabled(!mgr.rcready || running)
    }

    private var gravitySection: some View {
        Section {
            Button {
                profileStore.update { $0.gravityShakeEnabled = true }
                run("Shake Toggle") { lara_live_gravity_toggle(mgr.sbProc) ?? "No result" }
            } label: {
                Label(L("Arm Shake Toggle"), systemImage: "iphone.radiowaves.left.and.right")
            }
            Button(role: .destructive) {
                profileStore.update { $0.gravityShakeEnabled = false }
                run("Restore Icons") { lara_live_gravity(mgr.sbProc, false, 1.0, 0.35) ?? "No result" }
            } label: {
                Label(L("Restore Icons"), systemImage: "arrow.uturn.backward")
            }
        } header: {
            HeaderLabel(text: "Gravity", icon: "arrow.down.to.line")
        } footer: {
            Text(L("Arm Shake Toggle: first shake drops icons, next shake smoothly restores them. Restore Icons stops physics and motion monitoring."))
        }
        .laraCardRow()
        .disabled(!mgr.rcready || running)
    }

    private var statusBarColorsSection: some View {
        Section {
            Toggle(L("Status bar colors on"), isOn: colorsOn)
            ColorPicker(L("Wi-Fi"), selection: colorBinding($statusTintWiFi), supportsOpacity: false)
            ColorPicker(L("Cellular signal"), selection: colorBinding($statusTintCellular), supportsOpacity: false)
            ColorPicker(L("5G / LTE"), selection: colorBinding($statusTintNetwork), supportsOpacity: false)
            ColorPicker(L("Battery"), selection: colorBinding($statusTintBattery), supportsOpacity: false)
            if profileStore.profile.statusBarColorsEnabled {
                Button(L("Apply changes")) { applyStatusBarColors(enabled: true) }
            }
            if !statusColorsResult.isEmpty {
                Text(statusColorsResult).font(.footnote).textSelection(.enabled)
            }
        } header: {
            HeaderLabel(text: "Status Bar Colors", icon: "paintpalette")
        } footer: {
            Text(L("Colors apply to the SpringBoard status bar on the Home Screen."))
        }
        .laraCardRow()
        .disabled(!mgr.rcready || running)
    }

    private var islandGlowSection: some View {
        Section {
            Toggle(L("Island glow on"), isOn: glowOn)
            Toggle(L("Keep glow visible"), isOn: $islandGlowKeepVisible)
            ColorPicker(L("Glow color"), selection: colorBinding(islandGlowColorHexBinding), supportsOpacity: false)
            sliderRow(L("Radius"), $islandGlowRadius, 1...40, 1, "\(Int(islandGlowRadius)) pt")
            sliderRow(islandGlowKeepVisible ? L("Minimum intensity") : L("Intensity"),
                      $islandGlowOpacity, 0...1, 0.05, "\(Int(islandGlowOpacity * 100))%")
            if profileStore.profile.islandGlowEnabled {
                Button(L("Apply changes")) { applyIslandGlow(enabled: true) }
            }
        } header: {
            HeaderLabel(text: "Dynamic Island Glow", icon: "capsule")
        } footer: {
            Text(L("Choose the glow color, softness, and intensity."))
        }
        .laraCardRow()
        .disabled(!mgr.rcready || running)
    }

    private var statusTimeFormatSection: some View {
        Section {
            Toggle(L("Custom time format on"), isOn: clockFmtOn)
            TextField(L("Date format (e.g. HH:mm:ss)"), text: $statusBarTimeFormat)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button(L("Use HH:mm:ss")) { statusBarTimeFormat = "HH:mm:ss" }
            if profileStore.profile.statusClockFormatEnabled {
                Button(L("Apply changes")) {
                    run("Status Bar Time Format") {
                        let result = lara_status_clock(mgr.sbProc, true, statusBarTimeFormat) ?? "No result"
                        DispatchQueue.main.async { statusClockResult = result }
                        return result
                    }
                }
            }
            if !statusClockResult.isEmpty {
                Text(statusClockResult).font(.footnote).textSelection(.enabled)
            }
        } header: {
            HeaderLabel(text: "Status Bar Time Format", icon: "clock.badge")
        } footer: {
            Text(L("Formats with seconds refresh every second in SpringBoard."))
        }
        .laraCardRow()
        .disabled(!mgr.rcready || running)
    }

    @ViewBuilder
    private func sliderRow(_ title: String, _ value: Binding<Double>,
                           _ range: ClosedRange<Double>, _ step: Double,
                           _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(caption).foregroundColor(.secondary).monospacedDigit()
            }
            Slider(value: value, in: range, step: step)
        }
    }

    private func colorBinding(_ hex: Binding<String>) -> Binding<Color> {
        Binding {
            let value = UInt32(hex.wrappedValue.dropFirst(), radix: 16) ?? 0xFFFFFF
            return Color(red: Double((value >> 16) & 255) / 255,
                         green: Double((value >> 8) & 255) / 255,
                         blue: Double(value & 255) / 255)
        } set: { color in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return }
            let components = [r, g, b].map { Int((min(1, max(0, $0)) * 255).rounded()) }
            hex.wrappedValue = String(format: "#%02X%02X%02X", components[0], components[1], components[2])
        }
    }

    private func applyHomeSnow(enabled: Bool) {
        run(enabled ? "Home Screen Snow" : "Remove Snow") {
            lara_home_snow(mgr.sbProc, enabled, homeSnowDensity, homeSnowSize, homeSnowSpeed, homeSnowFillScreen) ?? "Snow failed: no result."
        } onComplete: { result in
            homeSnowResult = isFailure(result) ? "Could not update the snow." : enabled ? "Snow applied. Return Home." : "Snow removed."
        }
    }

    private func applyAnimeClock(enabled: Bool) {
        let height = 92.0 * animeClockScale
        let tint: String? = animeClockTintEnabled ? animeClockTintHex : nil
        run(enabled ? "Anime Clock" : "Restore Clock") {
            lara_flexclock(mgr.sbProc, enabled, animeClockAnimated, height, animeClockOffset, tint, animeClockSeconds) ?? "Anime Clock: failed to apply."
        } onComplete: { result in
            animeClockResult = isFailure(result) ? "Could not update the clock." : enabled ? "Clock applied." : "Stock clock restored."
        }
    }

    private func applyStatusBarColors(enabled: Bool) {
        let palette = ["wifi": statusTintWiFi, "cellular": statusTintCellular,
                       "network": statusTintNetwork, "battery": statusTintBattery]
        guard let data = try? JSONSerialization.data(withJSONObject: palette),
              let json = String(data: data, encoding: .utf8) else { return }
        run(enabled ? "Status Bar Colors" : "Restore Status Bar Colors") {
            status_bar_apply_colors(mgr.sbProc, enabled, json) ?? "Status bar: failed to apply."
        } onComplete: { result in
            statusColorsResult = isFailure(result) ? "Could not update the colors." : enabled ? "Colors applied to SpringBoard." : "System colors restored."
        }
    }

    private func applyIslandGlow(enabled: Bool) {
        let (r, g, b) = TweakProfileStore.hexToRGB(profileStore.profile.islandGlowColorHex)
        let radius = islandGlowRadius, opacity = islandGlowOpacity, keepVisible = islandGlowKeepVisible
        run(enabled ? "Dynamic Island Glow" : "Restore Island Shadow") {
            dynamic_island_apply_native(mgr.sbProc, enabled, r, g, b, radius, opacity, keepVisible) ?? "Island Glow: failed to apply."
        }
    }

    private func run(_ name: String, _ work: @escaping () -> String, onComplete: ((String) -> Void)? = nil) {
        guard mgr.rcready, !running else { return }
        running = true
        mgr.logmsg("(rc) \(name)...")
        DispatchQueue.global(qos: .userInitiated).async {
            let result = work()
            DispatchQueue.main.async {
                self.mgr.logmsg("(rc) \(result)")
                onComplete?(result)
                if self.isFailure(result) {
                    Alertinator.shared.alert(title: LF("%@ Failed", name), body: result)
                }
                self.running = false
            }
        }
    }

    private func isFailure(_ result: String) -> Bool {
        let lower = result.lowercased()
        return lower.contains("failed") || lower.contains("-> -1") || lower.contains("could not")
    }
}
