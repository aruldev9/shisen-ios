// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/util/AppSettings.java

import Foundation

/// App preferences. Mirrors `AppSettings.java` (same keys and defaults).
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var safeMode: Bool {
        didSet { defaults.set(safeMode, forKey: Self.keySafeMode) }
    }
    @Published var hapticEnabled: Bool {
        didSet { defaults.set(hapticEnabled, forKey: Self.keyHapticEnabled) }
    }
    /// Default subtitle language: "id" (Indonesian), "en", or "off".
    @Published var defaultSubtitleLang: String {
        didSet { defaults.set(defaultSubtitleLang, forKey: Self.keyDefaultSubLang) }
    }
    /// Player: auto-skip OP/ED (Android: `menatap_player_prefs` autoSkip).
    @Published var autoSkipEnabled: Bool {
        didSet { defaults.set(autoSkipEnabled, forKey: Self.keyAutoSkip) }
    }
    /// Player: default playback speed.
    @Published var playbackSpeed: Double {
        didSet { defaults.set(playbackSpeed, forKey: Self.keyPlaybackSpeed) }
    }
    /// Subtitle font size in points (Android: 14sp–25sp on mobile).
    @Published var subtitleFontSize: Double {
        didSet { defaults.set(subtitleFontSize, forKey: Self.keySubtitleFontSize) }
    }
    /// Subtitle timing offset in milliseconds.
    @Published var subtitleOffsetMs: Int64 {
        didSet { defaults.set(subtitleOffsetMs, forKey: Self.keySubtitleOffset) }
    }
    /// Subtitle background pill on/off (Android: tvSubtitles background).
    @Published var subtitleBackgroundEnabled: Bool {
        didSet { defaults.set(subtitleBackgroundEnabled, forKey: Self.keySubtitleBackground) }
    }

    static let keySafeMode = "safe_mode_enabled"
    static let keyHapticEnabled = "haptic_enabled"
    static let keyDefaultSubLang = "pref_default_sub_lang"
    static let keyAutoSkip = "player_autoskip_enabled"
    static let keyPlaybackSpeed = "player_playback_speed"
    static let keySubtitleFontSize = "subtitle_font_size"
    static let keySubtitleOffset = "subtitle_offset_ms"
    static let keySubtitleBackground = "subtitle_background_enabled"

    static let subLangID = "id"
    static let subLangEN = "en"
    static let subLangOff = "off"

    /// Adult tags filtered when Safe Mode is on (same list as Android).
    static let adultTags: Set<String> = [
        "ecchi", "erotica", "magical-sex-shift", "sexual-violence", "nudity",
    ]

    private let defaults = UserDefaults.standard

    init() {
        safeMode = defaults.object(forKey: Self.keySafeMode) as? Bool ?? true
        hapticEnabled = defaults.object(forKey: Self.keyHapticEnabled) as? Bool ?? true
        defaultSubtitleLang = defaults.string(forKey: Self.keyDefaultSubLang) ?? Self.subLangID
        autoSkipEnabled = defaults.object(forKey: Self.keyAutoSkip) as? Bool ?? true
        playbackSpeed = defaults.object(forKey: Self.keyPlaybackSpeed) as? Double ?? 1.0
        subtitleFontSize = defaults.object(forKey: Self.keySubtitleFontSize) as? Double ?? 18.0
        subtitleOffsetMs = defaults.object(forKey: Self.keySubtitleOffset) as? Int64 ?? 0
        subtitleBackgroundEnabled = defaults.object(forKey: Self.keySubtitleBackground) as? Bool ?? true
    }

    // MARK: - Safe mode (mirrors AppSettings.isSafeQuery / isSafeAnime)

    static func isSafeQuery(_ query: String, safeMode: Bool) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Hentai is always blocked regardless of Safe Mode.
        if q.contains("hentai") { return false }
        if safeMode {
            for tag in adultTags where q.contains(tag) { return false }
        }
        return true
    }

    static func isSafeAnime(_ anime: Anime, safeMode: Bool) -> Bool {
        if anime.genres.contains(where: { $0.trimmingCharacters(in: .whitespaces).lowercased() == "hentai" }) {
            return false
        }
        let t = anime.title.lowercased()
        let s = anime.slug.lowercased()
        if t.contains("hentai") || s.contains("hentai") { return false }
        if !safeMode { return true }
        if anime.isAdult { return false }
        for genre in anime.genres where adultTags.contains(genre.trimmingCharacters(in: .whitespaces).lowercased()) {
            return false
        }
        for tag in adultTags where t.contains(tag) || s.contains(tag) { return false }
        return true
    }

    func filterSafe(_ list: [Anime]) -> [Anime] {
        list.filter { Self.isSafeAnime($0, safeMode: safeMode) }
    }
}
