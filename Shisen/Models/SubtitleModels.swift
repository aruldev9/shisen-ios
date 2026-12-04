// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/model/SubtitleTrack.java
//              + id/shisen/app/data/subtitle/SubtitleCue.java

import Foundation

/// One subtitle track (a downloadable subtitle file). Mirrors `SubtitleTrack.java`.
struct SubtitleTrack: Identifiable, Codable, Hashable {
    var id: String { url }
    var url: String
    /// ISO language code ("id", "en", "ja", ...).
    var language: String
    var label: String
    var isDefault: Bool
    var referer: String?

    init(url: String, language: String, label: String, isDefault: Bool = false, referer: String? = nil) {
        self.url = url
        self.language = language
        self.label = label
        self.isDefault = isDefault
        self.referer = referer
    }

    /// Guess the ISO language code from a track label / raw lang string.
    /// Mirrors `SubtitleTrack.inferLanguage()`.
    static func inferLanguage(label: String, rawLang: String = "") -> String {
        let lab = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rl = rawLang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let lang = labelToLang(lab), !lang.isEmpty { return lang }
        let hasNonEnglish = nonEnglishKeywords.contains { lab.contains($0) }
        if !hasNonEnglish && !rl.isEmpty {
            let rawCode = rl.split(separator: "-").first.map { String($0) } ?? rl
            if let lang = labelToLang(rawCode), !lang.isEmpty { return lang }
            if rawCode.count == 2 { return rawCode }
        }
        return hasNonEnglish ? "" : "en"
    }

    private static let nonEnglishKeywords = [
        "arabic", "arab", "indonesia", "bahasa", "spanish", "espanol", "español",
        "portuguese", "português", "french", "français", "francais", "german", "deutsch",
        "italian", "italiano", "korean", "chinese", "russian", "thai", "vietnamese",
        "turkish", "hindi", "bengali", "japanese", "japan", "sub jp", "[jp]", "jpn",
        "日本語", "czech", "danish", "dutch", "finnish", "greek", "hungarian",
        "norwegian", "polish", "romanian", "slovak", "swedish", "malay", "tagalog",
        "filipino", "ukrainian", "bulgarian", "croatian",
    ]

    private static func labelToLang(_ s: String) -> String? {
        if s.isEmpty { return nil }
        if s.contains("indonesia") || s.contains("bahasa") || s.contains("sub indo")
            || s.contains("sub-indo") || s == "ind" || s == "id" { return "id" }
        if s.contains("japanese") || s.contains("nihongo") || s.contains("日本語")
            || s == "ja" || s == "jpn" { return "ja" }
        if s.contains("english") || s.hasPrefix("eng") || s == "en" { return "en" }
        if s.contains("spanish") || s.contains("espanol") || s.contains("español") || s == "es" { return "es" }
        if s.contains("portuguese") || s == "pt" { return "pt" }
        if s.contains("french") || s.contains("francais") || s == "fr" { return "fr" }
        if s.contains("german") || s.contains("deutsch") || s == "de" { return "de" }
        if s.contains("italian") || s.contains("italiano") || s == "it" { return "it" }
        if s.contains("arabic") || s == "ar" { return "ar" }
        if s.contains("turkish") || s == "tr" { return "tr" }
        if s.contains("korean") || s == "ko" { return "ko" }
        if s.contains("chinese") || s == "zh" { return "zh" }
        if s.contains("russian") || s == "ru" { return "ru" }
        return nil
    }

    static func isIndonesian(_ track: SubtitleTrack) -> Bool {
        let language = track.language.lowercased()
        let label = track.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return language == "id" || language == "ind" || language.hasPrefix("id-")
            || label.contains("indonesia") || label.contains("bahasa")
            || label.contains("sub indo") || label.contains("sub-indo")
    }

    static func isEnglish(_ track: SubtitleTrack) -> Bool {
        let language = track.language.lowercased()
        let label = track.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return language == "en" || language == "eng" || language.hasPrefix("en-")
            || label == "english" || label.hasPrefix("english")
            || label.hasPrefix("eng ")
    }

    static func isSignsOrSongsOnly(_ track: SubtitleTrack) -> Bool {
        let label = track.label.lowercased()
        return ["sign", "song", "lyric", "forced"].contains { label.contains($0) }
    }

    static func findFullIndonesianTrack(in tracks: [SubtitleTrack]) -> SubtitleTrack? {
        tracks.first { isIndonesian($0) && !isSignsOrSongsOnly($0) }
    }

    static func findEnglishTrack(in tracks: [SubtitleTrack]) -> SubtitleTrack? {
        tracks.first { isEnglish($0) && !isSignsOrSongsOnly($0) }
            ?? tracks.first { isEnglish($0) }
    }

    static func findFallbackSourceTrack(in tracks: [SubtitleTrack]) -> SubtitleTrack? {
        if let englishTrack = findEnglishTrack(in: tracks) { return englishTrack }
        return tracks.first {
            !isIndonesian($0) && !isSignsOrSongsOnly($0)
        } ?? tracks.first { !isIndonesian($0) }
    }
}

/// One timed subtitle line. Mirrors `SubtitleCue.java`.
struct SubtitleCue: Codable, Hashable, Comparable, Sendable {
    /// Milliseconds.
    var startMs: Int64
    /// Milliseconds.
    var endMs: Int64
    var text: String

    init(startMs: Int64, endMs: Int64, text: String) {
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
    }

    static func < (lhs: SubtitleCue, rhs: SubtitleCue) -> Bool {
        if lhs.startMs != rhs.startMs { return lhs.startMs < rhs.startMs }
        return lhs.endMs < rhs.endMs
    }
}
