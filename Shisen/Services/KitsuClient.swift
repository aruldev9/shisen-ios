// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.

import Foundation

/// Episode titles, air dates, descriptions, and stills from the public Kitsu API.
enum KitsuClient {
    struct EpisodeMetadata {
        let number: Int
        let title: String
        let thumbnailURL: String
        let synopsis: String
        let airDate: String
        let seasonNumber: Int
    }

    private enum KitsuError: LocalizedError {
        case invalidResponse
        case noAnimeMatch

        var errorDescription: String? {
            switch self {
            case .invalidResponse: "Respons metadata Kitsu tidak valid."
            case .noAnimeMatch: "Anime ini belum memiliki data episode di Kitsu."
            }
        }
    }

    private static let pageSize = 20

    /// Ambil poster & banner HD (coverImage.original / posterImage.original) dari Kitsu
    /// sebagai cadangan ketika AniList tidak menyediakan banner atau dibuka dari riwayat.
    static func getHDArtwork(for anime: Anime) async -> (poster: String?, banner: String?) {
        guard let kitsuID = try? await resolveKitsuAnimeID(for: anime),
              let url = try? makeURL(path: "/anime/\(kitsuID)", query: [
                  URLQueryItem(name: "fields[anime]", value: "posterImage,coverImage")
              ]),
              let response = try? await getJSON(url.absoluteString),
              let data = response["data"] as? [String: Any],
              let attributes = data["attributes"] as? [String: Any] else {
            return (nil, nil)
        }
        let posterObj = attributes["posterImage"] as? [String: Any] ?? [:]
        let coverObj = attributes["coverImage"] as? [String: Any] ?? [:]
        let hdPoster = (posterObj["original"] as? String) ?? (posterObj["large"] as? String)
        let hdBanner = (coverObj["original"] as? String) ?? (coverObj["large"] as? String)
        return (hdPoster, hdBanner)
    }

    /// Ambil metadata episode dari Kitsu per halaman (20 episode/halaman).
    /// `onPage` dipanggil di MainActor setiap kali satu halaman selesai,
    /// supaya pemanggil bisa menampilkan still/judul halaman itu langsung
    /// tanpa menunggu semua halaman selesai.
    static func getEpisodeMetadata(anime: Anime,
                                   episodeRange: ClosedRange<Int>,
                                   onPage: (@MainActor ([Int: EpisodeMetadata]) -> Void)? = nil) async throws -> [Int: EpisodeMetadata] {
        let kitsuID = try await resolveKitsuAnimeID(for: anime)
        let lowerBound = max(1, episodeRange.lowerBound)
        let upperBound = max(lowerBound, episodeRange.upperBound)
        let startingOffset = ((lowerBound - 1) / pageSize) * pageSize
        let pageCount = max(1, (upperBound - lowerBound) / pageSize + 3)
        var nextURL = try makeURL(
            path: "/anime/\(kitsuID)/episodes",
            query: [
                URLQueryItem(name: "page[limit]", value: String(pageSize)),
                URLQueryItem(name: "page[offset]", value: String(startingOffset)),
            ]).absoluteString
        var results: [Int: EpisodeMetadata] = [:]

        for _ in 0..<pageCount {
            try Task.checkCancellation()
            let response = try await getJSON(nextURL)
            let records = response["data"] as? [[String: Any]] ?? []
            var pageResults: [Int: EpisodeMetadata] = [:]
            for record in records {
                guard let metadata = parseEpisode(record),
                      episodeRange.contains(metadata.number) else { continue }
                pageResults[metadata.number] = metadata
            }
            results.merge(pageResults) { _, new in new }
            if !pageResults.isEmpty {
                await onPage?(pageResults)
            }

            guard let next = (response["links"] as? [String: Any])?["next"] as? String,
                  !next.isEmpty else { break }
            nextURL = next
        }
        return results
    }

    private static func resolveKitsuAnimeID(for anime: Anime) async throws -> String {
        var lastError: Error?
        let mappings = [
            ("anilist/anime", anime.anilistId > 0 ? anime.anilistId : anime.id),
            ("myanimelist/anime", anime.idMal),
        ]
        for (site, externalID) in mappings where externalID > 0 {
            do {
                if let id = try await mappedAnimeID(site: site, externalID: externalID) {
                    return id
                }
            } catch {
                lastError = error
            }
        }

        let titles = [anime.titleForIndonesianTranslation, anime.displayTitle, anime.nativeTitle]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        for title in titles {
            do {
                if let id = try await searchAnimeID(matching: title) {
                    return id
                }
            } catch {
                lastError = error
            }
        }
        if let lastError { throw lastError }
        throw KitsuError.noAnimeMatch
    }

    private static func mappedAnimeID(site: String, externalID: Int) async throws -> String? {
        let url = try makeURL(path: "/mappings", query: [
            URLQueryItem(name: "filter[externalSite]", value: site),
            URLQueryItem(name: "filter[externalId]", value: String(externalID)),
            URLQueryItem(name: "include", value: "item"),
        ])
        let response = try await getJSON(url.absoluteString)
        if let included = response["included"] as? [[String: Any]],
           let anime = included.first(where: { $0["type"] as? String == "anime" }),
           let id = stringValue(anime["id"]) {
            return id
        }
        if let mappings = response["data"] as? [[String: Any]],
           let mapping = mappings.first,
           let relationships = mapping["relationships"] as? [String: Any],
           let item = relationships["item"] as? [String: Any],
           let data = item["data"] as? [String: Any] {
            return stringValue(data["id"])
        }
        return nil
    }

    private static func searchAnimeID(matching title: String) async throws -> String? {
        let url = try makeURL(path: "/anime", query: [
            URLQueryItem(name: "filter[text]", value: title),
            URLQueryItem(name: "page[limit]", value: "10"),
        ])
        let response = try await getJSON(url.absoluteString)
        let wanted = normalized(title)
        let records = response["data"] as? [[String: Any]] ?? []
        for record in records {
            guard let attributes = record["attributes"] as? [String: Any] else { continue }
            let titles = attributes["titles"] as? [String: Any] ?? [:]
            let candidates = titles.values.compactMap { $0 as? String }
                + [attributes["canonicalTitle"] as? String].compactMap { $0 }
            guard candidates.compactMap({ $0 }).contains(where: { normalized($0) == wanted }) else {
                continue
            }
            return stringValue(record["id"])
        }
        return nil
    }

    private static func parseEpisode(_ record: [String: Any]) -> EpisodeMetadata? {
        guard let attributes = record["attributes"] as? [String: Any],
              let number = integerValue(attributes["number"] ?? attributes["relativeNumber"]),
              number > 0 else { return nil }
        let titles = attributes["titles"] as? [String: Any] ?? [:]
        let title = [titles["en_us"], titles["en_jp"], attributes["canonicalTitle"]]
            .compactMap { $0 as? String }
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
        let thumbnail = attributes["thumbnail"] as? [String: Any] ?? [:]
        return EpisodeMetadata(
            number: number,
            title: title,
            thumbnailURL: thumbnail["original"] as? String ?? thumbnail["large"] as? String ?? "",
            synopsis: attributes["synopsis"] as? String ?? attributes["description"] as? String ?? "",
            airDate: attributes["airdate"] as? String ?? "",
            seasonNumber: integerValue(attributes["seasonNumber"]) ?? 0)
    }

    private static func getJSON(_ url: String) async throws -> [String: Any] {
        let text = try await ShisenHTTPClient.getString(url)
        guard let data = text.data(using: .utf8),
              let response = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw KitsuError.invalidResponse
        }
        return response
    }

    private static func makeURL(path: String, query: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(string: NetworkConfig.kitsuAPIBase) else {
            throw ShisenHTTPClient.HTTPError.invalidURL(NetworkConfig.kitsuAPIBase)
        }
        components.path += path
        components.queryItems = query
        guard let url = components.url else {
            throw ShisenHTTPClient.HTTPError.invalidURL(components.string ?? path)
        }
        return url
    }

    private static func normalized(_ title: String) -> String {
        let folded = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let value = value as? String { return value }
        if let value = value as? Int { return String(value) }
        return nil
    }

    private static func integerValue(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? String { return Int(value) }
        return nil
    }
}
