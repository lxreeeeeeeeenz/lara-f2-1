//
//  DeviceReportView.swift
//  lara
//
//  Shareable diagnostics for Better lara-f2: device identity, profile state,
//  runtime/RemoteCall state, and the relevant tail of lara.log.
//

import SwiftUI
import UIKit
import Darwin

struct DeviceReportView: View {
    @ObservedObject private var mgr = laramgr.shared
    @State private var report: String = ""
    @State private var copied = false

    var body: some View {
        List {
            Section {
                Button {
                    generate()
                } label: {
                    Label(L("Refresh Report"), systemImage: "arrow.clockwise")
                }
                Button {
                    UIPasteboard.general.string = report
                    copied = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    Label(copied ? L("Report copied to clipboard") : L("Copy Report"),
                          systemImage: copied ? "checkmark.circle.fill" : "doc.on.doc")
                }
                ShareLink(item: report) {
                    Label(L("Share Report"), systemImage: "square.and.arrow.up")
                }
            } header: {
                Text(L("Device Report"))
            } footer: {
                Text("Attach this report when asking for help with a device or build. It contains no Apple ID or password.")
            }
            .laraCardRow()

            Section {
                ScrollView {
                    Text(report.isEmpty ? "…" : report)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                }
                .frame(minHeight: 260)
            } header: {
                Text("Report")
            }
            .laraCardRow()
        }
        .laraScreen()
        .navigationTitle(L("Device Report"))
        .onAppear {
            if report.isEmpty { generate() }
        }
    }

    private func generate() {
        report = DeviceReportBuilder.build(mgr: mgr)
    }
}

enum DeviceReportBuilder {
    static func build(mgr: laramgr) -> String {
        let info = Bundle.main.infoDictionary
        let appName = (info?["CFBundleDisplayName"] as? String) ?? "Better lara-f2"
        let appVersion = (info?["CFBundleShortVersionString"] as? String) ?? "?"
        let appBuild = (info?["CFBundleVersion"] as? String) ?? "?"
        let machine = sysctlString("hw.machine")
        let osVersion = sysctlString("kern.osversion")
        let osBuild = sysctlString("kern.osversion")
        let cpuRaw = sysctlUInt32("hw.cpusubtype")
        let cpuBase = cpuRaw & ~UInt32(0xff000000)
        let x1 = lara_cpu_is_arm64e_x1()
        let pac = is_pac_supported()

        var lines: [String] = []
        lines.append("=== Better lara-f2 Device Report ===")
        lines.append("generated: \(ISO8601DateFormatter().string(from: Date()))")
        lines.append("app: \(appName) \(appVersion) (build \(appBuild))")
        lines.append("device: \(machine)  os: \(osVersion) (\(osBuild))")
        lines.append(String(format: "cpusubtype: raw=0x%x base=%u x1=%d pac=%d", cpuRaw, cpuBase, x1 ? 1 : 0, pac ? 1 : 0))
        lines.append("")

        lines.append("--- Profile ---")
        lines.append("device_machine: \(cString(lara_profile_current_machine()))")
        lines.append("device_build: \(cString(lara_profile_current_build()))")
        lines.append("profile_ready: \(lara_profile_ready() ? 1 : 0)")
        lines.append("profile_selected_machine: \(cString(lara_profile_selected_machine()))")
        lines.append("profile_selected_build: \(cString(lara_profile_selected_build()))")
        lines.append("profile_selected_source: \(cString(lara_profile_selected_source()))")
        lines.append("profile_va_bits: \(lara_profile_va_bits()) wide_va: \(lara_profile_is_wide_va() ? 1 : 0)")
        lines.append("profile_last_error: \(cString(lara_profile_last_error()))")
        if let inv = lara_profile_invariants_error() {
            lines.append("profile_invariants_error: \(String(cString: inv))")
        } else {
            lines.append("profile_invariants_error: -")
        }
        lines.append("")

        lines.append("--- Runtime ---")
        lines.append("exploit: ready=\(mgr.dsready ? 1 : 0) running=\(mgr.dsrunning ? 1 : 0) attempted=\(mgr.dsattempted ? 1 : 0) failed=\(mgr.dsfailed ? 1 : 0)")
        lines.append("profileReady: \(mgr.profileReady ? 1 : 0) mteSafeMode: \(mgr.mteSafeMode ? 1 : 0) mteDegradedMode: \(mgr.mteDegradedMode ? 1 : 0)")
        lines.append("vfs: ready=\(mgr.vfsready ? 1 : 0) failed=\(mgr.vfsfailed ? 1 : 0)  sbx: ready=\(mgr.sbxready ? 1 : 0) failed=\(mgr.sbxfailed ? 1 : 0)")
        lines.append("rc: ready=\(mgr.rcready ? 1 : 0) running=\(mgr.rcrunning ? 1 : 0) failed=\(mgr.rcfailed ? 1 : 0)")
        lines.append("rc_last_error: \(mgr.rcLastError ?? "-")")
        lines.append("ds_status: \(mgr.dsstatus)")
        lines.append("libkrw: stable_carrier=\(krw_stable_carrier_active()) mte_carrier_only=\(krw_mte_carrier_only()) mte_degraded=\(krw_mte_degraded_mode())")
        lines.append("terminus: ready=\(krw_terminus_runtime_ready()) direct=\(krw_terminus_direct_mode()) bulk_active=\(krw_terminus_bulk_active())")
        lines.append("")

        lines.append("--- Log excerpt ---")
        lines.append(logExcerpt())
        return lines.joined(separator: "\n")
    }

    private static func cString(_ p: UnsafePointer<CChar>!) -> String {
        guard let p else { return "" }
        return String(cString: p)
    }

    private static func sysctlString(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "?" }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return "?" }
        return String(cString: buf)
    }

    private static func sysctlUInt32(_ name: String) -> UInt32 {
        var value: UInt32 = 0
        var size = MemoryLayout<UInt32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return 0 }
        return value
    }

    private static func logExcerpt() -> String {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("lara.log")
        var raw = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        if raw.isEmpty {
            raw = globallogger.logs.joined(separator: "\n")
        }
        guard !raw.isEmpty else { return "(no log available)" }

        let allLines = raw.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let markers = [
            "(offs)", "[mte_fix]", "[libkrw]", "[terminus]", "(rc.term)", "(rc)",
            "[lifecycle]", "[run]", "[SBX]", "[VFS]", "[OTA]", "[selftest]",
            "cache shift", "shared page", "PTOV", "KRW_ERROR", "PANIC", "panic",
            "ERROR", "failed", "unsupported", "profile", "Profile"
        ]
        let interesting = allLines.filter { line in
            markers.contains { line.contains($0) }
        }
        var out: [String] = []
        if !interesting.isEmpty {
            out.append("--- relevant lines (last 220) ---")
            out.append(contentsOf: interesting.suffix(220))
        }
        out.append("--- tail (last 60 lines) ---")
        out.append(contentsOf: allLines.suffix(60))
        var result = out.joined(separator: "\n")
        if result.count > 28_000 {
            result = String(result.suffix(28_000))
            result = "…(truncated)…\n" + result
        }
        return result
    }
}
