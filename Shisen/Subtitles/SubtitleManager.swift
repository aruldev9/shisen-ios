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
        loadId += 1
        isLoading = false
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
                        isMovie: Bool = false, preferGemini: Bool = false,
                        preferEnglish: Bool = false) async {
        loadId += 1
        let myLoadId = loadId
        isLoading = true
        translationError = nil
        defer { if myLoadId == loadId { isLoading = false } }

        let useGemini = !preferEnglish && (preferGemini
            || (settings.geminiTranslationEnabled
                && settings.defaultSubtitleLang == AppSettings.subLangID))

        if preferEnglish {
            guard let englishTrack = SubtitleTrack.findEnglishTrack(in: tracks) else {
                translationError = "Subtitle English tidak tersedia untuk episode ini."
                return
            }
            let englishCues = await loadCues(from: englishTrack)
            guard myLoadId == loadId else { return }
            guard !englishCues.isEmpty else {
                translationError = "Subtitle English tidak berisi teks."
                return
            }
            cues = englishCues
            activeLanguage = "en"
            activeEngine = .builtin
            activeLabel = englishTrack.label
            return
        }

        if !useGemini, let idTrack = SubtitleTrack.findFullIndonesianTrack(in: tracks) {
            let idCues = await loadCues(from: idTrack)
            guard myLoadId == loadId else { return }
            if !idCues.isEmpty {
                cues = idCues
                activeLanguage = "id"
                activeEngine = .builtin
                activeLabel = idTrack.label
                return
            }
        }

        let sourceTrack = SubtitleTrack.findFallbackSourceTrack(in: tracks)
        let sourceCues: [SubtitleCue] = if let sourceTrack {
            await loadCues(from: sourceTrack)
        } else {
            []
        }
        guard myLoadId == loadId else { return }
        let isEnglishSource = sourceTrack.map(SubtitleTrack.isEnglish) ?? false
        let englishCues = isEnglishSource ? sourceCues : []
        var geminiFailure: String?

        if useGemini {
            if englishCues.isEmpty {
                geminiFailure = "Track subtitle English tidak tersedia untuk diterjemahkan dengan Gemini."
                translationError = geminiFailure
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
                    geminiFailure = "Gemini gagal: \(error.localizedDescription)"
                    translationError = geminiFailure
                }
            }
        }

        let searches: [() async -> [SubtitleSearchResult]] = [
            { await SubtitleService.searchAnimeTosho(title: title, episode: episode, isMovie: isMovie) },
            { await SubtitleService.searchOpenSubtitles(title: title, episode: episode, isMovie: isMovie) },
        ]
        for search in searches {
            let results = await search()
            guard myLoadId == loadId else { return }
            for result in results {
                guard Self.isIndonesianResult(result),
                      let downloadedCues = try? await SubtitleService.downloadCues(result),
                      !downloadedCues.isEmpty else { continue }
                guard myLoadId == loadId else { return }
                var finalCues = downloadedCues
                if isEnglishSource, !englishCues.isEmpty {
                    let offset = SubtitleMergeEngine.estimateOptimalOffset(
                        builtinCues: englishCues, externalCues: downloadedCues)
                    let merge = SubtitleMergeEngine.merge(
                        builtinCues: englishCues, externalCues: downloadedCues, offsetMs: offset)
                    if SubtitleMergeEngine.isMatchValid(
                        merge, builtinCount: englishCues.count, externalCount: downloadedCues.count) {
                        finalCues = merge.mergedCues
                        let unmatched = SubtitleMergeEngine.findUnmatchedBuiltinIndices(
                            builtinCues: englishCues, externalCues: downloadedCues, offsetMs: offset)
                        if !unmatched.isEmpty && unmatched.count <= 180 {
                            let gaps = unmatched.map { englishCues[$0] }
                            if let translatedGaps = await GtxTranslator.translateBatch(gaps) {
                                var translatedByIndex: [Int: String] = [:]
                                for (index, cue) in zip(unmatched, translatedGaps) {
                                    translatedByIndex[index] = cue.text
                                }
                                finalCues = SubtitleMergeEngine.merge(
                                    builtinCues: englishCues,
                                    externalCues: downloadedCues,
                                    offsetMs: offset,
                                    translatedGaps: translatedByIndex).mergedCues
                            }
                        }
                    }
                }
                guard myLoadId == loadId else { return }
                cues = finalCues
                activeLanguage = "id"
                activeEngine = .fansub
                activeLabel = result.label
                if let geminiFailure {
                    translationError = "\(geminiFailure) Memakai subtitle Indonesia dari \(result.label)."
                }
                return
            }
        }

        await finishIndonesianFallback(
            sourceCues: sourceCues, isEnglishSource: isEnglishSource,
            loadId: myLoadId, geminiFailure: geminiFailure)
    }

    private func finishIndonesianFallback(sourceCues: [SubtitleCue],
                                          isEnglishSource: Bool,
                                          loadId myLoadId: Int,
                                          geminiFailure: String?) async {
        guard myLoadId == loadId else { return }
        guard !sourceCues.isEmpty, isEnglishSource else {
            cues = []
            activeLanguage = "id"
            activeEngine = .builtin
            activeLabel = ""
            translationError = geminiFailure
                ?? "Subtitle Bahasa Indonesia tidak ditemukan. Coba server lain atau pilih Gemini AI."
            return
        }

        if let translated = await GtxTranslator.translateBatch(sourceCues), !translated.isEmpty {
            guard myLoadId == loadId else { return }
            cues = translated
            activeLanguage = "id"
            activeEngine = .translated
            activeLabel = "Bahasa Indonesia (Google Translate)"
            if let geminiFailure {
                translationError = "\(geminiFailure) Memakai terjemahan Google."
            }
        } else {
            guard myLoadId == loadId else { return }
            cues = sourceCues
            activeLanguage = "en"
            activeEngine = .builtin
            activeLabel = "English (Cadangan)"
            translationError = geminiFailure
                ?? "Subtitle Indonesia tidak ditemukan; subtitle English dipakai sementara."
        }
    }

    private func loadCues(from track: SubtitleTrack) async -> [SubtitleCue] {
        guard let text = try? await ShisenHTTPClient.getString(track.url, referer: track.referer) else {
            return []
        }
        return SubtitleParser.mergeOverlappingCues(SubtitleParser.parse(text))
    }

    private static func isIndonesianResult(_ result: SubtitleSearchResult) -> Bool {
        let label = result.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return label.hasPrefix("[id]") || label.contains("indonesia")
            || label.contains("indonesian") || label.contains("bahasa")
    }
}
