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
        let nonEnglishKeywords = ["indonesia", "bahasa", "sub indo", "sub-indo", "japanese",
                                  "nihongo", "日本語", "espanol", "español", "portuguese",
                                  "francais", "deutsch", "italiano", "arabic", "turkish"]
        let hasNonEnglish = nonEnglishKeywords.contains { lab.contains($0) }
        if !hasNonEnglish && !rl.isEmpty {
            if let lang = labelToLang(rl), !lang.isEmpty { return lang }
            if rl.count == 2 { return rl }
        }
        return "en"
    }

    private static func labelToLang(_ s: String) -> String? {
        if s.isEmpty { return nil }
        if s.contains("indonesia") || s.contains("bahasa") || s.contains("sub indo")
            || s.contains("sub-indo") || s == "id" || s == "ind" { return "id" }
        if s.contains("japanese") || s.contains("nihongo") || s.contains("日本語")
            || s == "ja" || s == "jpn" { return "ja" }
        if s.contains("english") || s.contains("eng") || s == "en" { return "en" }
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
}

/// One timed subtitle line. Mirrors `SubtitleCue.java`.
struct SubtitleCue: Codable, Hashable, Comparable {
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
