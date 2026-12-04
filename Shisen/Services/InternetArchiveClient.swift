// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/service/InternetArchiveClient.java

import Foundation

/// Internet Archive fallback tier (classic/retro titles).
/// Mirrors `InternetArchiveClient.java`: advancedsearch for the title
/// (mediatype:movies), then metadata files → direct video download URL.
enum InternetArchiveClient {
    static let base = "https://archive.org"

    enum ArchiveError: LocalizedError {
        case noCandidate
        case noVideoFile
        var errorDescription: String? {
            switch self {
            case .noCandidate: return "Tidak ada kandidat arsip di Internet Archive"
            case .noVideoFile: return "Tidak ada file video yang cocok di arsip"
            }
        }
    }

    static func searchAndResolve(anime: Anime, episode: Episode) async throws -> StreamSource {
        let title = (!anime.romajiTitle.isEmpty && anime.romajiTitle.lowercased() != "null")
            ? anime.romajiTitle : anime.title
        let q = "(\(title)) AND mediatype:movies"
        let searchURL = base + "/advancedsearch.php?q=" + HTMLHelper.urlEncode(q)
            + "&fl[]=identifier,title,description,downloads&sort[]=downloads+desc&rows=8&output=json"
        let body = try await ShisenHTTPClient.getString(searchURL)
        guard let data = body.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let response = root["response"] as? [String: Any],
              let docs = response["docs"] as? [[String: Any]] else {
            throw ArchiveError.noCandidate
        }
        let identifiers = docs.compactMap { $0["identifier"] as? String }.filter { !$0.isEmpty }
        guard !identifiers.isEmpty else { throw ArchiveError.noCandidate }
        // Prefer identifiers whose title best matches the anime title.
        var ranked = identifiers
        if let best = docs.max(by: {
            TitleMatcher.matchScore(anime: anime,
                                    candidate: Anime(title: $0["title"] as? String ?? ""),
                                    target: anime.title, alt: anime.romajiTitle)
            < TitleMatcher.matchScore(anime: anime,
                                      candidate: Anime(title: $1["title"] as? String ?? ""),
                                      target: anime.title, alt: anime.romajiTitle)
        }), let bestId = best["identifier"] as? String {
            ranked.removeAll { $0 == bestId }
            ranked.insert(bestId, at: 0)
        }
        for identifier in ranked {
            if let source = try? await resolveEpisodeFromMetadata(identifier: identifier,
                                                                  targetEpisode: episode.number) {
                return source
            }
        }
        throw ArchiveError.noVideoFile
    }

    static func resolveEpisodeFromMetadata(identifier: String, targetEpisode: Int) async throws -> StreamSource {
        let metadataURL = base + "/metadata/" + identifier
        let body = try await ShisenHTTPClient.getString(metadataURL)
        guard let data = body.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let files = root["files"] as? [[String: Any]] else {
            throw ArchiveError.noVideoFile
        }
        // Video files, prefer the one whose name contains the episode number.
        let videos = files.compactMap { file -> (name: String, format: String)? in
            guard let name = file["name"] as? String else { return nil }
            let lower = name.lowercased()
            guard lower.hasSuffix(".mp4") || lower.hasSuffix(".mkv") || lower.hasSuffix(".m3u8") else { return nil }
            return (name, file["format"] as? String ?? "")
        }
        guard !videos.isEmpty else { throw ArchiveError.noVideoFile }
        let epMarker = String(format: "%02d", targetEpisode)
        let best = videos.first { $0.name.contains(epMarker) || $0.name.contains("e\(targetEpisode)") }
            ?? videos.sorted { $0.name < $1.name }.first!
        let videoURL = buildDownloadURL(identifier: identifier, filePath: best.name)
        var source = StreamSource(url: videoURL, quality: "SD",
                                  server: "Internet Archive (\(identifier))", isHls: best.name.hasSuffix(".m3u8"))
        source.provider = "Internet Archive"
        // Attach subtitle files from the same item, if any.
        for file in files {
            guard let name = file["name"] as? String else { continue }
            let lower = name.lowercased()
            guard lower.hasSuffix(".srt") || lower.hasSuffix(".vtt") else { continue }
            let label = name.contains("ind") || name.contains("id.") ? "Indonesia" : "English"
            let lang = SubtitleTrack.inferLanguage(label: label, rawLang: "")
            source.subtitles.append(SubtitleTrack(url: buildDownloadURL(identifier: identifier, filePath: name),
                                                  language: lang, label: label))
        }
        return source
    }

    static func buildDownloadURL(identifier: String, filePath: String) -> String {
        let encoded = filePath.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        return base + "/download/" + identifier + "/" + encoded
    }
}

// Convenience init used by the title matcher above.
private extension Anime {
    init(title: String) {
        self.init()
        self.title = title
    }
}
