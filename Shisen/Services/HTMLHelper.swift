// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
//
// Minimal regex-based HTML extraction helpers. The Android app uses Jsoup;
// iOS has no built-in HTML parser and this port uses zero dependencies, so
// the specific structures the app needs (HiAnime cards, Otakudesu lists,
// mirror links, embed iframes) are extracted with targeted regular
// expressions — the same approach the Android code itself uses as fallback
// (see HiAnimeClient.parseEpisodesFromHtml's regex fallback).

import Foundation

enum HTMLHelper {
    /// First capture group of the first match, or nil.
    static func firstMatch(pattern: String, in text: String,
                           options: NSRegularExpression.Options = [.dotMatchesLineSeparators, .caseInsensitive]) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1,
              let groupRange = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[groupRange])
    }

    /// All first-capture-group matches.
    static func allMatches(pattern: String, in text: String,
                           options: NSRegularExpression.Options = [.dotMatchesLineSeparators, .caseInsensitive]) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, options: [], range: range).compactMap { match in
            guard match.numberOfRanges > 1, let groupRange = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[groupRange])
        }
    }

    /// All matches with several capture groups (group 1..n).
    static func allGroups(pattern: String, in text: String, groupCount: Int,
                          options: NSRegularExpression.Options = [.dotMatchesLineSeparators, .caseInsensitive]) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, options: [], range: range).map { match in
            (1...groupCount).map { i in
                guard i < match.numberOfRanges, let r = Range(match.range(at: i), in: text) else { return "" }
                return String(text[r])
            }
        }
    }

    /// Value of an HTML attribute (attr="..." or attr='...') inside a tag fragment.
    static func attribute(_ name: String, in tag: String) -> String? {
        firstMatch(pattern: name + "\\s*=\\s*[\"']([^\"']*)[\"']", in: tag)
    }

    /// Strip HTML tags and decode common entities.
    static func stripTags(_ html: String) -> String {
        var text = html
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return decodeEntities(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Clean an AniList synopsis for display. AniList returns `description`
    /// with literal `<br>` / `<br/>` / `</p>` tags even when the GraphQL query
    /// asks for `description(asHtml: false)` — Android strips them at display
    /// time with `Html.fromHtml(...)` (DetailActivity.java:624) and this port
    /// forgot that step, so the tags showed literally on screen. Convert
    /// breaks to real newlines first, then strip the remaining tags.
    static func cleanSynopsis(_ html: String) -> String {
        var text = html
        // <br>, <br/>, </p> and <p> become paragraph breaks.
        text = text.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)</p>", with: "\n\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)<p[^>]*>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = decodeEntities(text)
        // Collapse 3+ newlines and repeated spaces, trim each line.
        text = text.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        let lines = text.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func decodeEntities(_ text: String) -> String {
        var out = text
        let entities = [
            "&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'",
            "&lt;": "<", "&gt;": ">", "&nbsp;": " ", "&#039;": "'",
            "&hellip;": "…", "&mdash;": "—", "&ndash;": "–",
        ]
        for (key, value) in entities { out = out.replacingOccurrences(of: key, with: value) }
        // Numeric entities &#123;
        if let regex = try? NSRegularExpression(pattern: "&#(\\d+);", options: []) {
            let range = NSRange(out.startIndex..., in: out)
            for match in regex.matches(in: out, options: [], range: range).reversed() {
                if let numRange = Range(match.range(at: 1), in: out),
                   let code = Int(out[numRange]),
                   let scalar = Unicode.Scalar(code) {
                    let fullRange = Range(match.range, in: out)!
                    out.replaceSubrange(fullRange, with: String(Character(scalar)))
                }
            }
        }
        return out
    }

    /// Base64 (standard or URL-safe) to String.
    static func base64DecodedString(_ base64: String) -> String? {
        var b64 = base64.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Percent-encode a query value the way Android's URLEncoder does for these endpoints.
    static func urlEncode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
    }
}
