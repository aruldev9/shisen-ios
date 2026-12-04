// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/util/AppSettings.java

import Foundation
import Security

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
    @Published var subtitleVerticalPosition: Double {
        didSet { defaults.set(subtitleVerticalPosition, forKey: Self.keySubtitleVerticalPosition) }
    }
    /// Subtitle timing offset in milliseconds.
    @Published var subtitleOffsetMs: Int64 {
        didSet { defaults.set(subtitleOffsetMs, forKey: Self.keySubtitleOffset) }
    }
    /// Subtitle background pill on/off (Android: tvSubtitles background).
    @Published var subtitleBackgroundEnabled: Bool {
        didSet { defaults.set(subtitleBackgroundEnabled, forKey: Self.keySubtitleBackground) }
    }
    @Published var geminiTranslationEnabled: Bool {
        didSet { defaults.set(geminiTranslationEnabled, forKey: Self.keyGeminiTranslationEnabled) }
    }
    @Published var geminiModel: String {
        didSet { defaults.set(geminiModel, forKey: Self.keyGeminiModel) }
    }
    @Published var geminiCustomPrompt: String {
        didSet { defaults.set(geminiCustomPrompt, forKey: Self.keyGeminiCustomPrompt) }
    }

    static let keySafeMode = "safe_mode_enabled"
    static let keyHapticEnabled = "haptic_enabled"
    static let keyDefaultSubLang = "pref_default_sub_lang"
    static let keyAutoSkip = "player_autoskip_enabled"
    static let keyPlaybackSpeed = "player_playback_speed"
    static let keySubtitleFontSize = "subtitle_font_size"
    static let keySubtitleVerticalPosition = "subtitle_vertical_position"
    static let defaultSubtitleVerticalPosition = 0.88
    static let minimumSubtitleVerticalPosition = 0.55
    static let maximumSubtitleVerticalPosition = 0.94
    static let keySubtitleOffset = "subtitle_offset_ms"
    static let keySubtitleBackground = "subtitle_background_enabled"
    static let keyGeminiTranslationEnabled = "gemini_subtitle_translation_enabled"
    static let keyGeminiModel = "gemini_subtitle_model"
    static let keyGeminiCustomPrompt = "gemini_subtitle_custom_prompt"

    static let subLangID = "id"
    static let subLangEN = "en"
    static let subLangOff = "off"
    static let defaultGeminiModel = "gemini-3.1-flash-lite"

    /// Adult tags filtered when Safe Mode is on (same list as Android).
    static let adultTags: Set<String> = [
        "ecchi", "erotica", "magical-sex-shift", "sexual-violence", "nudity",
    ]

    private let defaults = UserDefaults.standard
    private static let keychainService = "id.shisen.app"
    private static let geminiKeychainAccount = "gemini-api-key"
    private static let omdbKeychainAccount = "omdb-api-key"

    init() {
        safeMode = defaults.object(forKey: Self.keySafeMode) as? Bool ?? true
        hapticEnabled = defaults.object(forKey: Self.keyHapticEnabled) as? Bool ?? true
        defaultSubtitleLang = defaults.string(forKey: Self.keyDefaultSubLang) ?? Self.subLangID
        autoSkipEnabled = defaults.object(forKey: Self.keyAutoSkip) as? Bool ?? true
        playbackSpeed = defaults.object(forKey: Self.keyPlaybackSpeed) as? Double ?? 1.0
        subtitleFontSize = defaults.object(forKey: Self.keySubtitleFontSize) as? Double ?? 18.0
        let savedSubtitlePosition = defaults.object(forKey: Self.keySubtitleVerticalPosition) as? Double
            ?? Self.defaultSubtitleVerticalPosition
        subtitleVerticalPosition = min(max(savedSubtitlePosition, Self.minimumSubtitleVerticalPosition),
                                       Self.maximumSubtitleVerticalPosition)
        subtitleOffsetMs = defaults.object(forKey: Self.keySubtitleOffset) as? Int64 ?? 0
        subtitleBackgroundEnabled = defaults.object(forKey: Self.keySubtitleBackground) as? Bool ?? true
        geminiTranslationEnabled = defaults.object(forKey: Self.keyGeminiTranslationEnabled) as? Bool ?? false
        geminiModel = defaults.string(forKey: Self.keyGeminiModel) ?? Self.defaultGeminiModel
        geminiCustomPrompt = defaults.string(forKey: Self.keyGeminiCustomPrompt) ?? ""
    }

    static func geminiAPIKey() throws -> String? {
        try apiKey(account: geminiKeychainAccount)
    }

    static func omdbAPIKey() throws -> String? {
        try apiKey(account: omdbKeychainAccount)
    }

    private static func apiKey(account: String) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError.operationFailed(status) }
        guard let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else {
            throw KeychainError.invalidData
        }
        return value
    }

    static func saveGeminiAPIKey(_ value: String) throws {
        try saveAPIKey(value, account: geminiKeychainAccount)
    }

    static func saveOMDbAPIKey(_ value: String) throws {
        try saveAPIKey(value, account: omdbKeychainAccount)
    }

    private static func saveAPIKey(_ value: String, account: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            try deleteAPIKey(account: account)
            return
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: Data(trimmed.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            for (key, value) in attributes { addQuery[key] = value }
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError.operationFailed(addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError.operationFailed(status)
        }
    }

    static func deleteGeminiAPIKey() throws {
        try deleteAPIKey(account: geminiKeychainAccount)
    }

    static func deleteOMDbAPIKey() throws {
        try deleteAPIKey(account: omdbKeychainAccount)
    }

    private static func deleteAPIKey(account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.operationFailed(status)
        }
    }

    static func hasGeminiAPIKey() throws -> Bool {
        guard let key = try geminiAPIKey() else { return false }
        return !key.isEmpty
    }

    static func hasOMDbAPIKey() throws -> Bool {
        guard let key = try omdbAPIKey() else { return false }
        return !key.isEmpty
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

    private enum KeychainError: LocalizedError {
        case operationFailed(OSStatus)
        case invalidData

        var errorDescription: String? {
            switch self {
            case .operationFailed(let status):
                return "Gagal mengakses Keychain (kode \(status))."
            case .invalidData:
                return "Data API key di Keychain tidak valid."
            }
        }
    }
}
