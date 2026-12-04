// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/subtitle/GtxTranslator.java
//
// Google Translate public web endpoints (no API key). Used to fill the gaps
// of the Smart Merge: builtin (English) cues that have no Indonesian
// counterpart are translated in batches, then merged back by
// SubtitleMergeEngine. Mirrors `GtxTranslator.translateAsync()`.

import Foundation

enum GtxTranslator {
    /// Public Google Translate endpoints, tried in order.
    /// Mirrors `GtxTranslator`'s endpoint list (sl=en, tl=id).
    private static let endpoints = [
        "https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=en&tl=id",
        "https://clients5.google.com/translate_a/t?client=tw-ob&sl=en&tl=id",
        "https://translate.google.com/translate_a/t?client=dict-chrome-ex&sl=en&tl=id",
        "https://translate.googleapis.com/translate_a/single?client=dict-chrome-ex&sl=en&tl=id&dt=t",
    ]

    /// Translate a batch of cues (English -> Indonesian). Returns translated
    /// cues in the same order, or nil when every endpoint fails.
    static func translateBatch(_ cues: [SubtitleCue]) async -> [SubtitleCue]? {
        guard !cues.isEmpty else { return [] }
        // The web endpoint translates one text per request; batch in groups
        // of 20 to bound request sizes (mirrors translateBatchSync chunking).
        var translated: [SubtitleCue] = []
        for chunk in cues.chunked(into: 20) {
            guard let chunkTranslated = await translateChunk(chunk) else { return nil }
            translated += chunkTranslated
        }
        return translated
    }

    private static func translateChunk(_ cues: [SubtitleCue]) async -> [SubtitleCue]? {
        // Join with a rare separator so one request can carry many cues.
        let separator = "\n@@@\n"
        let joined = cues.map { $0.text.replacingOccurrences(of: "\n", with: " ") }.joined(separator: separator)
        for endpoint in endpoints {
            do {
                var components = URLComponents(string: endpoint)
                var items = components?.queryItems ?? []
                items.append(URLQueryItem(name: "q", value: joined))
                components?.queryItems = items
                guard let url = components?.url else { continue }
                let text = try await ShisenHTTPClient.getString(url.absoluteString)
                guard let translated = parseTranslationResponse(text, separator: separator),
                      translated.count == cues.count else { continue }
                return zip(cues, translated).map { cue, text in
                    SubtitleCue(startMs: cue.startMs, endMs: cue.endMs, text: text)
                }
            } catch {
                continue
            }
        }
        return nil
    }

    /// The `translate_a/t` endpoint returns JSON like [[["...","..."]],...].
    /// The `translate_a/single` endpoint returns [[["...","..."]],null,...].
    private static func parseTranslationResponse(_ text: String, separator: String) -> [String]? {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let outer = json as? [Any],
              let first = outer.first as? [Any] else { return nil }
        var pieces: [String] = []
        for item in first {
            if let pair = item as? [Any], let translated = pair.first as? String {
                pieces.append(translated)
            }
        }
        let joined = pieces.joined()
        return joined.components(separatedBy: separator).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        var result: [[Element]] = []
        var index = startIndex
        while index < endIndex {
            let end = self.index(index, offsetBy: size, limitedBy: endIndex) ?? endIndex
            result.append(Array(self[index..<end]))
            index = end
        }
        return result
    }
}
