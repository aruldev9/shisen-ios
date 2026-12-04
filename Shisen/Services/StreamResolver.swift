// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/service/StreamResolver.java

import Foundation

/// Multi-tier stream resolver. Mirrors `StreamResolver.java`.
///
/// Tier order (default):
///   1. HiAnime (primary; fast path when the episode already has a HiAnime epId)
///   1.5 HiAnimes.se (direct MAL stream)
///   2. AniChan (direct HLS)
///   3. Otakudesu (safety net)
///   4. Internet Archive (classic/retro safety net)
///
/// Preferred-server order can be changed per call (the player exposes a
/// server picker that re-resolves with the chosen preferred server).
enum StreamResolver {
    enum PreferredServer: String {
        case hianime
        case hianimesSe = "hianimes_se"
        case anichan
        case otakudesu
    }

    /// In-memory negative cache for HiAnime failures + slug cache.
    /// Mirrors the `failedHiAnimeKeys` / `slugCache` in StreamResolver.java.
    actor Cache {
        static let shared = Cache()
        private var failedHiAnimeKeys = Set<String>()
        private var slugCache: [String: String] = [:]

        func isHiAnimeFailed(_ key: String) -> Bool { failedHiAnimeKeys.contains(key) }
        func markHiAnimeFailed(_ key: String) { failedHiAnimeKeys.insert(key) }
        func cachedSlug(for key: String) -> String? { slugCache[key.lowercased().trimmingCharacters(in: .whitespaces)] }
        func cacheSlug(key: String, slug: String) {
            slugCache[key.lowercased().trimmingCharacters(in: .whitespaces)] = slug
        }
    }

    static func resolve(anime: Anime, episode: Episode) async throws -> StreamSource {
        try await resolveWithServer(anime: anime, episode: episode, preferredServer: .hianime)
    }

    static func resolveWithServer(anime: Anime, episode: Episode,
                                  preferredServer: PreferredServer) async throws -> StreamSource {
        var episode = episode
        var errors: [String] = []

        // Tier chain as an ordered list of attempts, reordered by preference.
        var tiers: [PreferredServer] = [.hianime, .hianimesSe, .anichan, .otakudesu]
        if let idx = tiers.firstIndex(of: preferredServer) {
            tiers.remove(at: idx)
            tiers.insert(preferredServer, at: 0)
        }

        for tier in tiers {
            do {
                switch tier {
                case .hianime:
                    return try await tryHiAnime(anime: anime, episode: &episode)
                case .hianimesSe:
                    return try await HianimesSeClient.searchAndResolve(anime: anime, episode: episode)
                case .anichan:
                    guard anime.id > 0 || anime.anilistId > 0 else {
                        throw AniChanClient.AniChanError.noAniListId
                    }
                    return try await AniChanClient.resolveStream(
                        anilistId: anime.anilistId > 0 ? anime.anilistId : anime.id,
                        episodeNumber: episode.number)
                case .otakudesu:
                    return try await tryOtakudesu(anime: anime, episode: episode)
                }
            } catch {
                errors.append("\(tier.rawValue): \(error.localizedDescription)")
            }
        }

        // Final tier: Internet Archive.
        do {
            return try await InternetArchiveClient.searchAndResolve(anime: anime, episode: episode)
        } catch {
            errors.append("archive: \(error.localizedDescription)")
            throw NSError(domain: "shisen.stream", code: -1,
                          userInfo: [NSLocalizedDescriptionKey:
                                        "Seluruh sumber stream gagal:\n" + errors.joined(separator: "\n")])
        }
    }

    // MARK: - HiAnime tier (fast paths + title search)

    private static func tryHiAnime(anime: Anime, episode: inout Episode) async throws -> StreamSource {
        // Fast-path 1: episode already has a HiAnime epId.
        if !episode.epId.isEmpty && episode.provider.lowercased() == "hianime" {
            return try await HiAnimeClient.resolveStream(epId: episode.epId)
        }
        // Fast-path 2: cached HiAnime slug for this anime.
        let cacheKey = anime.id > 0 ? String(anime.id) : anime.slug
        if await Cache.shared.isHiAnimeFailed(cacheKey) {
            throw NSError(domain: "shisen.stream", code: -2,
                          userInfo: [NSLocalizedDescriptionKey: "HiAnime dilewati (negative cache)"])
        }
        var cachedSlug = await Cache.shared.cachedSlug(for: anime.slug)
        if cachedSlug == nil, anime.id > 0 {
            cachedSlug = await Cache.shared.cachedSlug(for: String(anime.id))
        }
        if let cachedSlug = cachedSlug {
            return try await fetchHiAnimeEpisodeAndResolve(slug: cachedSlug, anime: anime, episode: &episode)
        }
        // Title search → best slug → episode list → resolve.
        let primaryQuery = (!anime.title.isEmpty && anime.title.lowercased() != "null") ? anime.title : anime.romajiTitle
        let altTitle = anime.romajiTitle
        var pickedSlug: String?
        if let results = try? await HiAnimeClient.searchAnime(primaryQuery) {
            pickedSlug = TitleMatcher.pickBestSlug(candidates: results, anime: anime,
                                                   target: primaryQuery, alt: altTitle)
        }
        if pickedSlug == nil, !altTitle.isEmpty, altTitle.lowercased() != primaryQuery.lowercased() {
            if let results = try? await HiAnimeClient.searchAnime(altTitle) {
                pickedSlug = TitleMatcher.pickBestSlug(candidates: results, anime: anime,
                                                       target: primaryQuery, alt: altTitle)
            }
        }
        guard let slug = pickedSlug else {
            await Cache.shared.markHiAnimeFailed(cacheKey)
            throw NSError(domain: "shisen.stream", code: -3,
                          userInfo: [NSLocalizedDescriptionKey: "Judul tidak cocok di HiAnime"])
        }
        await Cache.shared.cacheSlug(key: anime.slug, slug: slug)
        if anime.id > 0 { await Cache.shared.cacheSlug(key: String(anime.id), slug: slug) }
        return try await fetchHiAnimeEpisodeAndResolve(slug: slug, anime: anime, episode: &episode)
    }

    private static func fetchHiAnimeEpisodeAndResolve(slug: String, anime: Anime,
                                                      episode: inout Episode) async throws -> StreamSource {
        let episodes = try await HiAnimeClient.getEpisodes(slug: slug)
        guard !episodes.isEmpty else {
            await Cache.shared.markHiAnimeFailed(anime.id > 0 ? String(anime.id) : anime.slug)
            throw NSError(domain: "shisen.stream", code: -4,
                          userInfo: [NSLocalizedDescriptionKey: "Daftar episode kosong di HiAnime"])
        }
        guard let match = episodes.first(where: { $0.number == episode.number }) else {
            throw NSError(domain: "shisen.stream", code: -5,
                          userInfo: [NSLocalizedDescriptionKey: "Episode \(episode.number) tidak ditemukan di HiAnime"])
        }
        episode.epId = match.epId
        episode.provider = "hianime"
        return try await HiAnimeClient.resolveStream(epId: match.epId)
    }

    // MARK: - Otakudesu tier

    private static func tryOtakudesu(anime: Anime, episode: Episode) async throws -> StreamSource {
        let cleanTitle = (!anime.romajiTitle.isEmpty && anime.romajiTitle.lowercased() != "null")
            ? anime.romajiTitle : anime.title
        let searchQ = cleanTitle.replacingOccurrences(
            of: "(?i)(season|part|s\\d+|2nd|3rd|4th)\\b", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var results = (try? await OtakudesuScraper.searchAnime(searchQ)) ?? []
        if results.isEmpty, anime.title.lowercased() != searchQ.lowercased() {
            let cleanEN = anime.title.replacingOccurrences(
                of: "(?i)(season|part|s\\d+|2nd|3rd|4th)\\b", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            results = (try? await OtakudesuScraper.searchAnime(cleanEN)) ?? []
        }
        guard let slug = TitleMatcher.pickBestSlug(candidates: results, anime: anime,
                                                   target: anime.title, alt: anime.romajiTitle) else {
            throw OtakudesuScraper.OtakuError.notFound(anime.title)
        }
        let episodes = try await OtakudesuScraper.getEpisodes(slug: slug)
        guard let match = episodes.first(where: { $0.number == episode.number }) else {
            throw NSError(domain: "shisen.stream", code: -6,
                          userInfo: [NSLocalizedDescriptionKey: "Episode \(episode.number) belum dirilis di Otakudesu"])
        }
        let epSlugOrURL = !match.url.isEmpty ? match.url : match.slug
        return try await OtakudesuScraper.resolveStream(epSlugOrURL)
    }
}
