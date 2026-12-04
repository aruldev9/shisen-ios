// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/subtitle/GtxTranslator.java
//
// Google Translate public web endpoints (no API key). Used to fill the gaps
// of the Smart Merge: builtin (English) cues that have no Indonesian
// counterpart are translated in batches, then merged back by
// SubtitleMergeEngine. Mirrors `GtxTranslator.translateAsync()`.

import Foundation
import NaturalLanguage
import CryptoKit

enum GtxTranslator {
    enum SourceLanguage {
        case english
        case automatic

        fileprivate var code: String {
            switch self {
            case .english: "en"
            case .automatic: "auto"
            }
        }
    }

    /// Translate a batch of cues into Indonesian, optionally detecting the
    /// source language. Returns results in order, or nil when endpoints fail.
    static func translateBatch(_ cues: [SubtitleCue],
                               sourceLanguage: SourceLanguage = .english) async -> [SubtitleCue]? {
        guard !cues.isEmpty else { return [] }
        // The web endpoint translates one text per request; batch in groups
        // of 20 to bound request sizes (mirrors translateBatchSync chunking).
        var translated: [SubtitleCue] = []
        for chunk in cues.chunked(into: 20) {
            if Task.isCancelled { return nil }
            guard let chunkTranslated = await translateChunk(chunk, sourceLanguage: sourceLanguage) else {
                return nil
            }
            translated += chunkTranslated
        }
        return translated
    }

    private static func translateChunk(_ cues: [SubtitleCue],
                                       sourceLanguage: SourceLanguage) async -> [SubtitleCue]? {
        // Join with a rare separator so one request can carry many cues.
        let separator = "\n@@@\n"
        let joined = cues.map { $0.text.replacingOccurrences(of: "\n", with: " ") }.joined(separator: separator)
        let endpoints = [
            "https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=\(sourceLanguage.code)&tl=id",
            "https://clients5.google.com/translate_a/t?client=tw-ob&sl=\(sourceLanguage.code)&tl=id",
            "https://translate.google.com/translate_a/t?client=dict-chrome-ex&sl=\(sourceLanguage.code)&tl=id",
            "https://translate.googleapis.com/translate_a/single?client=dict-chrome-ex&sl=\(sourceLanguage.code)&tl=id&dt=t",
        ]
        for endpoint in endpoints {
            if Task.isCancelled { return nil }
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
                if Task.isCancelled { return nil }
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

@MainActor
enum EnglishToIndonesianTranslator {
    private static let maximumChunkLength = 400

    enum TranslationError: LocalizedError {
        case unavailable

        var errorDescription: String? {
            "Terjemahan otomatis tidak tersedia."
        }
    }

    private static var translatedCache: [String: String] = [:]

    static func isEnglish(_ text: String) -> Bool {
        guard text.count >= 25, text.split(whereSeparator: \.isWhitespace).count >= 5 else {
            return false
        }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let language = recognizer.dominantLanguage else { return false }
        return language == .english
            && (recognizer.languageHypotheses(withMaximum: 1)[language] ?? 0) >= 0.6
    }

    static func isEnglishTitle(_ text: String) -> Bool {
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title.count >= 4,
              title.rangeOfCharacter(from: .letters) != nil else {
            return false
        }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(title)
        guard let language = recognizer.dominantLanguage else { return false }
        return language == .english
            && (recognizer.languageHypotheses(withMaximum: 1)[language] ?? 0) >= 0.65
    }

    static func translateEnglish(_ text: String) async throws -> String {
        try Task.checkCancellation()
        if let translated = translatedCache[text] { return translated }
        var translatedChunks: [String] = []
        for chunk in splitIntoChunks(text) {
            try Task.checkCancellation()
            let cue = SubtitleCue(startMs: 0, endMs: 1, text: chunk)
            let translatedCues = await GtxTranslator.translateBatch([cue])
            try Task.checkCancellation()
            guard let translated = translatedCues?.first?.text,
                  !translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw TranslationError.unavailable
            }
            translatedChunks.append(translated)
        }
        let translated = translatedChunks.joined(separator: " ")
        cacheTranslation(translated, for: text)
        return translated
    }

    static func translateEnglishBatch(_ texts: [String]) async throws -> [String?] {
        try await translateBatch(texts, sourceLanguage: .english, englishOnly: true)
    }

    static func translateAnyLanguageBatch(_ texts: [String]) async throws -> [String?] {
        try await translateBatch(texts, sourceLanguage: .automatic, englishOnly: false)
    }

    private static func translateBatch(_ texts: [String],
                                       sourceLanguage: GtxTranslator.SourceLanguage,
                                       englishOnly: Bool) async throws -> [String?] {
        var translatedByIndex = Array<String?>(repeating: nil, count: texts.count)
        var indexesByText: [String: [Int]] = [:]

        for (index, text) in texts.enumerated() {
            let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !englishOnly || isEnglishTitle(title) else { continue }
            if let cached = translatedCache[title] {
                translatedByIndex[index] = cached
            } else {
                indexesByText[title, default: []].append(index)
            }
        }
        guard !indexesByText.isEmpty else { return translatedByIndex }

        let titles = Array(indexesByText.keys)
        let cues = titles.enumerated().map { index, title in
            SubtitleCue(startMs: Int64(index), endMs: Int64(index + 1), text: title)
        }
        guard let translatedCues = await GtxTranslator.translateBatch(cues,
                                                                      sourceLanguage: sourceLanguage),
              translatedCues.count == titles.count else {
            try Task.checkCancellation()
            throw TranslationError.unavailable
        }
        try Task.checkCancellation()

        for (title, cue) in zip(titles, translatedCues) {
            cacheTranslation(cue.text, for: title)
            for index in indexesByText[title] ?? [] {
                translatedByIndex[index] = cue.text
            }
        }
        return translatedByIndex
    }

    private static func cacheTranslation(_ translation: String, for text: String) {
        translatedCache[text] = translation
        if translatedCache.count > 100, let oldestKey = translatedCache.keys.first {
            translatedCache.removeValue(forKey: oldestKey)
        }
    }

    private static func splitIntoChunks(_ text: String) -> [String] {
        var chunks: [String] = []
        var current = ""
        for word in text.split(whereSeparator: \.isWhitespace) {
            let word = String(word)
            let separator = current.isEmpty ? "" : " "
            if current.count + separator.count + word.count > maximumChunkLength,
               !current.isEmpty {
                chunks.append(current)
                current = word
            } else {
                current += separator + word
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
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

@MainActor
enum GeminiSubtitleTranslator {
    enum TranslationError: LocalizedError {
        case apiKeyMissing
        case invalidModel
        case invalidResponse
        case rateLimited
        case serviceUnavailable

        var errorDescription: String? {
            switch self {
            case .apiKeyMissing: return "API key Gemini belum disimpan."
            case .invalidModel: return "Nama model Gemini tidak valid."
            case .invalidResponse: return "Respons Gemini tidak berisi terjemahan subtitle yang valid."
            case .rateLimited:
                return "Kuota atau batas permintaan Gemini tercapai. Tunggu sebentar atau cek kuota di AI Studio."
            case .serviceUnavailable:
                return "Layanan Gemini sedang bermasalah. Coba lagi sebentar."
            }
        }
    }

    private static let batchSize = 60
    private static let maximumConcurrentRequests = 3
    private static let maximumRetries = 2
    private static let defaultPrompt = """
    You are an experienced anime subtitle translator. Translate each English subtitle into natural, concise Indonesian that fits the scene. Preserve names, honorifics, intent, and meaning. Do not add explanations or combine lines. Return only a JSON array of strings, with exactly one translated string per input line, in the same order.
    """

    static func translateBatch(
        _ cues: [SubtitleCue],
        apiKey: String,
        model: String,
        customPrompt: String
    ) async throws -> [SubtitleCue] {
        guard !cues.isEmpty else { return [] }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw TranslationError.apiKeyMissing }
        let selectedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let modelName = selectedModel.isEmpty ? AppSettings.defaultGeminiModel : selectedModel
        let cleanModel = modelName.hasPrefix("models/") ? String(modelName.dropFirst(7)) : modelName
        let allowedModelCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._")
        guard let encodedModel = cleanModel.addingPercentEncoding(withAllowedCharacters: allowedModelCharacters),
              !encodedModel.isEmpty else {
            throw TranslationError.invalidModel
        }
        let trimmedPrompt = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let cacheKey = translationCacheKey(cues, model: cleanModel, prompt: trimmedPrompt)
        if let cached = cachedTranslation(for: cacheKey, matching: cues) {
            return cached
        }

        let chunks = stride(from: 0, to: cues.count, by: batchSize).map { start in
            let end = min(start + batchSize, cues.count)
            return Array(cues[start..<end])
        }

        var translatedChunks = Array<[String]?>(repeating: nil, count: chunks.count)
        try await withThrowingTaskGroup(of: (Int, [String]).self) { group in
            var nextChunk = 0
            let initialRequestCount = min(maximumConcurrentRequests, chunks.count)
            for _ in 0..<initialRequestCount {
                let index = nextChunk
                nextChunk += 1
                let chunk = chunks[index]
                group.addTask {
                    let translated = try await translateChunk(
                        chunk, apiKey: key, model: encodedModel, customPrompt: customPrompt)
                    return (index, translated)
                }
            }

            while let (index, translated) = try await group.next() {
                translatedChunks[index] = translated
                if nextChunk < chunks.count {
                    let index = nextChunk
                    nextChunk += 1
                    let chunk = chunks[index]
                    group.addTask {
                        let translated = try await translateChunk(
                            chunk, apiKey: key, model: encodedModel, customPrompt: customPrompt)
                        return (index, translated)
                    }
                }
            }
        }

        var translatedCues: [SubtitleCue] = []
        for (index, chunk) in chunks.enumerated() {
            guard let translated = translatedChunks[index], translated.count == chunk.count else {
                throw TranslationError.invalidResponse
            }
            translatedCues += zip(chunk, translated).map { cue, text in
                SubtitleCue(startMs: cue.startMs, endMs: cue.endMs, text: text)
            }
        }
        cacheTranslation(translatedCues, for: cacheKey)
        return translatedCues
    }

    private static func translationCacheKey(_ cues: [SubtitleCue], model: String, prompt: String) -> String {
        var data = Data("gemini-subtitle-v1".utf8)
        appendField(model, to: &data)
        appendField(prompt, to: &data)
        for cue in cues {
            appendField(String(cue.startMs), to: &data)
            appendField(String(cue.endMs), to: &data)
            appendField(cue.text, to: &data)
        }
        let digest = SHA256.hash(data: data)
        let hash = digest.map { String(format: "%02x", $0) }.joined()
        return "gemini-subtitle-\(hash)"
    }

    private static func appendField(_ value: String, to data: inout Data) {
        let bytes = Data(value.utf8)
        var length = UInt64(bytes.count).bigEndian
        withUnsafeBytes(of: &length) { data.append(contentsOf: $0) }
        data.append(bytes)
    }

    private static func cachedTranslation(for key: String, matching cues: [SubtitleCue]) -> [SubtitleCue]? {
        guard let value = ShisenStore.shared.getCache(key: key),
              let data = value.data(using: .utf8),
              let translated = try? JSONDecoder().decode([SubtitleCue].self, from: data),
              translated.count == cues.count,
              zip(translated, cues).allSatisfy({ $0.startMs == $1.startMs && $0.endMs == $1.endMs }) else {
            return nil
        }
        return translated
    }

    private static func cacheTranslation(_ cues: [SubtitleCue], for key: String) {
        guard let data = try? JSONEncoder().encode(cues),
              let value = String(data: data, encoding: .utf8) else { return }
        ShisenStore.shared.setCache(key: key, value: value)
    }

    private static func translateChunk(
        _ cues: [SubtitleCue],
        apiKey: String,
        model: String,
        customPrompt: String
    ) async throws -> [String] {
        let userPrompt = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let instructions = userPrompt.isEmpty ? defaultPrompt : "\(defaultPrompt)\n\nAdditional style guidance:\n\(userPrompt)"
        let lines = cues.enumerated().map { index, cue in
            "\(index + 1)\t\(cue.text.replacingOccurrences(of: "\n", with: " "))"
        }.joined(separator: "\n")
        let body: [String: Any] = [
            "contents": [[
                "role": "user",
                "parts": [["text": "\(instructions)\n\n\(lines)"]],
            ]],
            "generationConfig": [
                "temperature": 0.25,
                "responseMimeType": "application/json",
                "responseSchema": [
                    "type": "ARRAY",
                    "items": ["type": "STRING"],
                ],
            ],
        ]
        let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent"
        let response = try await postJSONWithRetry(
            endpoint, jsonObject: body, apiKey: apiKey)
        guard let data = response.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.compactMap({ $0["text"] as? String }).first else {
            throw TranslationError.invalidResponse
        }

        let jsonText = text
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let translatedData = jsonText.data(using: .utf8),
              let translated = try? JSONSerialization.jsonObject(with: translatedData) as? [String],
              translated.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw TranslationError.invalidResponse
        }
        return translated.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private static func postJSONWithRetry(
        _ endpoint: String,
        jsonObject: [String: Any],
        apiKey: String
    ) async throws -> String {
        var retryCount = 0
        while true {
            do {
                return try await ShisenHTTPClient.postJSON(
                    endpoint, jsonObject: jsonObject, headers: ["x-goog-api-key": apiKey])
            } catch ShisenHTTPClient.HTTPError.badStatus(let status, _)
                where status == 429 || (500...599).contains(status) {
                guard retryCount < maximumRetries else {
                    if status == 429 { throw TranslationError.rateLimited }
                    throw TranslationError.serviceUnavailable
                }
                let delay: UInt64 = retryCount == 0 ? 1_000_000_000 : 2_000_000_000
                retryCount += 1
                try await Task.sleep(nanoseconds: delay)
            } catch {
                throw error
            }
        }
    }
}
