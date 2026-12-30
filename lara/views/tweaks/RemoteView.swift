//
//  RemoteView.swift
//  lara
//
//  Created by ruter on 17.04.26.
//

import SwiftUI
import Darwin

struct RemoteView: View {
    @ObservedObject var mgr: laramgr
    @ObservedObject private var profileStore = TweakProfileStore.shared
    @AppStorage("statusBarTimeFormat") private var statusBarTimeFormat: String = "HH:mm"
    @State private var statusClockResult = ""
    @State private var running: Bool = false
    @State private var columns: Int = 5
    @State private var performanceHUD: Int = -1
    @AppStorage("rcdockunlimited") private var rcdockunlimited: Bool = false
    @State private var customProcessName: String = "SpringBoard"
    @State private var customFunctionName: String = "getpid"
    @State private var customArgsText: String = ""
    @State private var customTimeoutMs: Int = 100
    @State private var customMigBypass: Bool = false
    @State private var customLastResult: String = ""
    @State private var hsRows: Int = 6
    @State private var hsColumns: Int = 4
    @State private var freakyrunning: Bool = false
    @State private var freakyseq: Int = 0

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

    private var dockMaxColumns: Int { rcdockunlimited ? 50 : 10 }

    private var snowOn: Binding<Bool> {
        Binding(
            get: { profileStore.profile.snowEnabled },
            set: { v in
                profileStore.update { $0.snowEnabled = v }
                applyHomeSnow(enabled: v)
            }
        )
    }

    private var clockOn: Binding<Bool> {
        Binding(
            get: { profileStore.profile.animeClockEnabled },
            set: { v in
                profileStore.update { $0.animeClockEnabled = v }
                applyAnimeClock(enabled: v)
            }
        )
    }

    private var glowOn: Binding<Bool> {
        Binding(
            get: { profileStore.profile.islandGlowEnabled },
            set: { v in
                profileStore.update { $0.islandGlowEnabled = v }
                applyIslandGlow(enabled: v)
            }
        )
    }

    private var colorsOn: Binding<Bool> {
        Binding(
            get: { profileStore.profile.statusBarColorsEnabled },
            set: { v in
                profileStore.update { $0.statusBarColorsEnabled = v }
                applyStatusBarColors(enabled: v)
            }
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

    private var hsColumnsBinding: Binding<Int> {
        Binding(
            get: { profileStore.profile.homeGridColumns },
            set: { val in profileStore.update { $0.homeGridColumns = val } }
        )
    }

    private var hsRowsBinding: Binding<Int> {
        Binding(
            get: { profileStore.profile.homeGridRows },
            set: { val in profileStore.update { $0.homeGridRows = val } }
        )
    }

    private var dockColumnsBinding: Binding<Int> {
        Binding(
            get: { profileStore.profile.dockColumns },
            set: { val in profileStore.update { $0.dockColumns = val } }
        )
    }

    var body: some View {
        List {
            MarketplaceEnablerSection(mgr: mgr)
            homeSnowSection
            animeClockSection
            gravitySection
            statusBarColorsSection
            islandGlowSection
            statusTimeFormatSection

            Section {
                Button {
                    run("Hide Icon Labels") {
                        let hidden = hide_icon_labels(mgr.sbProc)
                        return "hide_icon_labels() -> \(hidden)"
                    }
                } label: {
                    Text("Hide Icon Labels")
                }
            } header: {
                Text("SpringBoard")
            }.laraCardRow()

            Section {
                Stepper(value: $hsColumns, in: 1...10) {
                    HStack {
                        Text("Home screen columns")
                        Spacer()
                        Text("\(hsColumns)")
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                }
                
                Stepper(value: $hsRows, in: 1...10) {
                    HStack {
                        Text("Home screen rows")
                        Spacer()
                        Text("\(hsRows)")
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                }

                Button {
                    run("Patch Home Screen Grid \(hsColumns)x\(hsRows)") {
                        return patch_homescreen_grid(mgr.sbProc, Int32(hsColumns), Int32(hsRows))
                            ? "patch_homescreen_grid(\(hsColumns), \(hsRows)) -> ok"
                            : "patch_homescreen_grid(\(hsColumns), \(hsRows)) -> failed"
                    }
                } label: {
                    Text("Apply Home Screen Grid")
                }
            }.laraCardRow()

            Section {
                Stepper(value: $columns, in: 1...dockMaxColumns) {
                    HStack {
                        Text("Dock columns")
                        Spacer()
                        Text("\(columns)")
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                }
                .onChange(of: rcdockunlimited) { _ in
                    if !rcdockunlimited, columns > 10 {
                        columns = 10
                    }
                }

                Button {
                    run("Apply Dock Columns=\(columns)") {
                        let result = set_dock_icon_count(mgr.sbProc, Int32(columns))
                        return result == 0
                            ? "set_dock_icon_count(\(columns)) -> ok"
                            : "set_dock_icon_count(\(columns)) -> failed (\(result))"
                    }
                } label: {
                    Text("Apply Dock Columns")
                }
            }.laraCardRow()

            Section {
                Button {
                    run("Enable Upside Down") {
                        let result = enable_upside_down(mgr.sbProc)
                        return result == 0
                            ? "enable_upside_down() -> ok"
                            : "enable_upside_down() -> failed (\(result))"
                    }
                } label: {
                    Text("Enable Upside Down")
                }
            }.laraCardRow()

            Section {
                Button {
                    run("Enable Floating Dock") {
                        let result = enable_floating_dock(mgr.sbProc)
                        return result == 0
                            ? "enable_floating_dock() -> ok"
                            : "enable_floating_dock() -> failed (\(result))"
                    }
                } label: {
                    Text("Enable Floating Dock")
                }
                
                Button {
                    run("Enable Grid App Switcher") {
                        let result = enable_grid_app_switcher(mgr.sbProc)
                        return result == 0
                            ? "enable_grid_app_switcher() -> ok"
                            : "enable_grid_app_switcher() -> failed (\(result))"
                    }
                } label: {
                    Text("Enable Grid App Switcher (Broken animation)")
                }
                
                Button {
                    run("Enable UIKit Debug Overlay") {
                        let result = enable_debug_overlay(mgr.sbProc)
                        return result == 0
                            ? "enable_debug_overlay() -> ok"
                            : "enable_debug_overlay() -> failed (\(result))"
                    }
                } label: {
                    Text("Enable UIKit Debug Overlay")
                }

                /*
                Button {
                    togglefreakydog()
                } label: {
                    Text(L(freakyrunning ? "Stop Freaky Dog Overlay" : "Start Freaky Dog Overlay"))
                }
                */
            } footer: {
                Text("To use UIKit Debug Overlay, double tap the status bar.")
            }.laraCardRow()
            
            Section {
                Picker("Performance HUD", selection: $performanceHUD) {
                    Text("Off").tag(-1)
                    Text("Basic").tag(0)
                    Text("Backdrops").tag(1)
                    Text("Particles").tag(2)
                    Text("Full").tag(3)
                    Text("Power").tag(5)
                    Text("EDR").tag(7)
                    Text("Glitches").tag(8)
                    Text("GPU Time").tag(9)
                    Text("Memory Bandwidth").tag(10)
                }
                .onChange(of: performanceHUD) { newValue in
                    set_performance_hud(mgr.sbProc, Int32(newValue))
                }
                .onAppear {
                    if mgr.rcrunning {
                        performanceHUD = Int(get_performance_hud(mgr.sbProc))
                    }
                }
            } footer: {
                Text("These call into SpringBoard via RemoteCall. Keep RemoteCall initialized while running them.")
                
                if !mgr.rcready {
                    Text("RemoteCall is not initialized. How are you here?")
                }
            }.laraCardRow()
            .disabled(!mgr.rcready || running)
            
            if #available(iOS 17.4, *) {
                Section {
                    Button {
                        mgr.rcinitDaemon(serviceName: "com.apple.xpc.amsaccountsd", process: "amsaccountsd", migbypass: false) { proc in
                            guard let proc else {
                                mgr.logmsg("rc init failed")
                                return
                            }
                            mgr.logmsg("rc init succeeded!")
                            mgr.eligibilitystate = euenabler_overwrite_eligibility(proc) == 0
                            mgr.logmsg("overwrite_eligibility() returned: \(mgr.eligibilitystate! ? "success" : "failure")")
                            proc.destroy()
                        }
                    } label: {
                        HStack {
                            Text("Overwrite eligibility (one time setup)")
                            if let state = mgr.eligibilitystate {
                                Spacer()
                                if state {
                                    Image(systemName: "checkmark.circle")
                                        .foregroundColor(.green)
                                } else {
                                    Image(systemName: "xmark.circle")
                                        .foregroundColor(.red)
                                }
                            }
                        }
                    }
                    .disabled(mgr.eligibilitystate ?? false)
                    
                    Button {
                        mgr.eu1progress = 0.0
                        mgr.eu2progress = 0.0
                        mgr.eu1running = true
                        mgr.eu2running = true
                        mgr.rcinitDaemon(serviceName: "com.apple.managedappdistributiond.xpc", process: "managedappdistributiond", migbypass: false) { proc in
                            guard let proc else {
                                mgr.logmsg("rc init failed")
                                mgr.eu1running = false
                                return
                            }
                            mgr.logmsg("rc init succeeded!")
                            euenabler_override_country_code(proc) { progress in
                                DispatchQueue.main.async {
                                    self.mgr.eu1progress = progress
                                }
                            }
                            proc.destroy()
                            DispatchQueue.main.async {
                                mgr.eu1running = false
                            }
                        }
                        // fix unable to load app info
                        mgr.rcinitDaemon(serviceName: "com.apple.appstorecomponentsd.xpc", process: "appstorecomponentsd", migbypass: false) { proc in
                            guard let proc else {
                                mgr.logmsg("rc init failed")
                                mgr.eu2running = false
                                return
                            }
                            mgr.logmsg("rc init succeeded!")
                            euenabler_override_country_code(proc) { progress in
                                DispatchQueue.main.async {
                                    self.mgr.eu2progress = progress
                                }
                            }
                            proc.destroy()
                            DispatchQueue.main.async {
                                mgr.eu2running = false
                            }
                        }
                    } label: {
                        HStack {
                            if mgr.eu1running || mgr.eu2running {
                                ProgressView(value: (mgr.eu1progress + mgr.eu2progress)/2)
                                    .progressViewStyle(.circular)
                                    .frame(width: 18, height: 18)
                                Text("Running...")
                                Spacer()
                                Text("\(Int((mgr.eu1progress + mgr.eu2progress)/2 * 100))%")
                            } else {
                                Text("Enable Spoof EU Region")
                                Spacer()
                                if mgr.eu1progress + mgr.eu2progress == 2 {
                                    Image(systemName: "checkmark.circle")
                                        .foregroundColor(.green)
                                } else if mgr.dsattempted && mgr.dsfailed {
                                    Image(systemName: "xmark.circle")
                                        .foregroundColor(.red)
                                }
                            }
                        }
                    }
                    .disabled(mgr.eu1running || mgr.eu2running || mgr.eu1progress+mgr.eu2progress == 2)
                } footer: {
                    Text("Enables installing of EU/Japan Marketplace apps.")
                }.laraCardRow()
                .disabled(isdebugged() || mgr.rcrunning || !mgr.rcready)
            }
            
            Section {
                Button {
                    if mgr.ytProc == nil {
                        mgr.ytProc = RemoteCall(process: "youtube", useMigFilterBypass: false)
                    }
                    if let yt = mgr.ytProc {
                        youtube_tweak(yt)
                    } else {
                        mgr.logmsg("(rc) youtube remote call failed")
                    }
                } label: {
                    Text("Generic Youtube Tweaks")
                }
                .disabled(!mgr.rcready)
            }.laraCardRow()
            
            Section {
                Button {
                    _ = mgr.rccall(name: "exit", args: [0], timeout: 100)
                } label: {
                    Text("Respring")
                }
                .disabled(!mgr.rcready)
            } header: {
                Text("Tools")
            }.laraCardRow()
            
            Section {
                TextField("Process name", text: $customProcessName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                HStack {
                    TextField("Function (symbol or 0xaddr)", text: $customFunctionName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .lineLimit(1)
                    
                    TextEditor(text: $customArgsText)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                Stepper(value: $customTimeoutMs, in: 10...5000, step: 10) {
                    HStack {
                        Text("Timeout")
                        Spacer()
                        Text("\(customTimeoutMs) ms")
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                }

                Toggle("MIG filter bypass", isOn: $customMigBypass)

                Button {
                    run("Custom RemoteCall \(customProcessName):\(customFunctionName)") {
                        let process = customProcessName.trimmingCharacters(in: .whitespacesAndNewlines)
                        let function = customFunctionName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !process.isEmpty else { return "custom: missing process name" }
                        guard !function.isEmpty else { return "custom: missing function name" }

                        let (args, parseError) = parseRemoteCallArgs(customArgsText)
                        if let parseError {
                            return "custom: args parse error: \(parseError)"
                        }

                        let ptr: UnsafeMutableRawPointer?
                        if let addr = parseAddress(function) {
                            ptr = UnsafeMutableRawPointer(bitPattern: UInt(addr))
                        } else {
                            let RTLD_DEFAULT = UnsafeMutableRawPointer(bitPattern: -2)
                            ptr = function.withCString { dlsym(RTLD_DEFAULT, $0) }
                        }

                        guard let ptr else {
                            return "custom: failed to resolve \(function)"
                        }

                        guard let proc = RemoteCall(process: process, useMigFilterBypass: customMigBypass) else {
                            return "custom: RemoteCall init failed for \(process)"
                        }
                        defer { proc.destroy() }

                        var argsCopy = args
                        let ret = function.withCString { (cName: UnsafePointer<CChar>) -> UInt64 in
                            UInt64(argsCopy.withUnsafeMutableBufferPointer { buffer in
                                proc.doStable(
                                    withTimeout: Int32(customTimeoutMs),
                                    functionName: UnsafeMutablePointer(mutating: cName),
                                    functionPointer: ptr,
                                    args: buffer.baseAddress,
                                    argCount: UInt(args.count)
                                )
                            })
                        }

                        let err = proc.lastError ?? ""
                        let suffix = err.isEmpty ? "" : " (err: \(err))"
                        return "custom: \(process) \(function)(\(args.count) args) -> 0x\(String(ret, radix: 16)) / \(ret)\(suffix)"
                    } onComplete: { msg in
                        self.customLastResult = msg
                    }
                } label: {
                    Text("Call")
                }

                if !customLastResult.isEmpty {
                    Text(customLastResult)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                }
            } header: {
                Text("Custom RemoteCall")
            } footer: {
                Text("Calls a symbol (via dlsym) or an absolute address. Numeric args are passed as x0-x7 then stack.")
            }.laraCardRow()
            .disabled(!mgr.rcready || running)

        }
        .navigationTitle(Text("Tweaks"))
        .onDisappear {
            if freakyrunning, let proc = mgr.sbProc {
                stopfreakydog(proc)
            }
        }
    }

    // MARK: - Larp-derived customization (Better lara-f2)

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
            Text(L("Fill whole screen spawns flakes throughout the screen; turn it off for snowfall from the top. Snow does not block touches. Apply, then return Home."))
        }.laraCardRow()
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
            Text(L("Animated lock-screen characters with optional seconds and adjustable size, position, and tint. Keeps your date. Turn on, then lock the phone."))
        }.laraCardRow()
        .disabled(!mgr.rcready || running)
    }

    private var gravitySection: some View {
        Section {
            Button(L("Arm Shake Toggle")) {
                profileStore.update { $0.gravityShakeEnabled = true }
                run("Shake Toggle") { lara_live_gravity_toggle(mgr.sbProc) ?? "No result" }
            }
            Button(L("Restore Icons")) {
                profileStore.update { $0.gravityShakeEnabled = false }
                run("Restore Icons") { lara_live_gravity(mgr.sbProc, false, 1.0, 0.35) ?? "No result" }
            }
        } header: {
            HeaderLabel(text: "Gravity", icon: "arrow.down.to.line")
        } footer: {
            Text(L("Arm Shake Toggle to drop and smoothly restore icons with separate shakes. Wait a second between shakes. Restore Icons turns off physics and motion monitoring."))
        }.laraCardRow()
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
        }.laraCardRow()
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
            Text(L("Choose the glow color, softness, and intensity. Keep glow visible maintains the effect while the Island changes shape."))
        }.laraCardRow()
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
            Text(L("Formats with seconds refresh every second in SpringBoard. Turn off to stop the timer and return the original format."))
        }.laraCardRow()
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
            homeSnowResult = isRemoteCallFailure(result) ? "Could not update the snow." : enabled ? "Snow applied. Return Home." : "Snow removed."
        }
    }

    private func applyAnimeClock(enabled: Bool) {
        let height = 92.0 * animeClockScale
        let tint: String? = animeClockTintEnabled ? animeClockTintHex : nil
        run(enabled ? "Anime Clock" : "Restore Clock") {
            lara_flexclock(mgr.sbProc, enabled, animeClockAnimated, height, animeClockOffset, tint, animeClockSeconds) ?? "Anime Clock: failed to apply."
        } onComplete: { result in
            animeClockResult = isRemoteCallFailure(result) ? "Could not update the clock." : enabled ? "Clock applied." : "Stock clock restored."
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
            statusColorsResult = isRemoteCallFailure(result) ? "Could not update the colors." : enabled ? "Colors applied to SpringBoard." : "System colors restored."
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
                if self.isRemoteCallFailure(result) {
                    Alertinator.shared.alert(title: LF("%@ Failed", name), body: result)
                }
                self.running = false
            }
        }
    }

    private func isRemoteCallFailure(_ result: String) -> Bool {
        let lowercased = result.lowercased()
        return lowercased.contains("-> -1") ||
            lowercased.contains("-> failed") ||
            lowercased.contains(": failed") ||
            lowercased.contains("failed to")
    }

    private func togglefreakydog() {
        guard mgr.rcready, let proc = mgr.sbProc else { return }

        if freakyrunning {
            stopfreakydog(proc)
            return
        }

        let view = enable_freaky_dog_overlay(proc)
        guard view != 0 else {
            mgr.logmsg("(rc) enable_freaky_dog_overlay() failed")
            return
        }

        let seq = freakyseq + 1
        freakyseq = seq
        freakyrunning = true
        mgr.logmsg("(rc) enable_freaky_dog_overlay() -> 0x\(String(view, radix: 16))")

        let screen = UIScreen.main.bounds
        let maxw = max(Int(screen.width), 200)
        let maxh = max(Int(screen.height), 300)

        DispatchQueue.global(qos: .userInitiated).async {
            while true {
                let shouldcontinue = DispatchQueue.main.sync { () -> Bool in
                    self.freakyrunning && self.freakyseq == seq && self.mgr.rcready && self.mgr.sbProc != nil
                }
                if !shouldcontinue {
                    break
                }

                let size = Int.random(in: 110...220)
                let x = Int.random(in: 0...max(maxw - size, 0))
                let y = Int.random(in: 40...max(maxh - size, 40))
                let result = move_freaky_dog_overlay(proc, view, Int32(x), Int32(y), Int32(size), Int32(size))
                if result != 0 {
                    DispatchQueue.main.async {
                        self.mgr.logmsg("(rc) move_freaky_dog_overlay() failed: \(result)")
                        self.stopfreakydog(proc)
                    }
                    break
                }

                usleep(UInt32.random(in: 25000...90000))
            }
        }
    }

    private func stopfreakydog(_ proc: RemoteCall) {
        freakyrunning = false
        freakyseq += 1
        let result = disable_freaky_dog_overlay(proc)
        mgr.logmsg("(rc) disable_freaky_dog_overlay() -> \(result)")
    }

    private func parseRemoteCallArgs(_ text: String) -> (args: [UInt64], error: String?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], nil) }

        let separators = CharacterSet(charactersIn: ", \t\r\n")
        let tokens = trimmed
            .components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var out: [UInt64] = []
        out.reserveCapacity(tokens.count)

        for token in tokens {
            if let value = parseUInt64OrInt64BitPattern(token) {
                out.append(value)
            } else {
                return ([], "bad token '\(token)'")
            }
        }

        return (out, nil)
    }

    private func parseUInt64OrInt64BitPattern(_ token: String) -> UInt64? {
        if token.hasPrefix("-") {
            let rest = String(token.dropFirst())
            if rest.lowercased().hasPrefix("0x") {
                let hex = String(rest.dropFirst(2))
                guard let magnitude = UInt64(hex, radix: 16) else { return nil }
                let signed = -Int64(bitPattern: magnitude)
                return UInt64(bitPattern: signed)
            } else {
                guard let signed = Int64(rest) else { return nil }
                return UInt64(bitPattern: -signed)
            }
        }

        if token.lowercased().hasPrefix("0x") {
            return UInt64(token.dropFirst(2), radix: 16)
        }

        return UInt64(token)
    }

    private func parseAddress(_ functionField: String) -> UInt64? {
        let s = functionField.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.lowercased().hasPrefix("0x") else { return nil }
        guard let value = UInt64(s.dropFirst(2), radix: 16) else { return nil }
        guard value <= UInt64(UInt.max) else { return nil }
        return value
    }
}
