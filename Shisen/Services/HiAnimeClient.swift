// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/service/HiAnimeClient.java
//
// NOTE on decryption: the Megaplay payload is AES-256-CBC encrypted. The key
// material lives in Secrets.swift and is intentionally empty in this project
// (see Secrets.swift for where to copy it from your own Android source).
// Until filled in, `resolveMegaplay` throws and the resolver falls through
// to the next tier.

import Foundation

/// HiAnime scraping + stream resolving client. Mirrors `HiAnimeClient.java`.
enum HiAnimeClient {
    static let base = NetworkConfig.hiAnimeBase

    enum HiAnimeError: LocalizedError {
        case noNumericId(String)
        case noEmbedServer(String)
        case noDataId
        case noMasterURL
        case keysNotConfigured

        var errorDescription: String? {
            switch self {
            case .noNumericId(let slug): return "ID numerik HiAnime tidak ditemukan pada slug: \(slug)"
            case .noEmbedServer(let epId): return "Tidak ada server embed pada HiAnime untuk epId \(epId)"
            case .noDataId: return "data-id Megaplay tidak ditemukan"
            case .noMasterURL: return "Megaplay sources tidak memuat master URL m3u8"
            case .keysNotConfigured: return "Kunci dekripsi Megaplay belum diisi (lihat Secrets.swift)"
            }
        }
    }

    // MARK: - Search & browse

    static func searchAnime(_ query: String) async throws -> [Anime] {
        let clean = query.replacingOccurrences(of: "[^\\p{L}\\p{N}\\s-]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let q = clean.isEmpty ? query.trimmingCharacters(in: .whitespacesAndNewlines) : clean
        let url = base + "/search?keyword=" + HTMLHelper.urlEncode(q)
        let html = try await ShisenHTTPClient.getString(url, referer: base + "/")
        return parseCardsFromHTML(html)
    }

    /// Genre list from HiAnime /browse (fallback for MAL/HiAnime genre browsing).
    /// Mirrors `browseByGenre()`. "hentai" is always refused.
    static func browseByGenre(_ genreSlug: String, page: Int = 1) async throws -> [Anime] {
        let slug = genreSlug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !slug.isEmpty, !slug.contains("hentai") else { return [] }
        let url = base + "/browse?genre=" + HTMLHelper.urlEncode(slug) + "&page=" + String(max(1, page))
        let html = try await ShisenHTTPClient.getString(url, referer: base + "/")
        return parseCardsFromHTML(html)
    }

    /// Parse `.flw-item` / `.film-item` cards from a HiAnime listing page.
    /// The Android code uses Jsoup CSS selectors; this port splits the HTML
    /// into card chunks and extracts the same fields with regexes.
    static func parseCardsFromHTML(_ html: String) -> [Anime] {
        var results: [Anime] = []
        // Split into card chunks on the card container markers.
        var chunks: [String] = []
        for marker in ["flw-item", "film-item"] {
            let parts = html.components(separatedBy: marker)
            if parts.count > 2 {
                chunks = Array(parts.dropFirst())
                break
            }
        }
        if chunks.isEmpty {
            // Fallback: every /watch/ link on the page.
            let anchors = HTMLHelper.allGroups(
                pattern: "<a\\b[^>]*href=[\"']([^\"']*/watch/[^\"']*)[\"'][^>]*>",
                in: html, groupCount: 1)
            for group in anchors {
                if let anime = animeFromWatchHref(group[0]) { results.append(anime) }
            }
            return dedupBySlug(results)
        }
        for chunk in chunks {
            // The chunk starts right after the marker; take up to the next card marker.
            let endMarkers = ["flw-item", "film-item"]
            var text = chunk
            for marker in endMarkers {
                if let range = text.range(of: marker) { text = String(text[..<range.lowerBound]) }
            }
            guard let href = HTMLHelper.firstMatch(
                pattern: "<a\\b[^>]*href=[\"']([^\"']*watch/[^\"']*)[\"']",
                in: text) else { continue }
            var anime = Anime()
            anime.slug = slugFromWatchHref(href)
            if let title = HTMLHelper.firstMatch(
                pattern: "<a\\b[^>]*href=[\"'][^\"']*watch/[^\"']*[\"'][^>]*title=[\"']([^\"']*)[\"']",
                in: text) {
                anime.title = HTMLHelper.decodeEntities(title)
            }
            if let romaji = HTMLHelper.firstMatch(
                pattern: "data-jname=[\"']([^\"']*)[\"']", in: text), !romaji.isEmpty, romaji.lowercased() != "null" {
                anime.romajiTitle = HTMLHelper.decodeEntities(romaji)
            }
            if anime.title.isEmpty {
                // Anchor text as last resort.
                if let anchorText = HTMLHelper.firstMatch(
                    pattern: "<a\\b[^>]*href=[\"'][^\"']*watch/[^\"']*[\"'][^>]*>([^<]*)</a>",
                    in: text) {
                    anime.title = HTMLHelper.stripTags(anchorText)
                }
            }
            if let poster = HTMLHelper.firstMatch(
                pattern: "<img\\b[^>]*data-src=[\"']([^\"']*)[\"']", in: text) {
                anime.poster = poster
            } else if let poster = HTMLHelper.firstMatch(
                pattern: "<img\\b[^>]*src=[\"']([^\"']*)[\"']", in: text) {
                anime.poster = poster
            }
            if let sub = HTMLHelper.firstMatch(
                pattern: "tick-sub[^>]*>([0-9]+)<", in: text),
               let eps = Int(sub) {
                anime.airedEpisodesCount = eps
                anime.epsCounter = "\(eps) Ep"
            }
            if let type = HTMLHelper.firstMatch(
                pattern: "fdi-item[^>]*>([^<]+)<", in: text) {
                anime.format = HTMLHelper.stripTags(type)
            }
            let low = (anime.slug + anime.title + anime.romajiTitle).lowercased()
            if low.contains("hentai") { continue }
            if anime.slug.isEmpty || anime.title.isEmpty { continue }
            results.append(anime)
        }
        return dedupBySlug(results)
    }

    private static func dedupBySlug(_ list: [Anime]) -> [Anime] {
        var seen = Set<String>()
        return list.filter { seen.insert($0.slug).inserted }
    }

    private static func animeFromWatchHref(_ href: String) -> Anime? {
        var anime = Anime()
        anime.slug = slugFromWatchHref(href)
        if anime.slug.isEmpty { return nil }
        return anime
    }

    private static func slugFromWatchHref(_ href: String) -> String {
        var slug = href
        if let range = slug.range(of: "/watch/") { slug = String(slug[range.upperBound...]) }
        else if let range = slug.range(of: "hianime.at/") { slug = String(slug[range.upperBound...]) }
        if slug.hasPrefix("/") { slug.removeFirst() }
        if let q = slug.firstIndex(of: "?") { slug = String(slug[..<q]) }
        while slug.hasSuffix("/") { slug.removeLast() }
        return slug
    }

    // MARK: - Episodes

    static func getEpisodes(slug: String) async throws -> [Episode] {
        let numericId = extractNumericId(slug)
        guard !numericId.isEmpty else { throw HiAnimeError.noNumericId(slug) }
        let url = base + "/api/theme/episode/list/" + numericId
        let jsonStr = try await fetchString(url, referer: base + "/")
        var html = jsonStr
        if let data = jsonStr.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let htmlStr = obj["html"] as? String {
            html = htmlStr
        }
        return parseEpisodesFromHTML(html, slug: slug)
    }

    /// Mirrors `HiAnimeClient.parseEpisodesFromHtml()` (DOM + regex fallback).
    static func parseEpisodesFromHTML(_ html: String, slug: String) -> [Episode] {
        var list: [Episode] = []
        var seen = Set<Int>()
        // data-number="N" ... data-id="M" in either order.
        let groups = HTMLHelper.allGroups(
            pattern: "(?:data-number=[\"']([0-9]+)[\"'][^>]*?data-id=[\"']([0-9]+)[\"']|data-id=[\"']([0-9]+)[\"'][^>]*?data-number=[\"']([0-9]+)[\"'])",
            in: html, groupCount: 4)
        for g in groups {
            let numStr = !g[0].isEmpty ? g[0] : g[3]
            let idStr = !g[1].isEmpty ? g[1] : g[2]
            guard let epNo = Int(numStr), !idStr.isEmpty, !seen.contains(epNo) else { continue }
            seen.insert(epNo)
            var ep = Episode(number: epNo)
            ep.epId = idStr
            ep.slug = slug
            ep.provider = "hianime"
            list.append(ep)
        }
        // Titles from title="..." on the same element, best effort.
        // HiAnime menaruh title SEBELUM data-number
        // (<a title="Let You Down" ... data-number="1" ...>), jadi pola
        // lama (data-number dulu baru title) tidak pernah cocok dan
        // semua judul episode jatuh ke "Episode N". Coba kedua urutan.
        let titlesAfter = HTMLHelper.allGroups(
            pattern: "data-number=[\"']([0-9]+)[\"'][^>]*title=[\"']([^\"']*)[\"']",
            in: html, groupCount: 2)
        for t in titlesAfter {
            if let num = Int(t[0]), let idx = list.firstIndex(where: { $0.number == num }), !t[1].isEmpty {
                list[idx].title = HTMLHelper.decodeEntities(t[1])
            }
        }
        let titlesBefore = HTMLHelper.allGroups(
            pattern: "title=[\"']([^\"']*)[\"'][^>]*data-number=[\"']([0-9]+)[\"']",
            in: html, groupCount: 2)
        for t in titlesBefore {
            if let num = Int(t[1]), let idx = list.firstIndex(where: { $0.number == num }), !t[0].isEmpty {
                list[idx].title = HTMLHelper.decodeEntities(t[0])
            }
        }
        return list.sorted { $0.number < $1.number }
    }

    // MARK: - Stream resolving

    static func resolveStream(epId: String) async throws -> StreamSource {
        let serversURL = base + "/api/theme/episode/servers?episodeId=" + epId
        let respStr = try await fetchString(serversURL, referer: base + "/")
        var html = respStr
        if let data = respStr.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let htmlStr = obj["html"] as? String {
            html = htmlStr
        }
        var embedCandidates: [String] = []
        for b64 in HTMLHelper.allMatches(pattern: "data-hash=[\"']([^\"']+)[\"']", in: html) {
            if let embed = HTMLHelper.base64DecodedString(b64)?.trimmingCharacters(in: .whitespacesAndNewlines),
               embed.hasPrefix("http") {
                embedCandidates.append(embed)
            }
        }
        guard !embedCandidates.isEmpty else { throw HiAnimeError.noEmbedServer(epId) }
        // Prioritize Megaplay.
        embedCandidates.sort {
            ($0.contains("megaplay") ? 0 : 1) < ($1.contains("megaplay") ? 0 : 1)
        }
        var lastError: Error?
        for embedURL in embedCandidates {
            do {
                if embedURL.contains("zokoanime") || embedURL.contains("dramahot") {
                    let pageHTML = try await fetchString(embedURL, referer: base + "/")
                    return try ZokoAnimeParser.parseEmbed(pageHTML, embedURL: embedURL)
                }
                return try await resolveMegaplay(embedURL)
            } catch {
                lastError = error
            }
        }
        throw lastError ?? HiAnimeError.noEmbedServer(epId)
    }

    static func resolveMegaplay(_ embedURL: String, referer: String? = nil) async throws -> StreamSource {
        let pageHTML = try await fetchString(embedURL, referer: referer ?? base + "/")
        var dataId = HTMLHelper.firstMatch(
            pattern: "(?:data-id|data-video-id|data-source-id)=[\"']([a-zA-Z0-9_-]+)[\"']", in: pageHTML)
        if dataId == nil || dataId!.isEmpty {
            dataId = HTMLHelper.firstMatch(
                pattern: "(?:videoId|sourceId|episodeId|cid|cidu|id)\\s*[:=]\\s*[\"']?([a-zA-Z0-9_-]+)[\"']?",
                in: pageHTML)
        }
        if dataId == nil || dataId!.isEmpty {
            if let url = URL(string: embedURL),
               let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "id" })?.value, !id.isEmpty {
                dataId = id
            }
        }
        guard let dataId, !dataId.isEmpty else { throw HiAnimeError.noDataId }
        guard let embedURLObj = URL(string: embedURL), let host = embedURLObj.host else {
            throw HiAnimeError.noDataId
        }
        let origin = "\(embedURLObj.scheme ?? "https")://\(host)"
        let apiURL = origin + "/stream/getSourcesNew?id=" + dataId
        var jsonStr: String
        do {
            jsonStr = try await fetchString(apiURL, referer: embedURL)
        } catch {
            jsonStr = try await fetchString(origin + "/stream/getSources?id=" + dataId, referer: embedURL)
        }
        guard let data = jsonStr.data(using: .utf8),
              let cfg = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HiAnimeError.noMasterURL
        }
        var masterURL = ""
        if let sources = cfg["sources"] as? [[String: Any]], let first = sources.first {
            masterURL = first["file"] as? String ?? ""
        }
        if masterURL.isEmpty, let enc = cfg["enc"] as? String {
            guard let key = Secrets.megaplayKey, let iv = Secrets.megaplayIV else {
                throw HiAnimeError.keysNotConfigured
            }
            if let decJSON = CryptoHelper.decryptMegaPayload(enc, key: key, iv: iv),
               let decData = decJSON.data(using: .utf8),
               let decObj = try? JSONSerialization.jsonObject(with: decData) as? [String: Any] {
                masterURL = decObj["file"] as? String ?? ""
            }
        }
        guard !masterURL.isEmpty else { throw HiAnimeError.noMasterURL }
        if masterURL.hasPrefix("/") { masterURL = origin + masterURL }

        var source = StreamSource(url: masterURL, quality: "HD", server: "HiAnime (Megaplay)", isHls: true)
        source.provider = "HiAnime"
        source.headers["Referer"] = origin + "/"
        source.headers["Origin"] = origin

        if let tracks = cfg["tracks"] as? [[String: Any]] {
            for track in tracks {
                let kind = (track["kind"] as? String ?? "").lowercased()
                guard kind == "captions" || kind == "subtitles" else { continue }
                let file = track["file"] as? String ?? ""
                guard !file.isEmpty else { continue }
                let label = track["label"] as? String ?? "English"
                let isDefault = track["default"] as? Bool ?? false
                let lang = SubtitleTrack.inferLanguage(label: label, rawLang: track["lang"] as? String ?? "")
                source.subtitles.append(SubtitleTrack(url: file, language: lang, label: label,
                                                      isDefault: isDefault, referer: origin + "/"))
            }
        }
        // Intro / outro (skip OP/ED) from the Megaplay config.
        var skips = SkipResult()
        if let intro = cfg["intro"] as? [String: Any] {
            let start = intro["start"] as? Double ?? 0
            let end = intro["end"] as? Double ?? 0
            if end > start && (end - start) >= 5.0 {
                skips.intro = SkipInterval(start: start, end: end, type: "op")
            }
        }
        if let outro = cfg["outro"] as? [String: Any] {
            let start = outro["start"] as? Double ?? 0
            let end = outro["end"] as? Double ?? 0
            if end > start && (end - start) >= 5.0 {
                skips.outro = SkipInterval(start: start, end: end, type: "ed")
            }
        }
        if skips.intro != nil || skips.outro != nil { source.skipTimes = skips }
        return source
    }

    // MARK: - Helpers

    /// Extract the numeric id from a HiAnime slug ("one-piece-100" -> "100").
    static func extractNumericId(_ slug: String) -> String {
        if let m = HTMLHelper.firstMatch(pattern: "-(\\d+)(?:[/?#]|$)", in: slug) { return m }
        if slug.allSatisfy({ $0.isNumber }) && !slug.isEmpty { return slug }
        return ""
    }

    private static func fetchString(_ url: String, referer: String) async throws -> String {
        var headers: [String: String] = [:]
        if url.contains("getSources") || url.contains("/api/") {
            headers["X-Requested-With"] = "XMLHttpRequest"
        }
        return try await ShisenHTTPClient.getString(url, headers: headers, referer: referer)
    }
}
