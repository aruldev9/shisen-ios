// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/subtitle/SubtitleManager.java
//
// The Android SubtitleManager renders cues into ExoPlayer. This port keeps
// the same loading pipeline (builtin tracks -> external search -> merge ->
// gap translation) but exposes the active cue text for a given playback
// time, which the SwiftUI player overlay renders.

import Foundation

/// Subtitle loading + cue lookup. Mirrors `SubtitleManager.java`.
@MainActor
final class SubtitleManager: ObservableObject {
    enum Engine: String { case builtin, fansub, translated }

    @Published private(set) var isEnabled: Bool = true
    @Published private(set) var activeLanguage: String = "id"
    @Published private(set) var activeEngine: Engine = .builtin
    @Published private(set) var activeLabel: String = ""
    @Published private(set) var cues: [SubtitleCue] = []
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var translationError: String?

    /// User subtitle timing offset in milliseconds.
    var offsetMs: Int64 = 0

    private let settings = AppSettings.shared
    private var loadId = 0

    func setEnabled(_ enabled: Bool) { isEnabled = enabled }

    func setMode(language: String, engine: Engine) {
        activeLanguage = language
        activeEngine = engine
    }

    func clearCues() {
        cues = []
        translationError = nil
    }

    /// Current cue text for a playback position (milliseconds).
    /// Mirrors `SubtitleManager.getCurrentText()`.
    func currentText(at positionMs: Int64) -> String {
        guard isEnabled else { return "" }
        let t = positionMs + offsetMs
        // Binary search: cues are sorted by startMs.
        var lo = 0
        var hi = cues.count - 1
        var found: SubtitleCue?
        while lo <= hi {
            let mid = (lo + hi) / 2
            let cue = cues[mid]
            if t < cue.startMs { hi = mid - 1 }
            else if t > cue.endMs { lo = mid + 1 }
            else { found = cue; break }
        }
        return found?.text ?? ""
    }

    /// Load subtitles for an episode. Mirrors `SubtitleManager.loadFromTracks()`:
    ///  1. Parse the builtin (stream) tracks.
    ///  2. Search AnimeTosho + OpenSubtitles for Indonesian fansubs.
    ///  3. Smart-merge external over builtin (offset estimation + snapping).
    ///  4. Translate unmatched builtin gaps (signs/OP/ED) via Google Translate.
    func loadFromTracks(_ tracks: [SubtitleTrack], title: String, episode: Int,
                        isMovie: Bool = false, preferGemini: Bool = false) async {
        loadId += 1
        let myLoadId = loadId
        isLoading = true
        translationError = nil
        defer { if myLoadId == loadId { isLoading = false } }

        // 1) Builtin tracks from the stream (usually English).
        var builtinCues: [SubtitleCue] = []
        var englishCues: [SubtitleCue] = []
        for track in tracks {
            if let text = try? await ShisenHTTPClient.getString(track.url, referer: track.referer) {
                let parsed = SubtitleParser.parse(text)
                builtinCues += parsed
                if track.language.lowercased() == "en" {
                    englishCues += parsed
                }
            }
        }
        builtinCues = SubtitleParser.mergeOverlappingCues(builtinCues)
        englishCues = SubtitleParser.mergeOverlappingCues(englishCues)
        guard myLoadId == loadId else { return }

        // If the builtin track is already Indonesian, use it directly.
        if !preferGemini {
            if let idTrack = tracks.first(where: { $0.language == "id" }),
               let text = try? await ShisenHTTPClient.getString(idTrack.url, referer: idTrack.referer) {
                let idCues = SubtitleParser.parse(text)
                if !idCues.isEmpty {
                    cues = idCues
                    activeLanguage = "id"
                    activeEngine = .builtin
                    activeLabel = idTrack.label
                    return
                }
            }
        }

        if preferGemini
            || (settings.geminiTranslationEnabled
                && settings.defaultSubtitleLang == AppSettings.subLangID) {
            if englishCues.isEmpty {
                translationError = "Subtitle berbahasa Inggris tidak tersedia untuk diterjemahkan."
            } else {
                do {
                    guard let apiKey = try AppSettings.geminiAPIKey(), !apiKey.isEmpty else {
                        throw GeminiSubtitleTranslator.TranslationError.apiKeyMissing
                    }
                    let translated = try await GeminiSubtitleTranslator.translateBatch(
                        englishCues,
                        apiKey: apiKey,
                        model: settings.geminiModel,
                        customPrompt: settings.geminiCustomPrompt)
                    guard myLoadId == loadId else { return }
                    cues = translated
                    activeLanguage = "id"
                    activeEngine = .translated
                    activeLabel = "Bahasa Indonesia (Gemini · \(settings.geminiModel))"
                    return
                } catch {
                    guard myLoadId == loadId else { return }
                    translationError = "Gemini gagal: \(error.localizedDescription)"
                }
            }
        }

        // 2) External Indonesian fansubs.
        var externalCues: [SubtitleCue] = []
        var externalLabel = ""
        let searches: [() async -> [SubtitleSearchResult]] = [
            { await SubtitleService.searchAnimeTosho(title: title, episode: episode, isMovie: isMovie) },
            { await SubtitleService.searchOpenSubtitles(title: title, episode: episode, isMovie: isMovie) },
            { await SubtitleService.searchKitsunekko(title: title, episode: episode) },
        ]
        for search in searches {
            let results = await search()
            guard myLoadId == loadId else { return }
            for result in results {
                if let cues = try? await SubtitleService.downloadCues(result), !cues.isEmpty {
                    externalCues = cues
                    externalLabel = result.label
                    break
                }
            }
            if !externalCues.isEmpty { break }
        }

        // 3) Smart merge.
        if externalCues.isEmpty {
            cues = builtinCues
            activeLanguage = tracks.first?.language ?? "en"
            activeEngine = .builtin
            activeLabel = tracks.first?.label ?? ""
            return
        }
        let offset = SubtitleMergeEngine.estimateOptimalOffset(builtinCues: builtinCues,
                                                               externalCues: externalCues)
        var merged = SubtitleMergeEngine.merge(builtinCues: builtinCues,
                                               externalCues: externalCues, offsetMs: offset)
        // 4) Translate unmatched builtin gaps, then re-merge with translations.
        if SubtitleMergeEngine.isMatchValid(merged, builtinCount: builtinCues.count,
                                            externalCount: externalCues.count) {
            let unmatched = SubtitleMergeEngine.findUnmatchedBuiltinIndices(
                builtinCues: builtinCues, externalCues: externalCues, offsetMs: offset)
            if !unmatched.isEmpty {
                let gapCues = unmatched.map { builtinCues[$0] }
                if let translated = await GtxTranslator.translateBatch(gapCues) {
                    var translatedGaps: [Int: String] = [:]
                    for (idx, cue) in zip(unmatched, translated) { translatedGaps[idx] = cue.text }
                    merged = SubtitleMergeEngine.merge(builtinCues: builtinCues,
                                                       externalCues: externalCues, offsetMs: offset,
                                                       translatedGaps: translatedGaps)
                }
            }
            cues = merged.mergedCues
            activeLanguage = "id"
            activeEngine = .fansub
            activeLabel = externalLabel
        } else {
            // Merge does not match (wrong anime/season/episode): fall back to builtin.
            cues = builtinCues
            activeLanguage = tracks.first?.language ?? "en"
            activeEngine = .builtin
            activeLabel = tracks.first?.label ?? ""
        }
    }
}
