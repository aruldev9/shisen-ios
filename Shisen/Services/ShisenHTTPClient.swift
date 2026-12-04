// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/service/HttpClientProvider.java

import Foundation

/// Shared URLSession with the same header policy as Android's OkHttp client:
/// Chrome desktop User-Agent, anti-403 Referer/Origin injection for known
/// streaming CDNs, and a 50 MB disk cache for metadata GETs.
/// Mirrors `HttpClientProvider.java` (interceptor 2 + cache).
enum ShisenHTTPClient {
    static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        config.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024,
                                   diskCapacity: 50 * 1024 * 1024,
                                   diskPath: "shisen-http-cache")
        config.requestCachePolicy = .useProtocolCachePolicy
        config.httpMaximumConnectionsPerHost = 25
        return URLSession(configuration: config)
    }()

    enum HTTPError: LocalizedError {
        case badStatus(Int, String)
        case emptyBody
        case invalidURL(String)

        var errorDescription: String? {
            switch self {
            case .badStatus(let code, let url): return "HTTP \(code) untuk \(url)"
            case .emptyBody: return "Respons kosong dari server"
            case .invalidURL(let url): return "URL tidak valid: \(url)"
            }
        }
    }

    /// Build a request with the Android client's header policy applied.
    static func makeRequest(url: URL,
                            method: String = "GET",
                            headers: [String: String] = [:],
                            body: Data? = nil,
                            referer: String? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9,id;q=0.8", forHTTPHeaderField: "Accept-Language")

        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        let full = url.absoluteString.lowercased()

        // Anti-403 Referer/Origin injection (mirrors the OkHttp interceptor).
        if let referer, !referer.isEmpty {
            request.setValue(referer, forHTTPHeaderField: "Referer")
        } else if headers["Referer"] == nil {
            if host.contains("anichan") {
                request.setValue("https://anichan.to/", forHTTPHeaderField: "Referer")
            } else if host.contains("otakudesu") || host.contains("putarin") {
                request.setValue("https://ww2.otakudesu.biz/", forHTTPHeaderField: "Referer")
            } else if host.contains("animetosho") {
                request.setValue("https://animetosho.net/", forHTTPHeaderField: "Referer")
            } else if host.contains("opensubtitles") {
                request.setValue("https://opensubtitles.org/", forHTTPHeaderField: "Referer")
            } else if host.contains("dramahot") || host.contains("zokoanime") || host.contains("drama1") {
                request.setValue("https://zokoanime.video/", forHTTPHeaderField: "Referer")
                request.setValue("https://zokoanime.video", forHTTPHeaderField: "Origin")
            } else if host.contains("animehot") || host.contains("anitv") || host.contains("hianimes.se") {
                request.setValue("https://hianimes.se/", forHTTPHeaderField: "Referer")
                request.setValue("https://hianimes.se", forHTTPHeaderField: "Origin")
            } else if NetworkConfig.isMegaCdnHost(host, path: path, fullURL: full) {
                let ref: String
                if host.contains("hianime") { ref = "https://hianime.to/" }
                else if host.contains("zoro") || host.contains("aniwave") { ref = "https://zoro.to/" }
                else if host.contains("zoko") || host.contains("dramahot") || host.contains("drama1") { ref = "https://zokoanime.video/" }
                else { ref = "https://megaplay.buzz/" }
                request.setValue(ref, forHTTPHeaderField: "Referer")
                request.setValue(ref.trimmingCharacters(in: CharacterSet(charactersIn: "/")), forHTTPHeaderField: "Origin")
            } else if host.contains("hianime") {
                request.setValue("https://hianime.at/", forHTTPHeaderField: "Referer")
            }
        }

        let isGoogleOrAPI = host.contains("google") || host.contains("googleapis") || host.contains("anilist")
        if !isGoogleOrAPI {
            request.setValue("empty", forHTTPHeaderField: "Sec-Fetch-Dest")
            request.setValue("cors", forHTTPHeaderField: "Sec-Fetch-Mode")
            request.setValue("cross-site", forHTTPHeaderField: "Sec-Fetch-Site")
        }

        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        return request
    }

    /// GET and return the response body as String. Throws on non-2xx.
    static func getString(_ urlString: String,
                          headers: [String: String] = [:],
                          referer: String? = nil) async throws -> String {
        guard let url = URL(string: urlString) else { throw HTTPError.invalidURL(urlString) }
        let request = makeRequest(url: url, headers: headers, referer: referer)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw HTTPError.emptyBody }
        guard (200..<300).contains(http.statusCode) else {
            throw HTTPError.badStatus(http.statusCode, urlString)
        }
        guard let text = String(data: data, encoding: .utf8) else { throw HTTPError.emptyBody }
        return text
    }

    /// GET and return raw Data. Throws on non-2xx.
    static func getData(_ urlString: String,
                        headers: [String: String] = [:],
                        referer: String? = nil) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: urlString) else { throw HTTPError.invalidURL(urlString) }
        let request = makeRequest(url: url, headers: headers, referer: referer)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw HTTPError.emptyBody }
        guard (200..<300).contains(http.statusCode) else {
            throw HTTPError.badStatus(http.statusCode, urlString)
        }
        return (data, http)
    }

    /// POST a JSON body and return the response body as String. Throws on non-2xx.
    static func postJSON(_ urlString: String,
                         jsonObject: [String: Any],
                         headers: [String: String] = [:],
                         referer: String? = nil) async throws -> String {
        guard let url = URL(string: urlString) else { throw HTTPError.invalidURL(urlString) }
        let body = try JSONSerialization.data(withJSONObject: jsonObject)
        var allHeaders = headers
        allHeaders["Content-Type"] = "application/json; charset=utf-8"
        let request = makeRequest(url: url, method: "POST", headers: allHeaders, body: body, referer: referer)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw HTTPError.emptyBody }
        guard (200..<300).contains(http.statusCode) else {
            throw HTTPError.badStatus(http.statusCode, urlString)
        }
        guard let text = String(data: data, encoding: .utf8) else { throw HTTPError.emptyBody }
        return text
    }

    /// POST a raw body and return response Data + headers (used for the AniChan session).
    static func postRaw(_ urlString: String,
                        body: Data,
                        contentType: String,
                        headers: [String: String] = [:],
                        referer: String? = nil) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: urlString) else { throw HTTPError.invalidURL(urlString) }
        var allHeaders = headers
        allHeaders["Content-Type"] = contentType
        let request = makeRequest(url: url, method: "POST", headers: allHeaders, body: body, referer: referer)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw HTTPError.emptyBody }
        guard (200..<300).contains(http.statusCode) else {
            throw HTTPError.badStatus(http.statusCode, urlString)
        }
        return (data, http)
    }
}
