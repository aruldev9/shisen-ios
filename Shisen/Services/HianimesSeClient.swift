// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/service/HianimesSeClient.java
//              + id/shisen/app/util/TitleMatcher.java (simplified scoring)

import Foundation

/// HiAnimes.se direct-MAL stream client.
/// Mirrors `HianimesSeClient.java`: direct `megaplay.buzz/stream/mal/{id}/{ep}`
/// (then ZokoAnime), with an animehot/anitv API search fallback.
enum HianimesSeClient {
    enum HianimesSeError: LocalizedError {
        case noStream(Int)
        var errorDescription: String? {
            switch self {
            case .noStream(let ep): return "Gagal menyelesaikan stream episode \(ep) dari HiAnimes.se"
            }
        }
    }

    /// Resolve directly from the MyAnimeList id (fast path).
    static func resolveByMalId(_ malId: Int, episodeNumber: Int) async throws -> StreamSource {
        let megaURL = "https://megaplay.buzz/stream/mal/\(malId)/\(episodeNumber)/sub?autostart=false&asi=0"
        do {
            return try await HiAnimeClient.resolveMegaplay(megaURL, referer: NetworkConfig.hianimesSeBase + "/")
        } catch {
            let zokoURL = "https://zokoanime.video/stream/mal/\(malId)/\(episodeNumber)/sub?autostart=false&asi=0"
            var source = try await ZokoAnimeParser.fetchAndParse(zokoURL, referer: NetworkConfig.hianimesSeBase + "/")
            source.headers["Referer"] = "https://zokoanime.video/"
            source.headers["Origin"] = "https://zokoanime.video"
            return source
        }
    }

    /// Full search-and-resolve flow used by the tier chain.
    static func searchAndResolve(anime: Anime, episode: Episode) async throws -> StreamSource {
        if anime.idMal > 0 {
            return try await resolveByMalId(anime.idMal, episodeNumber: episode.number)
        }
        return try await searchViaAPI(anime: anime, episode: episode)
    }

    private static func searchViaAPI(anime: Anime, episode: Episode) async throws -> StreamSource {
        let query = (!anime.title.isEmpty && anime.title.lowercased() != "null") ? anime.title : anime.romajiTitle
        var lastError: Error?
        for apiBase in [NetworkConfig.animeHotAPIBase, NetworkConfig.aniTVAPIBase] {
            do {
                let text = try await ShisenHTTPClient.postJSON(
                    apiBase + "/search",
                    jsonObject: ["title": query],
                    referer: NetworkConfig.hianimesSeBase + "/")
                guard let data = text.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: data),
                      let items = (json as? [String: Any])?["results"] as? [[String: Any]]
                        ?? (json as? [[String: Any]]) else { continue }
                var best: (score: Int, malId: Int)?
                for item in items {
                    var cand = Anime()
                    cand.title = item["English"] as? String ?? item["title"] as? String ?? ""
                    cand.romajiTitle = item["title"] as? String ?? item["alternateTitle"] as? String ?? ""
                    let malId = item["malId"] as? Int ?? item["mal_id"] as? Int ?? 0
                    guard malId > 0 else { continue }
                    let score = TitleMatcher.matchScore(anime: anime, candidate: cand,
                                                        target: anime.title, alt: anime.romajiTitle)
                    if best == nil || score > best!.score { best = (score, malId) }
                }
                if let best, best.score > 0 {
                    return try await resolveByMalId(best.malId, episodeNumber: episode.number)
                }
            } catch {
                lastError = error
            }
        }
        throw lastError ?? HianimesSeError.noStream(episode.number)
    }
}

/// Simplified port of `TitleMatcher` scoring used to pick the best search hit.
enum TitleMatcher {
    /// Normalize a title for comparison (lowercase, strip punctuation/season markers).
    static func normalize(_ s: String) -> String {
        var out = s.lowercased()
        out = out.replacingOccurrences(of: "(?i)\\b(season|part|s\\d+|2nd|3rd|4th)\\b", with: " ", options: .regularExpression)
        out = out.replacingOccurrences(of: "[^\\p{L}\\p{N} ]", with: " ", options: .regularExpression)
        return out.split(separator: " ").joined(separator: " ")
    }

    /// Higher is better. Exact normalized match scores highest.
    static func matchScore(anime: Anime, candidate: Anime, target: String, alt: String) -> Int {
        let targetNorm = normalize(target.isEmpty ? anime.romajiTitle : target)
        let altNorm = normalize(alt)
        let candNorm = normalize(candidate.romajiTitle.isEmpty ? candidate.title : candidate.romajiTitle)
        let candTitleNorm = normalize(candidate.title)
        if targetNorm.isEmpty || candNorm.isEmpty { return 0 }
        if candNorm == targetNorm || candTitleNorm == targetNorm { return 100 }
        if !altNorm.isEmpty && (candNorm == altNorm || candTitleNorm == altNorm) { return 95 }
        if candNorm.contains(targetNorm) || targetNorm.contains(candNorm) { return 80 }
        if !altNorm.isEmpty && (candNorm.contains(altNorm) || altNorm.contains(candNorm)) { return 75 }
        let targetTokens = Set(targetNorm.split(separator: " "))
        let candTokens = Set(candNorm.split(separator: " "))
        let overlap = targetTokens.intersection(candTokens).count
        guard !targetTokens.isEmpty else { return 0 }
        return Int(Double(overlap) / Double(targetTokens.count) * 70)
    }

    /// Pick the best slug among search candidates. Mirrors `TitleMatcher.pickBestSlug()`.
    static func pickBestSlug(candidates: [Anime], anime: Anime, target: String, alt: String) -> String? {
        var best: (score: Int, slug: String)?
        for cand in candidates {
            let score = matchScore(anime: anime, candidate: cand, target: target, alt: alt)
            if score >= 50, best == nil || score > best!.score {
                best = (score, cand.slug)
            }
        }
        return best?.slug
    }
}
