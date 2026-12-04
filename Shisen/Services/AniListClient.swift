// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/service/AniListClient.java

import Foundation

/// AniList GraphQL metadata client (no API key required).
/// Mirrors `AniListClient.java`: seasonal feeds, trending, popular, catalog,
/// genre, schedule, search and franchise relations.
enum AniListClient {
    private static let url = NetworkConfig.anilistGraphQL

    /// Fields requested for every media node. Mirrors `MEDIA_FIELDS`.
    private static let mediaFields = """
        id idMal isAdult title { romaji english native } coverImage { extraLarge large } \
        bannerImage averageScore status format episodes duration season seasonYear \
        description(asHtml: false) genres studios(isMain: true) { nodes { name } } \
        nextAiringEpisode { episode airingAt timeUntilAiring }
        """

    struct SeasonPair { let season: String; let year: Int }

    struct PagedResult {
        var items: [Anime]
        var hasNextPage: Bool
        var total: Int
    }

    struct RelationsResult {
        var seasons: [Anime] = []
        var movies: [Anime] = []
    }

    // MARK: - Season helpers

    /// Mirrors `AniListClient.getCurrentSeasonPair()`.
    /// WINTER Jan–Mar, SPRING Apr–Jun, SUMMER Jul–Sep, FALL Oct–Dec.
    static func currentSeasonPair() -> SeasonPair {
        let cal = Calendar.current
        let month = cal.component(.month, from: Date())
        let year = cal.component(.year, from: Date())
        let season: String
        switch month {
        case 1...3: season = "WINTER"
        case 4...6: season = "SPRING"
        case 7...9: season = "SUMMER"
        default: season = "FALL"
        }
        return SeasonPair(season: season, year: year)
    }

    static func previousSeasonPair(_ cur: SeasonPair) -> SeasonPair {
        let order = ["WINTER", "SPRING", "SUMMER", "FALL"]
        guard let idx = order.firstIndex(of: cur.season) else { return cur }
        if idx == 0 { return SeasonPair(season: "FALL", year: cur.year - 1) }
        return SeasonPair(season: order[idx - 1], year: cur.year)
    }

    /// Mirrors `AniListClient.isLongRunning()`.
    static func isLongRunning(_ anime: Anime) -> Bool {
        if anime.episodesCount > 0 && anime.episodesCount <= 30 { return false }
        if anime.episodesCount > 30 || anime.airedEpisodesCount > 30 { return true }
        let hay = "\(anime.title) \(anime.romajiTitle) \(anime.slug)".lowercased()
        let known = ["one-piece", "one piece", "detective conan", "case closed", "pokemon",
                     "crayon shin-chan", "shin-chan", "doraemon", "chibi maruko-chan",
                     "chibi-maruko", "boruto", "sazae-san", "sazae", "yu-gi-oh"]
        if known.contains(where: { hay.contains($0) }) { return true }
        if anime.episodesCount == 0 && anime.year > 0
            && anime.year < Calendar.current.component(.year, from: Date()) - 1 {
            return true
        }
        return false
    }

    // MARK: - Raw query execution

    private static func executePagedQuery(_ query: String, page: Int, perPage: Int) async throws -> PagedResult {
        let body: [String: Any] = [
            "query": query,
            "variables": ["page": page, "perPage": perPage],
        ]
        let text = try await ShisenHTTPClient.postJSON(url, jsonObject: body)
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = root["data"] as? [String: Any],
              let pageObj = dataObj["Page"] as? [String: Any] else {
            throw ShisenHTTPClient.HTTPError.emptyBody
        }
        let items = parseMediaArray(pageObj)
        let pageInfo = pageObj["pageInfo"] as? [String: Any]
        return PagedResult(items: items,
                           hasNextPage: pageInfo?["hasNextPage"] as? Bool ?? false,
                           total: pageInfo?["total"] as? Int ?? items.count)
    }

    private static func executeQuery(_ query: String, variables: [String: Any] = [:]) async throws -> [String: Any] {
        var body: [String: Any] = ["query": query]
        if !variables.isEmpty { body["variables"] = variables }
        let text = try await ShisenHTTPClient.postJSON(url, jsonObject: body)
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = root["data"] as? [String: Any] else {
            throw ShisenHTTPClient.HTTPError.emptyBody
        }
        return dataObj
    }

    // MARK: - Feeds

    /// Home "Sekarang": current-season airing anime, strict season match,
    /// long-running series excluded. Mirrors `getCurrentSeasonAiring()`.
    static func getCurrentSeasonAiring(page: Int = 1, perPage: Int = 24) async throws -> PagedResult {
        let cur = currentSeasonPair()
        let query = """
            query ($page: Int, $perPage: Int) { Page(page: $page, perPage: $perPage) {
            pageInfo { hasNextPage total currentPage }
            media(season: \(cur.season), seasonYear: \(cur.year), status_not: NOT_YET_RELEASED, sort: POPULARITY_DESC, type: ANIME, genre_not_in: ["Hentai"]) { \(mediaFields) } } }
            """
        let result = try await executePagedQuery(query, page: page, perPage: perPage)
        let seasonalOnly = result.items.filter {
            $0.season.uppercased() == cur.season && $0.year == cur.year && !isLongRunning($0)
        }
        return PagedResult(items: seasonalOnly, hasNextPage: result.hasNextPage, total: result.total)
    }

    /// "Sedang Tayang" dual lane: current season + previous season + long-running.
    /// Mirrors `getMasihTayangDualLane()` (simplified to the three lanes).
    static func getMasihTayangDualLane(page: Int = 1, perPage: Int = 24) async throws -> PagedResult {
        let cur = currentSeasonPair()
        let prev = previousSeasonPair(cur)
        let current = try await getSeasonal(season: cur.season, year: cur.year, page: page, perPage: perPage)
        let previous = try await getSeasonal(season: prev.season, year: prev.year, page: page, perPage: perPage)
        var combined = current.items + previous.items
        // Long-running lane (ongoing, many episodes).
        let longRunningQuery = """
            query ($page: Int, $perPage: Int) { Page(page: $page, perPage: $perPage) {
            pageInfo { hasNextPage total currentPage }
            media(status: RELEASING, sort: POPULARITY_DESC, type: ANIME, genre_not_in: ["Hentai"]) { \(mediaFields) } } }
            """
        if let longRunning = try? await executePagedQuery(longRunningQuery, page: page, perPage: perPage) {
            combined += longRunning.items.filter { isLongRunning($0) }
        }
        // De-duplicate by id, keep order.
        var seen = Set<Int>()
        let deduped = combined.filter { seen.insert($0.id).inserted }
        return PagedResult(items: deduped, hasNextPage: current.hasNextPage || previous.hasNextPage, total: deduped.count)
    }

    static func getTrending(page: Int = 1, perPage: Int = 24) async throws -> PagedResult {
        let query = """
            query ($page: Int, $perPage: Int) { Page(page: $page, perPage: $perPage) {
            pageInfo { hasNextPage total currentPage }
            media(sort: TRENDING_DESC, type: ANIME, genre_not_in: ["Hentai"]) { \(mediaFields) } } }
            """
        return try await executePagedQuery(query, page: page, perPage: perPage)
    }

    static func getSeasonal(season: String, year: Int, page: Int = 1, perPage: Int = 24) async throws -> PagedResult {
        let query = """
            query ($page: Int, $perPage: Int) { Page(page: $page, perPage: $perPage) {
            pageInfo { hasNextPage total currentPage }
            media(season: \(season), seasonYear: \(year), sort: POPULARITY_DESC, type: ANIME, genre_not_in: ["Hentai"]) { \(mediaFields) } } }
            """
        return try await executePagedQuery(query, page: page, perPage: perPage)
    }

    static func getAiring(page: Int = 1, perPage: Int = 24) async throws -> PagedResult {
        let query = """
            query ($page: Int, $perPage: Int) { Page(page: $page, perPage: $perPage) {
            pageInfo { hasNextPage total currentPage }
            media(status: RELEASING, sort: POPULARITY_DESC, type: ANIME, genre_not_in: ["Hentai"]) { \(mediaFields) } } }
            """
        return try await executePagedQuery(query, page: page, perPage: perPage)
    }

    static func getPopular(page: Int = 1, perPage: Int = 24) async throws -> PagedResult {
        let query = """
            query ($page: Int, $perPage: Int) { Page(page: $page, perPage: $perPage) {
            pageInfo { hasNextPage total currentPage }
            media(sort: POPULARITY_DESC, type: ANIME, genre_not_in: ["Hentai"]) { \(mediaFields) } } }
            """
        return try await executePagedQuery(query, page: page, perPage: perPage)
    }

    /// Catalog with format/sort filters. Mirrors `getCatalog()`.
    static func getCatalog(format: String? = nil, sort: String = "POPULARITY_DESC",
                          page: Int = 1, perPage: Int = 24) async throws -> PagedResult {
        let formatClause = (format?.isEmpty == false) ? ", format: \(format!)" : ""
        let query = """
            query ($page: Int, $perPage: Int) { Page(page: $page, perPage: $perPage) {
            pageInfo { hasNextPage total currentPage }
            media(sort: \(sort), type: ANIME\(formatClause), genre_not_in: ["Hentai"]) { \(mediaFields) } } }
            """
        return try await executePagedQuery(query, page: page, perPage: perPage)
    }

    /// Catalog with cross filters (year / season / format / status / genre).
    /// Mirrors `getCatalogCrossFiltered()`.
    static func getCatalogCrossFiltered(format: String? = nil, sort: String = "POPULARITY_DESC",
                                       year: String? = nil, season: String? = nil,
                                       status: String? = nil, genre: String? = nil,
                                       page: Int = 1, perPage: Int = 24) async throws -> PagedResult {
        var clauses = "sort: \(sort), type: ANIME, genre_not_in: [\"Hentai\"]"
        if let year, !year.isEmpty { clauses += ", seasonYear: \(year)" }
        if let season, !season.isEmpty { clauses += ", season: \(season)" }
        if let format, !format.isEmpty { clauses += ", format: \(format)" }
        if let status, !status.isEmpty { clauses += ", status: \(status)" }
        if let genre, !genre.isEmpty { clauses += ", genre_in: [\"\(genre)\"]" }
        let query = """
            query ($page: Int, $perPage: Int) { Page(page: $page, perPage: $perPage) {
            pageInfo { hasNextPage total currentPage }
            media(\(clauses)) { \(mediaFields) } } }
            """
        return try await executePagedQuery(query, page: page, perPage: perPage)
    }

    static func getByGenre(_ genre: String, page: Int = 1, perPage: Int = 24) async throws -> PagedResult {
        let query = """
            query ($page: Int, $perPage: Int, $genre: String) { Page(page: $page, perPage: $perPage) {
            pageInfo { hasNextPage total currentPage }
            media(genre: $genre, sort: POPULARITY_DESC, type: ANIME, genre_not_in: ["Hentai"]) { \(mediaFields) } } }
            """
        let body: [String: Any] = [
            "query": query,
            "variables": ["page": page, "perPage": perPage, "genre": genre],
        ]
        let text = try await ShisenHTTPClient.postJSON(url, jsonObject: body)
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = root["data"] as? [String: Any],
              let pageObj = dataObj["Page"] as? [String: Any] else {
            throw ShisenHTTPClient.HTTPError.emptyBody
        }
        let items = parseMediaArray(pageObj)
        let pageInfo = pageObj["pageInfo"] as? [String: Any]
        return PagedResult(items: items,
                           hasNextPage: pageInfo?["hasNextPage"] as? Bool ?? false,
                           total: pageInfo?["total"] as? Int ?? items.count)
    }

    /// Weekly schedule: airing anime grouped by weekday of `nextAiringEpisode.airingAt`.
    /// Mirrors `getSchedule()` (Android fetches the airing list and groups by day).
    static func getSchedule() async throws -> [Int: [Anime]] {
        let result = try await getAiring(page: 1, perPage: 50)
        var grouped: [Int: [Anime]] = [:]
        let calendar = Calendar.current
        for anime in result.items {
            guard let date = anime.nextAiringDate else { continue }
            let weekday = calendar.component(.weekday, from: date) // 1 = Sunday
            grouped[weekday, default: []].append(anime)
        }
        return grouped
    }

    static func search(_ keyword: String, page: Int = 1, perPage: Int = 24) async throws -> PagedResult {
        let query = """
            query ($page: Int, $perPage: Int, $search: String) { Page(page: $page, perPage: $perPage) {
            pageInfo { hasNextPage total currentPage }
            media(search: $search, sort: SEARCH_MATCH, type: ANIME, genre_not_in: ["Hentai"]) { \(mediaFields) } } }
            """
        let body: [String: Any] = [
            "query": query,
            "variables": ["page": page, "perPage": perPage, "search": keyword],
        ]
        let text = try await ShisenHTTPClient.postJSON(url, jsonObject: body)
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = root["data"] as? [String: Any],
              let pageObj = dataObj["Page"] as? [String: Any] else {
            throw ShisenHTTPClient.HTTPError.emptyBody
        }
        let items = parseMediaArray(pageObj)
        let pageInfo = pageObj["pageInfo"] as? [String: Any]
        return PagedResult(items: items,
                           hasNextPage: pageInfo?["hasNextPage"] as? Bool ?? false,
                           total: pageInfo?["total"] as? Int ?? items.count)
    }

    /// Convenience wrapper returning just the items (used by SearchView).
    static func searchAnime(_ keyword: String) async throws -> [Anime] {
        try await search(keyword).items
    }

    /// Franchise relations (seasons & movies). Mirrors `getRelations()`.
    static func getRelations(animeId: Int, searchTitle: String) async throws -> RelationsResult {
        let query = """
            query ($id: Int) { Media(id: $id, type: ANIME) {
            relations { edges { relationType node { \(mediaFields) } } } } }
            """
        let dataObj = try await executeQuery(query, variables: ["id": animeId])
        var result = RelationsResult()
        guard let media = dataObj["Media"] as? [String: Any],
              let relations = media["relations"] as? [String: Any],
              let edges = relations["edges"] as? [[String: Any]] else {
            return result
        }
        for edge in edges {
            guard let node = edge["node"] as? [String: Any],
                  let anime = parseMediaNode(node) else { continue }
            var related = anime
            related.relationType = edge["relationType"] as? String ?? ""
            let type = related.relationType.uppercased()
            if type.contains("SEQUEL") || type.contains("PREQUEL") || type.contains("PARENT")
                || type.contains("ALTERNATIVE") || type.contains("SPIN_OFF") {
                result.seasons.append(related)
            } else if related.format.uppercased() == "MOVIE" {
                result.movies.append(related)
            } else {
                result.seasons.append(related)
            }
        }
        result.seasons = sortRelationsChronologically(result.seasons)
        result.movies = sortRelationsChronologically(result.movies)
        return result
    }

    static func sortRelationsChronologically(_ list: [Anime]) -> [Anime] {
        let seasonOrder = ["WINTER": 0, "SPRING": 1, "SUMMER": 2, "FALL": 3]
        return list.sorted {
            if $0.year != $1.year { return $0.year < $1.year }
            return (seasonOrder[$0.season.uppercased()] ?? 0) < (seasonOrder[$1.season.uppercased()] ?? 0)
        }
    }

    // MARK: - Parsing

    static func parseMediaArray(_ pageObj: [String: Any]) -> [Anime] {
        guard let mediaArr = pageObj["media"] as? [[String: Any]] else { return [] }
        return mediaArr.compactMap { parseMediaNode($0) }
    }

    /// Mirrors `AniListClient.parseMediaNode()`.
    static func parseMediaNode(_ m: [String: Any]) -> Anime? {
        var a = Anime()
        a.id = m["id"] as? Int ?? 0
        a.anilistId = a.id
        a.idMal = m["idMal"] as? Int ?? 0
        a.isAdult = m["isAdult"] as? Bool ?? false
        if let title = m["title"] as? [String: Any] {
            a.romajiTitle = title["romaji"] as? String ?? ""
            a.title = title["english"] as? String ?? a.romajiTitle
            a.nativeTitle = title["native"] as? String ?? ""
        }
        if let cover = m["coverImage"] as? [String: Any] {
            a.poster = cover["extraLarge"] as? String ?? cover["large"] as? String ?? ""
        }
        a.banner = m["bannerImage"] as? String ?? ""
        let rawScore = m["averageScore"] as? Int ?? 0
        a.score = Double(rawScore)
        a.status = m["status"] as? String ?? ""
        a.format = m["format"] as? String ?? "TV"
        a.episodesCount = m["episodes"] as? Int ?? 0
        a.season = m["season"] as? String ?? ""
        a.year = m["seasonYear"] as? Int ?? 0
        a.synopsis = (m["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        a.genres = m["genres"] as? [String] ?? []
        if let studios = m["studios"] as? [String: Any],
           let nodes = studios["nodes"] as? [[String: Any]],
           let first = nodes.first {
            a.studio = first["name"] as? String ?? ""
        }
        if let next = m["nextAiringEpisode"] as? [String: Any] {
            a.nextAiringEpisode = next["episode"] as? Int ?? 0
            a.airingAt = next["airingAt"] as? Int ?? 0
            a.nextAiringTime = next["timeUntilAiring"] as? Int ?? 0
        }
        if a.id == 0 { return nil }
        return a
    }
}
