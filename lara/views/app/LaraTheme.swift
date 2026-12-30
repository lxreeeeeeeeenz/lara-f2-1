//
//  LaraTheme.swift
//  Better lara-f2
//
//  Shared visual language for the redesigned UI:
//  lively animated purple aurora background, native Liquid Glass surfaces.
//

import SwiftUI
import UIKit
import ObjectiveC.runtime

enum LaraTheme {
    static let accent = Color(red: 0.62, green: 0.35, blue: 0.95)
    static let accentPurple = Color(red: 0.45, green: 0.20, blue: 0.72)
    static let progressLight = Color(red: 0.55, green: 0.27, blue: 0.86)
    static let progressDark = Color(red: 0.38, green: 0.15, blue: 0.64)
    static let danger = Color(red: 0.93, green: 0.31, blue: 0.29)
    static let dangerDark = Color(red: 0.78, green: 0.20, blue: 0.21)
    static let rowBackground = Color.white.opacity(0.055)
    static let cardBackground = Color.white.opacity(0.04)
    static let cardStroke = Color.white.opacity(0.085)
}

// MARK: - Animated Background

/// Three clearly drifting aurora blobs on a deep purple/black canvas.
/// `TimelineView` drives position and scale; inactive tabs pause their
/// timeline so only the visible screen animates.
struct LaraAnimatedBackground: View {
    var isActive: Bool = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isActive)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                let w = max(geo.size.width, 1)
                let h = max(geo.size.height, 1)
                let span = max(w, h)

                ZStack {
                    Color.black

                    LinearGradient(
                        colors: [
                            Color(red: 0.11, green: 0.03, blue: 0.20),
                            Color.black,
                            Color(red: 0.10, green: 0.03, blue: 0.18)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    blob(
                        color: Color(red: 0.33, green: 0.10, blue: 0.54),
                        opacity: 0.85,
                        diameter: span * (1.02 + CGFloat(sin(t * 0.42)) * 0.05),
                        x: w * 0.06 + CGFloat(sin(t * 0.62)) * w * 0.30,
                        y: h * 0.10 + CGFloat(cos(t * 0.51)) * h * 0.16
                    )

                    blob(
                        color: Color(red: 0.37, green: 0.11, blue: 0.52),
                        opacity: 0.72,
                        diameter: span * (0.94 + CGFloat(cos(t * 0.37)) * 0.05),
                        x: w * 0.94 + CGFloat(cos(t * 0.57)) * w * 0.26,
                        y: h * 0.70 + CGFloat(sin(t * 0.66)) * h * 0.18
                    )

                    blob(
                        color: Color(red: 0.24, green: 0.07, blue: 0.45),
                        opacity: 0.68,
                        diameter: span * (0.88 + CGFloat(sin(t * 0.33 + 1.2)) * 0.06),
                        x: w * 0.36 + CGFloat(sin(t * 0.47 + 1.7)) * w * 0.30,
                        y: h * 0.46 + CGFloat(cos(t * 0.59 + 0.9)) * h * 0.22
                    )

                    LinearGradient(
                        colors: [
                            Color.black.opacity(0.30),
                            Color.clear,
                            Color.black.opacity(0.42)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .frame(width: w, height: h)
            }
        }
        .ignoresSafeArea()
    }

    private func blob(color: Color, opacity: Double, diameter: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Circle()
            .fill(
                RadialGradient(
                    gradient: Gradient(stops: [
                        .init(color: color.opacity(opacity), location: 0.0),
                        .init(color: color.opacity(opacity * 0.66), location: 0.36),
                        .init(color: color.opacity(opacity * 0.20), location: 0.68),
                        .init(color: color.opacity(0.0), location: 1.0)
                    ]),
                    center: .center,
                    startRadius: 0,
                    endRadius: diameter * 0.5
                )
            )
            .frame(width: diameter, height: diameter)
            .position(x: x, y: y)
    }
}

/// Puts the animated aurora behind a tab's content. The background lives
/// inside each tab so it stays visible behind native TabView and pushed
/// NavigationStack screens, while inactive tabs pause their timeline.
struct LaraBackgroundScreen<Content: View>: View {
    let isActive: Bool
    @ViewBuilder let content: () -> Content

    init(isActive: Bool, @ViewBuilder content: @escaping () -> Content) {
        self.isActive = isActive
        self.content = content
    }

    var body: some View {
        ZStack {
            LaraAnimatedBackground(isActive: isActive)
            content()
        }
    }
}

// MARK: - Transparent Navigation / Hosting Chrome

/// SwiftUI's UINavigationController / UIHostingController views default to an
/// opaque system background on iOS 26, which covered our shared animated
/// aurora on every pushed screen. Clearing them once at launch lets the tab's
/// `LaraBackgroundScreen` show through Settings, Tweaks and all pushed views.
enum LaraChrome {
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        let cls: AnyClass = UIViewController.self
        guard let original = class_getInstanceMethod(cls, #selector(UIViewController.viewDidLoad)),
              let replacement = class_getInstanceMethod(cls, #selector(UIViewController.lara_viewDidLoadClear))
        else { return }
        method_exchangeImplementations(original, replacement)

        UITableViewCell.appearance().backgroundColor = .clear
    }
}

extension UIViewController {
    @objc func lara_viewDidLoadClear() {
        // Swizzled: this call invokes the original -viewDidLoad.
        self.lara_viewDidLoadClear()
        let className = String(describing: type(of: self))
        if className.contains("HostingController") || self is UINavigationController || self is UITabBarController {
            view.backgroundColor = .clear
            view.isOpaque = false
        }
    }
}

// MARK: - Screen / List Theming

struct LaraScreenModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

extension View {
    /// Hides opaque List/grouped backgrounds and nav bar chrome so the shared
    /// animated aurora background shows through on every screen.
    func laraScreen() -> some View {
        modifier(LaraScreenModifier())
    }

    /// Translucent glass row background applied to each Section so every
    /// screen shares the same block style (headers stay plain text).
    func laraCardRow() -> some View {
        self
            .listRowBackground(Color.white.opacity(0.07))
            .listRowSeparatorTint(Color.white.opacity(0.08))
    }
}

// MARK: - Native Liquid Glass Helpers

extension View {
    /// Native Liquid Glass capsule button (iOS 26+), full width.
    func laraGlassProminentButton(tint: Color = LaraTheme.danger) -> some View {
        self
            .buttonStyle(.glassProminent)
            .tint(tint)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
    }

    func laraGlassButton() -> some View {
        self
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
    }
}
