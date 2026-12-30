//
//  CylinderReapplyView.swift
//  lara-f2 — Cylinder port (MIT, ryannair05/Cylinder-Reborn)
//
//  The one-tap button and its progress, shared by lara's first page, the
//  Cylinder page and the SpringBoard page.
//

import SwiftUI

struct CylinderReapplyRow: View {
    @ObservedObject var mgr: laramgr
    @ObservedObject private var runner = CylinderRunner.shared
    var title = "Reapply Cylinder"
    var enabled = true
    @State private var confirmRestart = false

    var body: some View {
        Button {
            if runner.needsRestart(mgr) { confirmRestart = true } else { runner.start(mgr) }
        } label: {
            HStack {
                Label(L(title), systemImage: "arrow.clockwise.circle")
                Spacer()
                if runner.step.busy { ProgressView().controlSize(.small) }
            }
        }
        .disabled(!enabled || runner.step.busy || mgr.dsrunning || mgr.rcrunning || (!mgr.dsready && !mgr.profileReady))
        .confirmationDialog(L("Restart the phone first"), isPresented: $confirmRestart, titleVisibility: .visible) {
            Button(L("Run Anyway"), role: .destructive) { runner.start(mgr) }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("lara was closed after running the exploit. Running it again without restarting can reboot the phone."))
        }

        if let status {
            Text(status)
                .font(.footnote)
                .foregroundColor(failed ? .orange : .secondary)
        }
        if case .waiting = runner.step {
            Button(L("Cancel"), role: .cancel) { runner.cancelWait() }
        }
    }

    private var failed: Bool {
        if case .failed = runner.step { return true }
        return false
    }

    private var status: String? {
        switch runner.step {
        case .idle: return nil
        case .waiting(let seconds):
            return seconds > 0 ? LF("Letting SpringBoard settle after the restart: %d s", seconds) : L("Getting ready…")
        case .exploit: return L("Running the exploit… keep lara open")
        case .renewing: return L("Checking access… keep lara open")
        case .connecting: return L("Connecting to SpringBoard… keep lara open")
        case .applying: return L("Applying… keep lara open")
        case .done(let message), .failed(let message): return message
        }
    }
}

/// Section for lara's first page. Hidden until an effect has been chosen.
struct CylinderReapplySection: View {
    @ObservedObject var mgr: laramgr
    @State private var chosen = false

    var body: some View {
        Group {
            if chosen {
                Section(header: HeaderLabel(text: "Cylinder", icon: "circle.dashed"),
                        footer: Text(L("Runs the exploit, connects to SpringBoard and applies your saved effects. Use it after a restart or respring."))) {
                    CylinderReapplyRow(mgr: mgr)
                }.laraCardRow()
            }
        }
        .onAppear {
            let prefs = CylinderPrefs()
            chosen = prefs.enabled && !prefs.selected.isEmpty
        }
    }
}
