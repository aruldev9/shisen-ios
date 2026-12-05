// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/model/Anime.java
//              + id/shisen/app/data/service/AniListClient.java (parseMediaNode)

import Foundation

/// Anime metadata. Mirrors `Anime.java` + the AniList GraphQL media node.
/// `id` is the AniList id (also used by AniChan); `idMal` is the MyAnimeList id
/// (used by AniSkip, Hianimes.se and Internet Archive).
struct Anime: Identifiable, Codable, Hashable {
    var id: Int = 0
    var idMal: Int = 0
    var anilistId: Int = 0
    var slug: String = ""
    var title: String = ""
    var romajiTitle: String = ""
    var nativeTitle: String = ""
    var poster: String = ""
    var banner: String = ""
    var score: Double = 0.0
    var status: String = ""
    var format: String = "TV"
    var episodesCount: Int = 0
    var airedEpisodesCount: Int = 0
    var nextAiringEpisode: Int = 0
    var nextAiringTime: Int = 0
    /// UNIX epoch (seconds) when the next episode airs.
    var airingAt: Int = 0
    var airingDay: String = ""
    var epsCounter: String = ""
    var season: String = ""
    var year: Int = 0
    var synopsis: String = ""
    var genres: [String] = []
    var studio: String = ""
    var isAdult: Bool = false
    var isFavorite: Bool = false
    var lastPlayedEp: Int = 0
    var lastPlayedProgressMs: Int64 = 0
    var lastPlayedAt: String = ""

    // Dual-lane header rows (home feed section headers)
    var isHeader: Bool = false
    var headerType: String = ""
    var headerTitle: String = ""
    var headerSubtitle: String = ""
    var isLongRunning: Bool = false

    // Franchise relations (seasons & movies)
    var relationType: String = ""
    var relationLabel: String = ""

    /// Display title: Romaji first, then English title, then fallback.
    /// Mirrors `Anime.getDisplayTitle()`.
    var displayTitle: String {
        let r = romajiTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !r.isEmpty && r.lowercased() != "null" { return r }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty && t.lowercased() != "null" { return t }
        return "Anime"
    }

    /// Secondary English title when it differs from the Romaji title.
    var secondaryEnglishTitle: String {
        let primary = displayTitle
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty && t.lowercased() != "null" && t.lowercased() != primary.lowercased() {
            return t
        }
        return ""
    }

    /// Prefer an English title when available, otherwise use the native title
    /// so automatic translation can recognize non-Latin source languages.
    var titleForIndonesianTranslation: String {
        let english = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !english.isEmpty && english.lowercased() != "null"
            && english.caseInsensitiveCompare(romajiTitle) != .orderedSame {
            return english
        }
        let native = nativeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !native.isEmpty && native.lowercased() != "null" { return native }
        return displayTitle
    }

    /// Score on a 0-10 scale (AniList stores 0-100).
    var scoreOutOfTen: Double { score / 10.0 }

    /// Stable per-anime key for local storage (history, watch progress,
    /// watched episodes, bookmarks, ID mappings). `slug` is never set for
    /// AniList-sourced anime (only header rows get one), so using it as a
    /// key made every anime share the same rows: watching episode 1 of any
    /// anime marked episode 1 of ALL anime as watched. The AniList id is
    /// stable and always present for real anime.
    var storageKey: String {
        if !slug.isEmpty { return slug }
        if anilistId > 0 { return "anilist-\(anilistId)" }
        if id > 0 { return "anilist-\(id)" }
        if idMal > 0 { return "mal-\(idMal)" }
        return "title-\(displayTitle.lowercased())"
    }

    /// Next episode air date, if known.
    var nextAiringDate: Date? {
        airingAt > 0 ? Date(timeIntervalSince1970: TimeInterval(airingAt)) : nil
    }

    static func header(title: String, subtitle: String) -> Anime {
        var a = Anime()
        a.isHeader = true
        a.headerTitle = title
        a.headerSubtitle = subtitle
        a.title = title
        a.slug = "header_\(title.hashValue)"
        return a
    }

    static func laneHeader(type: String, season: String, year: Int, title: String, tag: String) -> Anime {
        var a = Anime()
        a.isHeader = true
        a.headerType = type
        a.season = season
        a.year = year
        a.headerTitle = title
        a.headerSubtitle = tag
        a.title = title
        a.slug = "header_\(type)_\(title.hashValue)"
        return a
    }

    /// Fill empty metadata fields from another Anime (favorites/history enrichment).
    /// Mirrors `Anime.mergeMetadataFrom()`.
    mutating func mergeMetadata(from src: Anime) {
        if id <= 0 && src.id > 0 { id = src.id }
        if anilistId <= 0 && src.anilistId > 0 { anilistId = src.anilistId }
        if idMal <= 0 && src.idMal > 0 { idMal = src.idMal }
        if romajiTitle.isEmpty && !src.romajiTitle.isEmpty { romajiTitle = src.romajiTitle }
        if nativeTitle.isEmpty && !src.nativeTitle.isEmpty { nativeTitle = src.nativeTitle }
        if poster.isEmpty && !src.poster.isEmpty { poster = src.poster }
        if banner.isEmpty && !src.banner.isEmpty { banner = src.banner }
        if score <= 0 && src.score > 0 { score = src.score }
        if status.isEmpty && !src.status.isEmpty { status = src.status }
        if format.isEmpty && !src.format.isEmpty { format = src.format }
        if episodesCount <= 0 && src.episodesCount > 0 { episodesCount = src.episodesCount }
        if src.airedEpisodesCount > airedEpisodesCount { airedEpisodesCount = src.airedEpisodesCount }
        if nextAiringEpisode <= 0 && src.nextAiringEpisode > 0 { nextAiringEpisode = src.nextAiringEpisode }
        if airingAt <= 0 && src.airingAt > 0 {
            airingAt = src.airingAt
            nextAiringTime = src.nextAiringTime
        }
        if (epsCounter.isEmpty || epsCounter == "-") && !src.epsCounter.isEmpty { epsCounter = src.epsCounter }
        if season.isEmpty && !src.season.isEmpty { season = src.season }
        if year <= 0 && src.year > 0 { year = src.year }
        if synopsis.isEmpty && !src.synopsis.isEmpty { synopsis = src.synopsis }
        if studio.isEmpty && !src.studio.isEmpty { studio = src.studio }
        if src.isAdult { isAdult = true }
        if genres.isEmpty && !src.genres.isEmpty { genres = src.genres }
    }
}
