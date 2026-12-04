// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.

import Foundation

/// Per-episode IMDb ratings through OMDb. OMDb requires the user's own API key.
@MainActor
enum OMDbClient {
    private enum OMDbError: LocalizedError {
        case invalidAPIKey
        case noSeriesMatch
        case invalidResponse
        case requestFailed
        case httpStatus(Int)
        case networkFailure(Int)

        var errorDescription: String? {
            switch self {
            case .invalidAPIKey: "API key OMDb tidak valid."
            case .noSeriesMatch: "Seri ini tidak ditemukan di OMDb."
            case .invalidResponse: "Respons rating OMDb tidak valid."
            case .requestFailed: "Rating IMDb tidak tersedia dari OMDb saat ini."
            case .httpStatus(let code): "Server OMDb merespons dengan HTTP \(code)."
            case .networkFailure(let code): "Koneksi ke OMDb gagal (kode \(code))."
            }
        }
    }

    static func episodeRatings(anime: Anime, season: Int, apiKey: String) async throws -> [Int: Double] {
        guard season > 0 else { return [:] }
        let seriesID = try await seriesID(for: anime, apiKey: apiKey)
        let cacheKey = "omdb-episode-ratings-\(seriesID)-s\(season)"
        if let cached = cachedRatings(for: cacheKey) { return cached }

        let response = try await getJSON([
            URLQueryItem(name: "i", value: seriesID),
            URLQueryItem(name: "Season", value: String(season)),
        ], apiKey: apiKey)
        guard response["Response"] as? String == "True" else {
            let error = (response["Error"] as? String ?? "").lowercased()
            if error.contains("invalid api key") { throw OMDbError.invalidAPIKey }
            if error.contains("season not found") {
                cacheRatings([:], for: cacheKey)
                return [:]
            }
            throw OMDbError.requestFailed
        }

        var ratings: [Int: Double] = [:]
        for episode in response["Episodes"] as? [[String: Any]] ?? [] {
            guard let number = Int(episode["Episode"] as? String ?? ""),
                  let rating = Double(episode["imdbRating"] as? String ?? ""),
                  (0...10).contains(rating) else { continue }
            ratings[number] = rating
        }
        cacheRatings(ratings, for: cacheKey)
        return ratings
    }

    private static func seriesID(for anime: Anime, apiKey: String) async throws -> String {
        let identity = anime.id > 0 ? "anilist-\(anime.id)" : normalized(anime.displayTitle)
        let cacheKey = "omdb-series-id-\(identity)"
        if let cached = ShisenStore.shared.getCache(key: cacheKey), cached.hasPrefix("tt") {
            return cached
        }

        var seen = Set<String>()
        let titles = [anime.titleForIndonesianTranslation, anime.title, anime.displayTitle]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .filter { seen.insert(normalized($0)).inserted }
        for title in titles {
            let response = try await getJSON([
                URLQueryItem(name: "t", value: title),
                URLQueryItem(name: "type", value: "series"),
            ], apiKey: apiKey)
            guard response["Response"] as? String == "True" else {
                let error = (response["Error"] as? String ?? "").lowercased()
                if error.contains("invalid api key") { throw OMDbError.invalidAPIKey }
                if error.contains("not found") { continue }
                throw OMDbError.requestFailed
            }
            guard let resultTitle = response["Title"] as? String,
                  normalized(resultTitle) == normalized(title),
                  (response["Type"] as? String)?.lowercased() == "series",
                  let id = response["imdbID"] as? String, id.hasPrefix("tt") else {
                continue
            }
            ShisenStore.shared.setCache(key: cacheKey, value: id)
            return id
        }
        throw OMDbError.noSeriesMatch
    }

    private static func getJSON(_ queryItems: [URLQueryItem],
                                apiKey: String) async throws -> [String: Any] {
        guard var components = URLComponents(string: NetworkConfig.omdbAPIBase) else {
            throw ShisenHTTPClient.HTTPError.invalidURL(NetworkConfig.omdbAPIBase)
        }
        components.queryItems = queryItems + [
            URLQueryItem(name: "apikey", value: apiKey),
            URLQueryItem(name: "r", value: "json"),
        ]
        guard let url = components.url else {
            throw ShisenHTTPClient.HTTPError.invalidURL(NetworkConfig.omdbAPIBase)
        }
        let text: String
        do {
            text = try await ShisenHTTPClient.getString(
                url.absoluteString, headers: ["Cache-Control": "no-store"])
        } catch ShisenHTTPClient.HTTPError.badStatus(let code, _) {
            throw OMDbError.httpStatus(code)
        } catch let error as URLError {
            throw OMDbError.networkFailure(error.code.rawValue)
        }
        guard let data = text.data(using: .utf8),
              let response = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OMDbError.invalidResponse
        }
        return response
    }

    private static func cachedRatings(for key: String) -> [Int: Double]? {
        guard let value = ShisenStore.shared.getCache(key: key),
              let data = value.data(using: .utf8),
              let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Double] else {
            return nil
        }
        return Dictionary(uniqueKeysWithValues: decoded.compactMap { key, rating in
            Int(key).map { ($0, rating) }
        })
    }

    private static func cacheRatings(_ ratings: [Int: Double], for key: String) {
        let encodedRatings = Dictionary(uniqueKeysWithValues: ratings.map { (String($0.key), $0.value) })
        guard let data = try? JSONSerialization.data(withJSONObject: encodedRatings),
              let value = String(data: data, encoding: .utf8) else { return }
        ShisenStore.shared.setCache(key: key, value: value)
    }

    private static func normalized(_ title: String) -> String {
        let folded = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
}
