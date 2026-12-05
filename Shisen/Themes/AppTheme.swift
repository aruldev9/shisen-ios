// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/util/AnimeThemeManager.java
//
// The Android app has 5 visual themes; colors below are the exact values
// from AnimeThemeManager (accent / secondary / background / surface / deep).

import SwiftUI

/// One visual theme. Mirrors `AnimeThemeManager` theme keys + colors.
struct AppTheme: Identifiable, Hashable {
    var id: String { key }
    var key: String
    var displayName: String
    var accent: Color
    var secondary: Color
    var background: Color
    var surface: Color
    var deep: Color

    static let shinkai = AppTheme(
        key: "shinkai", displayName: "Twilight Shinkai",
        accent: Color(hex: 0xFFF59E0B), secondary: Color(hex: 0xFFFBBF24),
        background: Color(hex: 0xFF191C22), surface: Color(hex: 0xFF2E3440),
        deep: Color(hex: 0xFF111317))

    static let aincrad = AppTheme(
        key: "aincrad", displayName: "Aincrad Night",
        accent: Color(hex: 0xFF38BDF8), secondary: Color(hex: 0xFF818CF8),
        background: Color(hex: 0xFF10162A), surface: Color(hex: 0xFF233252),
        deep: Color(hex: 0xFF0A0D18))

    static let sakura = AppTheme(
        key: "sakura", displayName: "Sakura Blossom",
        accent: Color(hex: 0xFFFB7185), secondary: Color(hex: 0xFFFDA4AF),
        background: Color(hex: 0xFF1C1226), surface: Color(hex: 0xFF381D47),
        deep: Color(hex: 0xFF0F0815))

    static let cyber = AppTheme(
        key: "cyber", displayName: "Cyber Neo-Tokyo",
        accent: Color(hex: 0xFF00F0FF), secondary: Color(hex: 0xFFA855F7),
        background: Color(hex: 0xFF0E1424), surface: Color(hex: 0xFF1E2C4A),
        deep: Color(hex: 0xFF060810))

    static let ghibli = AppTheme(
        key: "ghibli", displayName: "Ghibli Forest Night",
        accent: Color(hex: 0xFF10B981), secondary: Color(hex: 0xFF34D399),
        background: Color(hex: 0xFF0E211E), surface: Color(hex: 0xFF1B3D37),
        deep: Color(hex: 0xFF06100E))

    static let all: [AppTheme] = [shinkai, aincrad, sakura, cyber, ghibli]
    static let `default` = shinkai

    /// All five themes are dark themes (matching the Android originals).
    var isDark: Bool { true }
}

/// Observable theme state (persisted like Android's `menatap_theme_prefs`).
@MainActor
final class ThemeManager: ObservableObject {
    static let shared = ThemeManager()

    @Published var current: AppTheme {
        didSet { UserDefaults.standard.set(current.key, forKey: Self.keyCurrentTheme) }
    }

    /// Alias used by SettingsView.
    var currentTheme: AppTheme { current }

    func setTheme(_ theme: AppTheme) { current = theme }

    static let keyCurrentTheme = "current_anime_theme"

    init() {
        let key = UserDefaults.standard.string(forKey: Self.keyCurrentTheme) ?? AppTheme.default.key
        current = AppTheme.all.first(where: { $0.key == key }) ?? AppTheme.default
    }
}

extension Color {
    /// Color from a 0xAARRGGBB integer (Android color int format).
    init(hex: UInt32) {
        let a = Double((hex >> 24) & 0xFF) / 255.0
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

// MARK: - Liquid Glass View Modifiers (iOS 17+ compatible)

extension View {
    /// Efek kapsul Liquid Glass: material kaca bening + kilau tepi gradasi
    /// putih + bayangan halus (kompatibel iOS 17+ tanpa butuh iOS 26 SDK).
    func liquidGlassCapsule(tint: Color? = nil, borderOpacity: Double = 0.32) -> some View {
        self
            .background {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay {
                        if let tint {
                            Capsule().fill(tint.opacity(0.22))
                        }
                    }
            }
            .overlay {
                Capsule()
                    .stroke(
                        LinearGradient(
                            colors: [
                                .white.opacity(borderOpacity),
                                .white.opacity(borderOpacity * 0.28),
                                .white.opacity(borderOpacity * 0.58)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: .black.opacity(0.28), radius: 10, y: 5)
    }

    /// Efek lingkaran Liquid Glass untuk tombol ikon (Play, Back, PiP, dll).
    func liquidGlassCircle(tint: Color? = nil, borderOpacity: Double = 0.32) -> some View {
        self
            .background {
                Circle()
                    .fill(.ultraThinMaterial)
                    .overlay {
                        if let tint {
                            Circle().fill(tint.opacity(0.24))
                        }
                    }
            }
            .overlay {
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [
                                .white.opacity(borderOpacity),
                                .white.opacity(borderOpacity * 0.25),
                                .white.opacity(borderOpacity * 0.55)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: .black.opacity(0.28), radius: 8, y: 4)
    }

    /// Efek kartu Liquid Glass dengan sudut membulat.
    func liquidGlassCard(cornerRadius: CGFloat = 16, tint: Color? = nil) -> some View {
        self
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        if let tint {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(tint.opacity(0.16))
                        }
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [
                                .white.opacity(0.28),
                                .white.opacity(0.08),
                                .white.opacity(0.18)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
    }
}
