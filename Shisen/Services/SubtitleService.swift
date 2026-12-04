// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/subtitle/AnimeToshoClient.java
//              + id/shisen/app/data/subtitle/OpenSubtitlesClient.java
//              + id/shisen/app/data/subtitle/KitsunekkoClient.java

import Foundation

/// One downloadable external subtitle file found by a subtitle provider.
struct SubtitleSearchResult: Identifiable {
    var id: String
    var label: String
    var downloadURL: String
    var provider: String
    /// 0 = not yet downloaded/parsed.
    var cueCount: Int
}

/// External subtitle search across AnimeTosho, OpenSubtitles (via Stremio)
/// and Kitsunekko. Mirrors the three `*Client.searchAsync()` methods.
enum SubtitleService {
    // MARK: - AnimeTosho

    /// Search AnimeTosho for Indonesian (and optionally English) subtitles.
    /// Mirrors `AnimeToshoClient.searchAsync()`.
    static func searchAnimeTosho(title: String, episode: Int,
                                 isMovie: Bool = false, includeEnglish: Bool = false) async -> [SubtitleSearchResult] {
        let season = TitleMatcher.extractSeasonNumber(title)
        let cleanTitle = cleanAnimeTitle(title)
        var queries: [String] = []
        if isMovie {
            queries.append(cleanTitle)
        } else {
            if season > 1 {
                queries.append("\(cleanTitle) S\(String(format: "%02d", season))E\(String(format: "%02d", episode))")
            } else {
                queries.append("\(cleanTitle) S01E\(String(format: "%02d", episode))")
            }
            queries.append("\(cleanTitle) \(String(format: "%02d", episode))")
        }
        var idResults: [SubtitleSearchResult] = []
        var enResults: [SubtitleSearchResult] = []
        for q in queries {
            if !idResults.isEmpty || (includeEnglish && !enResults.isEmpty) { break }
            let url = "https://feed.animetosho.net/json?q=" + HTMLHelper.urlEncode(q)
            guard let body = try? await ShisenHTTPClient.getString(url),
                  let data = body.data(using: .utf8),
                  let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { continue }
            var viewsFetched = 0
            for item in items.prefix(15) {
                let torrentTitle = item["article_title"] as? String
                    ?? item["title"] as? String
                    ?? item["torrent_name"] as? String ?? ""
                guard let tId = item["id"] as? String, !tId.isEmpty else { continue }
                guard isMatchingTorrent(torrentTitle, cleanTitle: cleanTitle, season: season,
                                        episode: episode, isMovie: isMovie, includeEnglish: includeEnglish) else { continue }
                if viewsFetched >= 2 { break }
                viewsFetched += 1
                let viewURL = "https://animetosho.net/view/" + tId
                guard let html = try? await ShisenHTTPClient.getString(viewURL) else { continue }
                let attachments = HTMLHelper.allGroups(
                    pattern: "<a[^>]+href=[\"'](/download/\\d+/subs/file/(\\d+))[\"'][^>]*>([^<]+)</a>",
                    in: html, groupCount: 3)
                for att in attachments {
                    let href = att[0]
                    let fileId = att[1]
                    let label = att[2].trimmingCharacters(in: .whitespacesAndNewlines)
                    let dlURL = "https://animetosho.net" + href
                    if isIndonesianLabel(label) {
                        idResults.append(SubtitleSearchResult(id: "at_\(fileId)", label: "[ID] \(label)",
                                                              downloadURL: dlURL, provider: "AnimeTosho", cueCount: 0))
                    } else if includeEnglish && isEnglishLabel(label) {
                        enResults.append(SubtitleSearchResult(id: "at_\(fileId)", label: "[EN] \(label)",
                                                              downloadURL: dlURL, provider: "AnimeTosho", cueCount: 0))
                    }
                }
            }
        }
        return idResults + enResults
    }

    // MARK: - OpenSubtitles (via Stremio)

    /// Search OpenSubtitles via the Stremio addon. Mirrors `OpenSubtitlesClient.searchAsync()`.
    static func searchOpenSubtitles(title: String, episode: Int,
                                    isMovie: Bool = false, langMode: String = "id") async -> [SubtitleSearchResult] {
        let season = TitleMatcher.extractSeasonNumber(title)
        let cleanTitle = cleanAnimeTitle(title)
        guard let imdbId = await resolveImdbId(title: cleanTitle, isMovie: isMovie), !imdbId.isEmpty else {
            return []
        }
        let stremioURL = isMovie
            ? "https://opensubtitles-v3.strem.io/subtitles/movie/\(imdbId).json"
            : "https://opensubtitles-v3.strem.io/subtitles/series/\(imdbId):\(season):\(episode).json"
        guard let body = try? await ShisenHTTPClient.getString(stremioURL),
              let data = body.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let subs = json["subtitles"] as? [[String: Any]] else { return [] }
        let wantId = langMode.lowercased() == "id" || langMode.lowercased() == "both"
        let wantEn = langMode.lowercased() == "en" || langMode.lowercased() == "eng" || langMode.lowercased() == "both"
        var idList: [SubtitleSearchResult] = []
        var enList: [SubtitleSearchResult] = []
        for (index, sub) in subs.enumerated() {
            let lang = (sub["lang"] as? String ?? "").lowercased()
            let fileId = sub["id"] as? String ?? String(index)
            let dlURL = sub["url"] as? String ?? ""
            guard !dlURL.isEmpty else { continue }
            let isId = lang == "id" || lang == "ind" || lang == "indonesian"
            let isEn = lang == "en" || lang == "eng" || lang == "english"
            let label = sub["lang"] as? String ?? lang
            if wantId && isId {
                idList.append(SubtitleSearchResult(id: "os_\(fileId)", label: "[ID] \(label)",
                                                   downloadURL: dlURL, provider: "OpenSubtitles", cueCount: 0))
            } else if wantEn && isEn {
                enList.append(SubtitleSearchResult(id: "os_\(fileId)", label: "[EN] \(label)",
                                                   downloadURL: dlURL, provider: "OpenSubtitles", cueCount: 0))
            }
        }
        return idList + enList
    }

    private static func resolveImdbId(title: String, isMovie: Bool) async -> String? {
        let catalogType = isMovie ? "movie" : "series"
        let url = "https://v3-cinemeta.strem.io/catalog/\(catalogType)/top/search="
            + HTMLHelper.urlEncode(title) + ".json"
        guard let body = try? await ShisenHTTPClient.getString(url),
              let data = body.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let metas = json["metas"] as? [[String: Any]] else { return nil }
        for meta in metas.prefix(4) {
            let imdb = meta["imdb_id"] as? String ?? meta["id"] as? String ?? ""
            if imdb.hasPrefix("tt") { return imdb }
        }
        return nil
    }

    // MARK: - Kitsunekko

    /// Search Kitsunekko's subtitle directory listings.
    /// Mirrors `KitsunekkoClient.searchAsync()`.
    static func searchKitsunekko(title: String, episode: Int,
                                 includeJapanese: Bool = false) async -> [SubtitleSearchResult] {
        var results: [SubtitleSearchResult] = []
        let roots = [
            ("en", "https://kitsunekko.net/dirlist.php?dir=subtitles%2F"),
        ] + (includeJapanese
             ? [("ja", "https://kitsunekko.net/dirlist.php?dir=subtitles%2Fjapanese%2F")]
             : [])
        for (lang, rootURL) in roots {
            if let found = try? await searchKitsunekkoRoot(rootURL, lang: lang, title: title, episode: episode) {
                results += found
            }
        }
        return results
    }

    private static func searchKitsunekkoRoot(_ rootURL: String, lang: String,
                                             title: String, episode: Int) async throws -> [SubtitleSearchResult] {
        let html = try await ShisenHTTPClient.getString(rootURL)
        let slug = TitleMatcher.normalize(title).replacingOccurrences(of: " ", with: "_")
        let epMarker = String(format: "%02d", episode)
        var results: [SubtitleSearchResult] = []
        let links = HTMLHelper.allGroups(
            pattern: "<a\\b[^>]*href=[\"']([^\"']+\\.(?:ass|srt|vtt))[\"'][^>]*>([^<]*)</a>",
            in: html, groupCount: 2)
        for link in links {
            let href = link[0]
            let label = link[1]
            let hay = (href + " " + label).lowercased()
            guard hay.contains(slug) || hay.contains(TitleMatcher.normalize(title)) else { continue }
            guard hay.contains("e\(episode)") || hay.contains(epMarker) || hay.contains("-\(episode).") else { continue }
            let fullURL = href.hasPrefix("http") ? href : "https://kitsunekko.net/" + href.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            results.append(SubtitleSearchResult(id: "kk_\(fullURL.hashValue)", label: "[\(lang.uppercased())] \(label)",
                                                downloadURL: fullURL, provider: "Kitsunekko", cueCount: 0))
        }
        return results
    }

    // MARK: - Download & parse

    /// Download a subtitle file and parse it into cues.
    static func downloadCues(_ result: SubtitleSearchResult) async throws -> [SubtitleCue] {
        let text = try await ShisenHTTPClient.getString(result.downloadURL)
        return SubtitleParser.parse(text)
    }

    // MARK: - Matching helpers (mirrors AnimeToshoClient)

    static func isMatchingTorrent(_ torrentTitle: String, cleanTitle: String, season: Int,
                                  episode: Int, isMovie: Bool, includeEnglish: Bool) -> Bool {
        let t = torrentTitle.lowercased()
        let c = cleanTitle.lowercased()
        guard t.contains(c) || TitleMatcher.normalize(torrentTitle) == TitleMatcher.normalize(cleanTitle) else {
            return false
        }
        if !isMovie {
            let epMarker = String(format: "%02d", episode)
            let hasEp = t.contains("e\(epMarker)") || t.contains(" \(epMarker) ") || t.contains("-\(epMarker)")
            guard hasEp else { return false }
            if season > 1 {
                let seasonMarker = "s\(String(format: "%02d", season))"
                guard t.contains(seasonMarker) else { return false }
            }
        }
        return true
    }

    static func isIndonesianLabel(_ label: String) -> Bool {
        let l = label.lowercased()
        return l.contains("[ind,") || l.contains("[ind ") || l.contains("(ind)")
            || l.contains("indonesian") || l.contains("bahasa indonesia")
            || l.contains("cr [ind") || l.contains("[may,") || l.contains("malay")
    }

    static func isEnglishLabel(_ label: String) -> Bool {
        let l = label.lowercased()
        return l.contains("[eng,") || l.contains("[eng]") || l.contains("[enm,")
            || l.contains("[en]") || l.contains("english")
    }

    static func cleanAnimeTitle(_ title: String) -> String {
        var t = title
        // Strip season markers ("Season 2", "S2", "Part 2", ...) for the search query.
        t = t.replacingOccurrences(of: "(?i)\\s+(season|s)\\s*\\d+\\s*$", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\s+part\\s+\\d+\\s*$", with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - TitleMatcher additions used by subtitle search

extension TitleMatcher {
    /// Extract "Season N" from a title ("One Piece Season 2" -> 2, else 1).
    static func extractSeasonNumber(_ title: String) -> Int {
        if let m = HTMLHelper.firstMatch(pattern: "(?i)season\\s*(\\d+)", in: title), let n = Int(m) { return n }
        if let m = HTMLHelper.firstMatch(pattern: "(?i)\\bs(\\d+)\\b", in: title), let n = Int(m), n > 1 { return n }
        return 1
    }
}
