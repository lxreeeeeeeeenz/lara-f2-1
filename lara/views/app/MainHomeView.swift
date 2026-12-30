//
//  MainHomeView.swift
//  Better lara-f2
//
//  Figma-inspired one-tap main screen:
//  idle -> tap -> exploit -> system -> RemoteCall -> saved tweaks -> done.
//  Uses native iOS 26 Liquid Glass buttons/cards and lively animations.
//

import SwiftUI
import UIKit

struct MainHomeView: View {
    @ObservedObject var mgr: laramgr
    @ObservedObject private var store = TweakProfileStore.shared
    @StateObject private var flow: MainFlowController
    @AppStorage("skipSavedTweaksOnTap") private var skipReapply: Bool = false
    @AppStorage("selectedMethod") private var selectedMethod: method = .hybrid
    @State private var breathe = false

    init(mgr: laramgr) {
        self.mgr = mgr
        _flow = StateObject(wrappedValue: MainFlowController(mgr: mgr))
    }

    private var systemInitialized: Bool {
        guard mgr.dsready else { return false }
        let vfsOK = !(selectedMethod == .vfs || selectedMethod == .hybrid) || mgr.vfsready
        let sbxOK = !(selectedMethod == .sbx || selectedMethod == .hybrid) || mgr.sbxready
        return vfsOK && sbxOK
    }

    private var respringSuggested: Bool {
        let text = [flow.lastError ?? "", mgr.rcLastError ?? "", mgr.sbProc?.lastError ?? ""]
            .joined(separator: " ")
            .lowercased()
        return text.contains("respring") || text.contains("unresolved")
            || text.contains("quarantine") || text.contains("broken at")
    }

    private var showTopRespringButton: Bool {
        switch flow.stage {
        case .idle:
            return true
        case .done:
            return !flow.needsRespring
        case .failed:
            return !respringSuggested
        case .running:
            return false
        }
    }

    private var idleSubtitle: String {
        if systemInitialized {
            return skipReapply
                ? L("Tap to connect RemoteCall")
                : L("Tap to connect RemoteCall and re-apply tweaks")
        }
        if mgr.dsready { return L("Tap to continue setup") }
        return skipReapply
            ? L("Tap to start exploit")
            : L("Tap to start exploit and re-apply tweaks")
    }

    private var systemStatusLine: String {
        if systemInitialized {
            if mgr.rcready { return L("System initialized") + " · " + L("RemoteCall ready") }
            return L("System initialized")
        }
        if mgr.dsready { return L("Exploit active") }
        return L("Starting up")
    }

    private var percentInt: Int {
        Int((flow.progress * 100).rounded())
    }

    var body: some View {
        ZStack {
            if flow.stage == .idle {
                idleLayout
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.96)),
                        removal: .opacity.combined(with: .scale(scale: 1.04))
                    ))
            } else {
                activeLayout
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .move(edge: .bottom)),
                        removal: .opacity.combined(with: .scale(scale: 1.04))
                    ))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.55, dampingFraction: 0.86), value: flow.stage)
        .overlay(alignment: .topTrailing) {
            if showTopRespringButton {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    mgr.respring()
                } label: {
                    Label(L("Respring"), systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .padding(.top, 2)
                .padding(.trailing, 16)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 3.0).repeatForever(autoreverses: true)) {
                breathe = true
            }
            flow.handleForeground(mgr: mgr)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            flow.handleForeground(mgr: mgr)
        }
        .onChange(of: mgr.appInBackground) { inBackground in
            if inBackground {
                flow.handleBackground()
            } else {
                flow.handleForeground(mgr: mgr)
            }
        }
        .onChange(of: mgr.dsready) { ready in
            if ready {
                flow.handleForeground(mgr: mgr)
            }
        }
        .onChange(of: flow.stage) { newStage in
            if newStage != .idle {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }

    // MARK: - Idle

    private var idleLayout: some View {
        VStack(spacing: 0) {
            credit
                .padding(.top, 6)

            Spacer(minLength: 12)

            Button {
                startFlow()
            } label: {
                VStack(spacing: 14) {
                    Text("Better Lara")
                        .font(.system(size: 60, weight: .black, design: .default))
                        .tracking(-1.8)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.white, Color(red: 0.88, green: 0.80, blue: 1.0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .shadow(color: Color(red: 0.48, green: 0.20, blue: 0.80).opacity(breathe ? 0.65 : 0.22),
                                radius: breathe ? 30 : 14)
                        .scaleEffect(breathe ? 1.025 : 0.985)
                        .padding(.horizontal, 8)

                    Text(idleSubtitle)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(.white.opacity(0.62))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(TitleTapButtonStyle())
            .accessibilityLabel(Text("Better Lara"))
            .accessibilityHint(Text(idleSubtitle))

            if systemInitialized || mgr.rcready {
                statusPill
                    .padding(.top, 6)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }

            if let error = flow.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Color(red: 1.0, green: 0.48, blue: 0.44))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 30)
                    .padding(.top, 10)
                    .transition(.opacity)
            }

            Spacer(minLength: 12)

            toggleRow
                .padding(.horizontal, 26)
                .padding(.bottom, 10)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: systemInitialized)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: flow.lastError)
    }

    private func startFlow() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        flow.start(mgr: mgr, store: store, skipReapply: skipReapply)
    }

    private var credit: some View {
        Text("with ❤️ by eld3rly")
            .font(.system(size: 11, weight: .medium))
            .tracking(0.4)
            .foregroundStyle(.white.opacity(0.34))
            .frame(maxWidth: .infinity)
            .accessibilityLabel(Text("with love by eld3rly"))
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(systemInitialized ? LaraTheme.accent : Color.white.opacity(0.55))
                .frame(width: 7, height: 7)
            Text(systemInitialized ? L("System initialized") : L("Exploit active"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.88))
            if systemInitialized {
                Text("·")
                    .foregroundStyle(.white.opacity(0.35))
                Text(mgr.rcready ? L("RemoteCall ready") : L("RemoteCall inactive"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.62))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(
            .regular.tint(LaraTheme.accentPurple.opacity(0.28)),
            in: Capsule()
        )
    }

    private var toggleRow: some View {
        HStack(spacing: 12) {
            Text(L("Don't re-apply tweaks"))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
            Toggle("", isOn: $skipReapply)
                .labelsHidden()
                .tint(LaraTheme.accent)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: Capsule())
        .accessibilityElement(children: .combine)
    }

    // MARK: - Running / Done / Failed

    private var activeLayout: some View {
        VStack(alignment: .leading, spacing: 12) {
            credit
                .padding(.top, 6)

            Text("Better Lara")
                .font(.system(size: 44, weight: .black, design: .default))
                .tracking(-1.3)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 5)
                .padding(.horizontal, 2)

            statusLine

            GlassEffectContainer(spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    logCard
                    bottomAction
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 10)
    }

    private var statusLine: some View {
        HStack(spacing: 7) {
            if flow.isRestoring || mgr.rcrunning {
                ProgressView()
                    .controlSize(.mini)
                    .tint(.white.opacity(0.8))
            } else {
                Circle()
                    .fill(systemInitialized ? LaraTheme.accent : Color.white.opacity(0.55))
                    .frame(width: 7, height: 7)
            }
            Text(systemStatusLine)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.80))
                .lineLimit(1)
            if flow.isRestoring {
                Text("· " + L("Restoring RemoteCall…"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.58))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .glassEffect(.regular.tint(LaraTheme.accentPurple.opacity(0.22)), in: Capsule())
    }

    @ViewBuilder
    private var bottomAction: some View {
        switch flow.stage {
        case .done:
            VStack(spacing: 10) {
                if flow.needsRespring {
                    Button {
                        mgr.respring()
                    } label: {
                        Label(L("Respring"), systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .laraGlassButton()
                }
                Button {
                    flow.deactivate(mgr: mgr)
                } label: {
                    Label(L("Deactivate RemoteCall"), systemImage: "power")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .laraGlassProminentButton(tint: LaraTheme.danger)
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        case .failed:
            VStack(spacing: 10) {
                if respringSuggested {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        mgr.respring()
                    } label: {
                        Label(L("Respring"), systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .laraGlassButton()
                }
                Button {
                    flow.retry(mgr: mgr, store: store, skipReapply: skipReapply)
                } label: {
                    Label(L("Retry"), systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .laraGlassProminentButton(tint: LaraTheme.danger)
                Button {
                    flow.resetToIdle()
                } label: {
                    Text(L("Close"))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .laraGlassButton()
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        case .running, .idle:
            HStack(spacing: 10) {
                ProgressView()
                    .tint(.white.opacity(0.9))
                Text("\(percentInt)%")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: flow.progress))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .glassEffect(.regular, in: Capsule())
            .accessibilityLabel(Text(LF("Working… %d%%", percentInt)))
        }
    }

    private var logCard: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(flow.logs.enumerated()), id: \.offset) { index, line in
                            Text(line)
                                .font(.system(size: 12, weight: .regular, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.84))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .id(index)
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }
                        Color.clear
                            .frame(height: 1)
                            .id("bottom")
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 16)
                    .padding(.bottom, 6)
                }
                .onChange(of: flow.logs.count) { _ in
                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    switch flow.stage {
                    case .running:
                        ProgressView()
                            .tint(.white.opacity(0.85))
                    case .done:
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(LaraTheme.accent)
                    case .failed:
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.orange)
                    case .idle:
                        EmptyView()
                    }
                    Text(flow.statusText.isEmpty ? L("Ready") : flow.statusText)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white.opacity(0.94))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if flow.stage == .running {
                        Text("\(percentInt)%")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: flow.progress))
                            .foregroundStyle(.white.opacity(0.68))
                    }
                }

                if let summary = flow.resultSummary, !summary.isEmpty {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(flow.needsRespring ? Color.orange : Color.white.opacity(0.58))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .transition(.opacity)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [LaraTheme.progressLight, LaraTheme.progressDark],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(4, geo.size.width * CGFloat(min(max(flow.progress, 0), 1))))
                            .shadow(color: LaraTheme.progressLight.opacity(0.45), radius: 5)
                    }
                }
                .frame(height: 4)
                .padding(.horizontal, 18)
                .animation(.linear(duration: 0.12), value: flow.progress)
            }
            .padding(.bottom, 16)
        }
        .frame(maxHeight: .infinity)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .animation(.spring(response: 0.4, dampingFraction: 0.86), value: flow.statusText)
        .animation(.spring(response: 0.4, dampingFraction: 0.86), value: flow.resultSummary)
    }
}


private struct TitleTapButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.965 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.72), value: configuration.isPressed)
    }
}
