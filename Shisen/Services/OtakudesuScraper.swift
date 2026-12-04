// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/service/OtakudesuScraper.java

import Foundation

/// Otakudesu HTML scraper (safety-net stream tier).
/// Mirrors `OtakudesuScraper.java`. The Android code uses Jsoup selectors;
/// this port extracts the same structures with targeted regexes.
enum OtakudesuScraper {
    static let base = NetworkConfig.otakudesuBase

    enum OtakuError: LocalizedError {
        case notFound(String)
        case noStreamURL
        var errorDescription: String? {
            switch self {
            case .notFound(let what): return "Anime tidak ditemukan di Otakudesu: \(what)"
            case .noStreamURL: return "Stream URL tidak ditemukan di server Otakudesu."
            }
        }
    }

    static func searchAnime(_ query: String) async throws -> [Anime] {
        let clean = query.replacingOccurrences(of: "[^\\p{L}\\p{N}\\s-]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let url = base + "/?s=" + HTMLHelper.urlEncode(clean.isEmpty ? query : clean) + "&post_type=anime"
        let html = try await ShisenHTTPClient.getString(url, referer: base + "/")
        var results: [Anime] = []
        // Each result row: <li> ... <h2><a href=".../anime/slug/">Title</a></h2> ...
        let rows = HTMLHelper.allGroups(
            pattern: "<li[^>]*>.*?<a\\b[^>]*href=[\"']([^\"']*/anime/[^\"']*)[\"'][^>]*>(.*?)</a>",
            in: html, groupCount: 2)
        for row in rows {
            var anime = Anime()
            anime.slug = slugFromAnimeURL(row[0])
            anime.title = HTMLHelper.stripTags(row[1])
            if anime.slug.isEmpty || anime.title.isEmpty { continue }
            results.append(anime)
        }
        return results
    }

    static func getEpisodes(slug: String) async throws -> [Episode] {
        let animeURL = slug.hasPrefix("http") ? slug
            : base + "/anime/" + slug.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/"
        let html = try await ShisenHTTPClient.getString(animeURL, referer: base + "/")
        var episodes: [Episode] = []
        var seen = Set<Int>()
        // Episode links: <a href=".../episode/slug-ep-12-sub-indo/">Episode 12</a>
        let links = HTMLHelper.allGroups(
            pattern: "<a\\b[^>]*href=[\"']([^\"']*/episode/[^\"']*)[\"'][^>]*>(.*?)</a>",
            in: html, groupCount: 2)
        for link in links {
            let text = HTMLHelper.stripTags(link[1])
            guard let num = episodeNumber(from: text, url: link[0]), !seen.contains(num) else { continue }
            seen.insert(num)
            var ep = Episode(number: num)
            ep.title = text.isEmpty ? "Episode \(num)" : text
            ep.slug = slugFromEpisodeURL(link[0])
            ep.url = link[0]
            ep.provider = "otakudesu"
            episodes.append(ep)
        }
        return episodes.sorted { $0.number < $1.number }
    }

    static func resolveStream(_ episodeSlugOrURL: String) async throws -> StreamSource {
        let epURL = episodeSlugOrURL.hasPrefix("http") ? episodeSlugOrURL
            : base + "/episode/" + episodeSlugOrURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/"
        let html = try await ShisenHTTPClient.getString(epURL, referer: base + "/")
        // 1) Quality mirrors: .mirrorstream ul.m360/m480/m720 li a[data-content=base64]
        var mirrorQualityURLs: [(quality: String, url: String)] = []
        for quality in ["360p", "480p", "720p"] {
            let key = String(quality.dropLast()) // "360"
            let contents = HTMLHelper.allMatches(
                pattern: "mirrorstream[^>]*>.*?ul[^>]*class=[\"'][^\"']*m\(key)[^\"']*[\"'][\\s\\S]*?</ul>",
                in: html)
            for block in contents {
                for dataContent in HTMLHelper.allMatches(pattern: "data-content=[\"']([^\"']+)[\"']", in: block) {
                    if let decoded = HTMLHelper.base64DecodedString(dataContent),
                       decoded.hasPrefix("http") {
                        mirrorQualityURLs.append((quality, decoded))
                    }
                }
            }
        }
        // 2) Embed iframe (putarin / stream / embed).
        if let iframeSrc = HTMLHelper.firstMatch(
            pattern: "<iframe\\b[^>]*src=[\"']([^\"']*(?:putarin|stream|embed)[^\"']*)[\"']", in: html) {
            var source = try await resolveEmbedPlayer(iframeSrc)
            if !mirrorQualityURLs.isEmpty {
                for (quality, url) in mirrorQualityURLs { source.qualityUrls[quality] = url }
            }
            return source
        }
        // 3) Fallback: first direct mirror URL.
        if let first = mirrorQualityURLs.first {
            var source = StreamSource(url: first.url, quality: first.quality,
                                      server: "Mirror (\(first.quality))",
                                      isHls: first.url.contains(".m3u8"))
            source.provider = "Otakudesu"
            for (quality, url) in mirrorQualityURLs { source.qualityUrls[quality] = url }
            return source
        }
        // 4) Any mirror link at all.
        for dataContent in HTMLHelper.allMatches(pattern: "data-content=[\"']([^\"']+)[\"']", in: html) {
            if let decoded = HTMLHelper.base64DecodedString(dataContent), decoded.hasPrefix("http") {
                var source = StreamSource(url: decoded, quality: "720p", server: "Mirror",
                                          isHls: decoded.contains(".m3u8"))
                source.provider = "Otakudesu"
                return source
            }
        }
        throw OtakuError.noStreamURL
    }

    private static func resolveEmbedPlayer(_ embedURL: String) async throws -> StreamSource {
        let html = try await ShisenHTTPClient.getString(embedURL, referer: base + "/")
        // window.__PX = {...}; — look for a stream URL inside.
        if let pxJSON = HTMLHelper.firstMatch(pattern: "window\\.__PX\\s*=\\s*(\\{[^<]+?\\});", in: html),
           let data = pxJSON.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let url = findStreamURL(in: obj) {
                var source = StreamSource(url: url, quality: "HD", server: "Otakudesu (Embed)",
                                          isHls: url.contains(".m3u8"))
                source.provider = "Otakudesu"
                source.headers["Referer"] = embedURL
                return source
            }
        }
        // Raw .m3u8 / .mp4 URL anywhere in the embed page.
        if let url = HTMLHelper.firstMatch(pattern: "(https?://[^\"'\\s]+\\.m3u8(?:\\?[^\"'\\s]*)?)", in: html) {
            var source = StreamSource(url: url, quality: "HD", server: "Otakudesu (Embed)", isHls: true)
            source.provider = "Otakudesu"
            source.headers["Referer"] = embedURL
            return source
        }
        if let url = HTMLHelper.firstMatch(pattern: "(https?://[^\"'\\s]+\\.mp4(?:\\?[^\"'\\s]*)?)", in: html) {
            var source = StreamSource(url: url, quality: "HD", server: "Otakudesu (Embed)", isHls: false)
            source.provider = "Otakudesu"
            source.headers["Referer"] = embedURL
            return source
        }
        throw OtakuError.noStreamURL
    }

    private static func findStreamURL(in json: Any) -> String? {
        if let dict = json as? [String: Any] {
            for key in ["file", "url", "src", "source", "stream"] {
                if let value = dict[key] as? String, value.hasPrefix("http"),
                   value.contains(".m3u8") || value.contains(".mp4") {
                    return value
                }
            }
            for value in dict.values {
                if let found = findStreamURL(in: value) { return found }
            }
        } else if let array = json as? [Any] {
            for value in array {
                if let found = findStreamURL(in: value) { return found }
            }
        }
        return nil
    }

    private static func slugFromAnimeURL(_ url: String) -> String {
        var slug = url
        if let range = slug.range(of: "/anime/") { slug = String(slug[range.upperBound...]) }
        return slug.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .components(separatedBy: "?").first ?? ""
    }

    private static func slugFromEpisodeURL(_ url: String) -> String {
        var slug = url
        if let range = slug.range(of: "/episode/") { slug = String(slug[range.upperBound...]) }
        return slug.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .components(separatedBy: "?").first ?? ""
    }

    private static func episodeNumber(from text: String, url: String) -> Int? {
        // "Episode 12" / "...-ep-12-..." / "...episode-12..."
        if let m = HTMLHelper.firstMatch(pattern: "(?i)episode\\s*(\\d+)", in: text), let n = Int(m) { return n }
        if let m = HTMLHelper.firstMatch(pattern: "(?i)[-_](?:ep|episode)[-_](\\d+)", in: url), let n = Int(m) { return n }
        return nil
    }
}
