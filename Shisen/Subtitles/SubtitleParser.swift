// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/subtitle/SubtitleParser.java

import Foundation

/// SRT / WebVTT / ASS subtitle parser. Mirrors `SubtitleParser.java`.
enum SubtitleParser {
    /// Parse raw subtitle text (ASS/SSA, WebVTT or SRT) into cues.
    static func parse(_ rawContent: String) -> [SubtitleCue] {
        guard !rawContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let content = rawContent
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = content.components(separatedBy: "\n")
        // Detect ASS/SSA by "Dialogue:" lines in the first 250 lines.
        let checkLimit = min(lines.count, 250)
        for i in 0..<checkLimit where lines[i].trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("dialogue:") {
            return parseASS(lines)
        }
        return parseVTTOrSRT(lines)
    }

    private static func parseASS(_ lines: [String]) -> [SubtitleCue] {
        var list: [SubtitleCue] = []
        // Dialogue: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        let pattern = "^\\s*Dialogue:\\s*[^,]*,\\s*([0-9]+:[0-5]?\\d:[0-5]?\\d[,.]\\d+)\\s*,\\s*([0-9]+:[0-5]?\\d:[0-5]?\\d[,.]\\d+)\\s*,[^,]*,[^,]*,[^,]*,[^,]*,[^,]*,[^,]*,(.*)$"
        for line in lines {
            let groups = HTMLHelper.allGroups(pattern: pattern, in: line, groupCount: 3,
                                              options: [.caseInsensitive])
            guard let g = groups.first else { continue }
            let start = parseTimestamp(g[0])
            let end = parseTimestamp(g[1])
            guard start >= 0, end > start else { continue }
            let rawDialogue = g[2]
            // Skip drawing commands (\p1..).
            if rawDialogue.range(of: "(?is).*\\{[^}]*\\\\p[1-9](?:\\d*|\\b|(?=[}\\\\])).*",
                                 options: .regularExpression) != nil { continue }
            let text = cleanText(rawDialogue)
            if !text.isEmpty { list.append(SubtitleCue(startMs: start, endMs: end, text: text)) }
        }
        return mergeOverlappingCues(list)
    }

    private static func parseVTTOrSRT(_ lines: [String]) -> [SubtitleCue] {
        var list: [SubtitleCue] = []
        var start: Int64 = -1
        var end: Int64 = -1
        var buffer = ""
        func flush() {
            if start >= 0, end > start, !buffer.isEmpty {
                let clean = cleanText(buffer)
                if !clean.isEmpty { list.append(SubtitleCue(startMs: start, endMs: end, text: clean)) }
            }
            start = -1
            end = -1
            buffer = ""
        }
        for i in lines.indices {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            if line.isEmpty { flush(); continue }
            if line.contains("-->") {
                let parts = line.components(separatedBy: "-->")
                if parts.count == 2 {
                    let s = parseTimestamp(parts[0].trimmingCharacters(in: .whitespaces))
                    var endPart = parts[1].trimmingCharacters(in: .whitespaces)
                    if let spaceIdx = endPart.firstIndex(of: " ") {
                        endPart = String(endPart[..<spaceIdx])
                    }
                    let e = parseTimestamp(endPart)
                    if s >= 0, e > s {
                        flush()
                        buffer = ""
                        start = s
                        end = e
                        continue
                    }
                }
            }
            if start >= 0 {
                // Skip SRT sequence numbers (a numeric line followed by a timing line).
                if Int(line) != nil, i + 1 < lines.count, lines[i + 1].contains("-->") { continue }
                if !buffer.isEmpty { buffer += "\n" }
                buffer += line
            }
        }
        flush()
        return mergeOverlappingCues(list)
    }

    /// Strip ASS override tags / HTML tags and decode entities.
    static func cleanText(_ raw: String) -> String {
        var t = raw
        t = t.replacingOccurrences(of: "\\{[^}]*\\}", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\N", with: "\n")
        t = t.replacingOccurrences(of: "\\n", with: "\n")
        t = t.replacingOccurrences(of: "\\h", with: " ")
        t = t.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        t = HTMLHelper.decodeEntities(t)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Parse "HH:MM:SS.mmm" / "MM:SS.mmm" to milliseconds (-1 on failure).
    static func parseTimestamp(_ token: String) -> Int64 {
        var token = token.trimmingCharacters(in: .whitespaces)
        if let spaceIdx = token.firstIndex(of: " ") { token = String(token[..<spaceIdx]) }
        token = token.replacingOccurrences(of: ",", with: ".")
        let parts = token.split(separator: ":")
        guard parts.count == 2 || parts.count == 3 else { return -1 }
        if parts.count == 3 {
            guard let h = Int64(parts[0]), let m = Int64(parts[1]),
                  let s = Double(parts[2]) else { return -1 }
            return Int64((Double(h * 3600 + m * 60) + s) * 1000)
        } else {
            guard let m = Int64(parts[0]), let s = Double(parts[1]) else { return -1 }
            return Int64((Double(m * 60) + s) * 1000)
        }
    }

    /// Merge cues that overlap almost exactly (same start/end within 50ms).
    /// Mirrors `SubtitleParser.mergeOverlappingCues()`.
    static func mergeOverlappingCues(_ cues: [SubtitleCue]) -> [SubtitleCue] {
        guard cues.count > 1 else { return cues }
        let sorted = cues.sorted()
        var merged: [SubtitleCue] = []
        for cue in sorted {
            guard !cue.text.isEmpty else { continue }
            if var last = merged.last,
               abs(cue.startMs - last.startMs) <= 50, abs(cue.endMs - last.endMs) <= 50 {
                if !last.text.contains(cue.text) {
                    last.text = last.text + "\n" + cue.text
                    merged[merged.count - 1] = last
                }
                continue
            }
            merged.append(cue)
        }
        return merged
    }
}
