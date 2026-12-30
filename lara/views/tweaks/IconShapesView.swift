import SwiftUI

struct IconShapesView: View {
    @ObservedObject var mgr: laramgr
    @ObservedObject private var profileStore = TweakProfileStore.shared
    @AppStorage("iconShapeSelection") private var shape = 0
    @State private var running = false
    @State private var status = ""

    var body: some View {
        List {
            Section {
                ForEach(0..<3) { option in
                    Button {
                        shape = option
                    } label: {
                        HStack {
                            Label(["Circle", "Heart", "Triple Drop"][option],
                                  systemImage: ["circle.fill", "heart.fill", "drop.fill"][option])
                            Spacer()
                            if shape == option { Image(systemName: "checkmark") }
                        }
                    }
                }
                if profileStore.profile.iconShapesEnabled {
                    HStack {
                        Text(L("Saved in profile"))
                        Spacer()
                        Text(["Circle", "Heart", "Triple Drop"][max(0, min(2, shape))])
                            .foregroundColor(.green)
                    }
                    .font(.footnote)
                }
                Button("Apply Icon Shape") { apply(enabled: true) }
                    .disabled(!mgr.rcready || running)
                Button("Restore Original Shapes") { apply(enabled: false) }
                    .disabled(!mgr.rcready || running)
                if running { ProgressView() }
            } header: {
                HeaderLabel(text: "Icon Shapes", icon: "square.on.circle")
            } footer: {
                Text("Clips the artwork of loaded SpringBoard icons. Labels and badges stay outside the mask. New pages or recreated icons may need another Apply. Restore returns the previous masks; respring also clears the effect.")
            }.laraCardRow()
            if !status.isEmpty {
                Section { Text(status).font(.footnote).textSelection(.enabled) }.laraCardRow()
            }
        }
        .navigationTitle("Icon Shapes")
    }

    private func apply(enabled: Bool) {
        running = true
        let selected = Int32(shape)
        var result = "Icon shapes: no result."
        CyanideHomeRuntime.runSpringBoard(mgr, name: enabled ? "Icon Shapes" : "Restore Icon Shapes") {
            result = lara_icon_shapes(mgr.sbProc, enabled, selected) ?? result
            return result.contains("mask applied") || result == "Original icon shapes restored."
        } completion: { ok in
            running = false
            if ok {
                profileStore.update { $0.iconShapesEnabled = enabled }
            }
            status = ok || result != "Icon shapes: no result." ? result : "Initialize RemoteCall on SpringBoard first."
            mgr.logmsg(result)
        }
    }
}
