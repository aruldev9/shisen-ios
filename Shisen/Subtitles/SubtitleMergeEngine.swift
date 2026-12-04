// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/subtitle/SubtitleMergeEngine.java

import Foundation

/// Smart Merge: align an external (fansub) subtitle against the builtin
/// (stream) subtitle by estimating the timing offset, snapping external cues
/// to builtin timings, and gap-filling unmatched builtin cues (signs, OP/ED)
/// with translations — never with raw English.
/// Mirrors `SubtitleMergeEngine.java`.
enum SubtitleMergeEngine {
    struct MergeResult {
        var mergedCues: [SubtitleCue]
        var offsetMs: Int64
        var snappedCount: Int
        var gapFilledCount: Int
    }

    /// Estimate the best timing offset between builtin and external cues.
    /// Samples up to 300 cues from each side, buckets start-time differences
    /// (quantized to 100ms, within ±45s), and takes the most-voted bucket.
    static func estimateOptimalOffset(builtinCues: [SubtitleCue],
                                      externalCues: [SubtitleCue]) -> Int64 {
        guard !builtinCues.isEmpty, !externalCues.isEmpty else { return 0 }
        let limitB = min(builtinCues.count, 300)
        let limitO = min(externalCues.count, 300)
        let stepB = builtinCues.count > 300 ? Double(builtinCues.count) / Double(limitB) : 1.0
        let stepO = externalCues.count > 300 ? Double(externalCues.count) / Double(limitO) : 1.0
        var buckets: [Int64: Int] = [:]
        for i in 0..<limitB {
            let bs = builtinCues[Int(Double(i) * stepB)].startMs
            for j in 0..<limitO {
                let os = externalCues[Int(Double(j) * stepO)].startMs
                let diff = bs - os
                guard abs(diff) <= 45_000 else { continue }
                let q = Int64((Double(diff) / 100.0).rounded()) * 100
                buckets[q, default: 0] += 1
            }
        }
        guard !buckets.isEmpty else { return 0 }
        let (bestQ, maxCount) = buckets.max(by: { $0.value < $1.value })!
        let minRequired = max(2, min(limitB, limitO) / 10)
        guard maxCount >= minRequired else { return 0 }
        return bestQ
    }

    static func merge(builtinCues: [SubtitleCue], externalCues: [SubtitleCue],
                      offsetMs: Int64, translatedGaps: [Int: String]? = nil) -> MergeResult {
        if externalCues.isEmpty {
            return MergeResult(mergedCues: builtinCues, offsetMs: 0, snappedCount: 0, gapFilledCount: 0)
        }
        if builtinCues.isEmpty {
            let shifted = externalCues.compactMap { cue -> SubtitleCue? in
                guard !cue.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                let os = max(0, cue.startMs + offsetMs)
                let oe = max(os + 100, cue.endMs + offsetMs)
                return SubtitleCue(startMs: os, endMs: oe, text: cue.text)
            }
            return MergeResult(mergedCues: shifted, offsetMs: offsetMs, snappedCount: 0, gapFilledCount: 0)
        }
        var merged: [SubtitleCue] = []
        var snappedCount = 0
        var gapFilledCount = 0
        var matchedBuiltinIndices = Set<Int>()
        for oc in externalCues {
            guard !oc.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let os = max(0, oc.startMs + offsetMs)
            let oe = max(os + 100, oc.endMs + offsetMs)
            var bestIdx = -1
            var bestDist = Int64.max
            for b in builtinCues.indices {
                let bc = builtinCues[b]
                let overlap = min(oe, bc.endMs) - max(os, bc.startMs)
                if overlap >= -250 || abs(os - bc.startMs) <= 650 {
                    matchedBuiltinIndices.insert(b)
                    let dist = abs(os - bc.startMs) + abs(oe - bc.endMs)
                    if dist < bestDist { bestDist = dist; bestIdx = b }
                }
            }
            var finalS = os
            var finalE = oe
            if bestIdx >= 0 {
                let bc = builtinCues[bestIdx]
                if abs(os - bc.startMs) <= 1500 && abs(oe - bc.endMs) <= 2000 {
                    finalS = bc.startMs
                    finalE = bc.endMs
                    snappedCount += 1
                }
            }
            merged.append(SubtitleCue(startMs: finalS, endMs: finalE, text: oc.text))
        }
        // Gap-fill unmatched builtin cues (signs, OP/ED) with translations only.
        for b in builtinCues.indices where !matchedBuiltinIndices.contains(b) {
            let bc = builtinCues[b]
            guard !bc.text.isEmpty else { continue }
            if let gapText = translatedGaps?[b], !gapText.isEmpty {
                merged.append(SubtitleCue(startMs: bc.startMs, endMs: bc.endMs, text: gapText))
                gapFilledCount += 1
            }
            // No translation -> SKIP, never inject raw English.
        }
        let finalCues = SubtitleParser.mergeOverlappingCues(merged)
        return MergeResult(mergedCues: finalCues, offsetMs: offsetMs,
                           snappedCount: snappedCount, gapFilledCount: gapFilledCount)
    }

    /// Indices of builtin cues that have no external counterpart.
    static func findUnmatchedBuiltinIndices(builtinCues: [SubtitleCue],
                                            externalCues: [SubtitleCue],
                                            offsetMs: Int64) -> [Int] {
        var result: [Int] = []
        for b in builtinCues.indices {
            let bc = builtinCues[b]
            guard !bc.text.isEmpty else { continue }
            var matched = false
            for oc in externalCues {
                let os = max(0, oc.startMs + offsetMs)
                let oe = max(os + 100, oc.endMs + offsetMs)
                let overlap = min(oe, bc.endMs) - max(os, bc.startMs)
                if overlap >= -250 || abs(os - bc.startMs) <= 650 { matched = true; break }
            }
            if !matched { result.append(b) }
        }
        return result
    }

    /// Validate that a merge actually matches (prevents wrong-anime subtitles).
    /// Mirrors `SubtitleMergeEngine.isMatchValid()`.
    static func isMatchValid(_ result: MergeResult, builtinCount: Int, externalCount: Int) -> Bool {
        guard builtinCount > 0, externalCount > 0 else { return true }
        let minCount = min(builtinCount, externalCount)
        if minCount >= 30 {
            let ratio = Double(result.snappedCount) / Double(minCount)
            return ratio >= 0.35 && result.snappedCount >= 12
        }
        return result.snappedCount >= 3
    }
}
