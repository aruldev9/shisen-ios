// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/service/AniChanClient.java
//
// NOTE on keys: the session payload is AES-256-GCM encrypted and the request
// needs the `X-Wk` header. The key material lives in Secrets.swift and is
// intentionally empty in this project (see Secrets.swift). Until filled in
// from your own Android source copy, this client throws and the resolver
// falls through to the next tier.

import Foundation

/// AniChan direct-HLS client (session + encrypted server list).
/// Mirrors `AniChanClient.java`.
enum AniChanClient {
    static let base = NetworkConfig.aniChanBase

    enum AniChanError: LocalizedError {
        case noAniListId
        case noEpisodes
        case noServers
        case noDirectHLS
        case sessionFailed(Int)
        case keysNotConfigured

        var errorDescription: String? {
            switch self {
            case .noAniListId: return "AniList ID kosong untuk AniChan"
            case .noEpisodes: return "Jumlah episode AniChan 0"
            case .noServers: return "Tidak ada server stream pada AniChan"
            case .noDirectHLS: return "Tidak ditemukan server direct HLS pada AniChan"
            case .sessionFailed(let code): return "Gagal inisialisasi sesi AniChan: \(code)"
            case .keysNotConfigured: return "Kunci AniChan belum diisi (lihat Secrets.swift)"
            }
        }
    }

    // MARK: - Session (actor-isolated, mirrors the static cached session)

    actor SessionStore {
        static let shared = SessionStore()
        private var tokenN = ""
        private var expiresEpoch: TimeInterval = 0
        private var cookies: [String: String] = [:]

        func isValid(now: TimeInterval) -> Bool {
            !tokenN.isEmpty && expiresEpoch > now + 60
        }
        func token() -> String { tokenN }
        func cookieHeader() -> String {
            cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
        }
        func update(token: String, expires: TimeInterval, cookies: [String: String]) {
            tokenN = token
            expiresEpoch = expires
            self.cookies = cookies
        }
    }

    // MARK: - Episodes

    static func getEpisodes(anilistId: Int) async throws -> [Episode] {
        guard anilistId > 0 else { throw AniChanError.noAniListId }
        let url = base + "/api/watch/episodes?anilistId=\(anilistId)"
        let text = try await ShisenHTTPClient.getString(
            url, referer: base + "/anime/\(anilistId)")
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AniChanError.noEpisodes
        }
        let total = json["episodes"] as? Int ?? 0
        guard total > 0 else { throw AniChanError.noEpisodes }
        return (1...total).map { n in
            var ep = Episode(number: n)
            ep.epId = String(n)
            ep.provider = "anichan"
            return ep
        }
    }

    // MARK: - Stream resolving

    static func resolveStream(anilistId: Int, episodeNumber: Int) async throws -> StreamSource {
        guard anilistId > 0 else { throw AniChanError.noAniListId }
        guard Secrets.hasAniChanKeys else { throw AniChanError.keysNotConfigured }
        try await ensureSession()

        var serversList: [[String: Any]] = []
        for tier in ["fast", "rest"] {
            let url = base + "/api/watch/servers?anilistId=\(anilistId)&ep=\(episodeNumber)&category=sub&tier=\(tier)"
            for attempt in 0..<2 {
                do {
                    var headers: [String: String] = [
                        "X-Wk": Secrets.aniChanK ?? "",
                        "Origin": base,
                    ]
                    let cookie = await SessionStore.shared.cookieHeader()
                    if !cookie.isEmpty { headers["Cookie"] = cookie }
                    let (data, http) = try await ShisenHTTPClient.getData(
                        url, headers: headers, referer: base + "/anime/\(anilistId)")
                    if http.statusCode == 401 && attempt == 0 {
                        try await refreshSession()
                        continue
                    }
                    guard let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { break }
                    let decrypted = try await decryptPayload(raw)
                    if let servers = decrypted["servers"] as? [[String: Any]], !servers.isEmpty {
                        serversList = servers
                    }
                    break
                } catch {
                    break
                }
            }
            if !serversList.isEmpty { break }
        }
        guard !serversList.isEmpty else { throw AniChanError.noServers }

        // Sort by server priority: anikoto > megaplay_hd1 > megaplay_hd2 > aniwatch/zoko > others.
        serversList.sort { serverScore($0["name"] as? String ?? "") < serverScore($1["name"] as? String ?? "") }

        for srv in serversList {
            let type = (srv["type"] as? String ?? "").lowercased()
            var rawStreamURL = srv["stream"] as? String ?? ""
            guard type == "hls", !rawStreamURL.isEmpty else { continue }
            var referer = "https://megaplay.buzz/"
            // Unwrap direct CDN URL if wrapped by c.toroplay.cymru (?url=...&ref=...).
            if rawStreamURL.contains("url="),
               let components = URLComponents(string: rawStreamURL) {
                if let upstream = components.queryItems?.first(where: { $0.name == "url" })?.value,
                   upstream.hasPrefix("http") {
                    rawStreamURL = upstream
                }
                if let ref = components.queryItems?.first(where: { $0.name == "ref" })?.value, !ref.isEmpty {
                    referer = ref
                }
            }
            let serverName = srv["name"] as? String ?? "AniChan HLS"
            var source = StreamSource(url: rawStreamURL, quality: "HD",
                                      server: "AniChan (\(serverName))", isHls: true)
            source.provider = "AniChan"
            source.headers["Referer"] = referer
            source.headers["Origin"] = "https://megaplay.buzz"
            if let subs = srv["subtitles"] as? [[String: Any]] {
                for sub in subs {
                    var subURL = sub["url"] as? String ?? ""
                    guard !subURL.isEmpty else { continue }
                    if subURL.hasPrefix("/") { subURL = base + subURL }
                    let langLabel = sub["lang"] as? String ?? "English"
                    let lang = SubtitleTrack.inferLanguage(label: langLabel, rawLang: "")
                    source.subtitles.append(SubtitleTrack(url: subURL, language: lang, label: langLabel))
                }
            }
            return source
        }
        throw AniChanError.noDirectHLS
    }

    private static func serverScore(_ name: String) -> Int {
        let n = name.lowercased()
        if n.contains("anikoto") { return 0 }
        if n.contains("megaplay_hd1") { return 1 }
        if n.contains("megaplay_hd2") { return 2 }
        if n.contains("aniwatch") || n.contains("zoko") { return 3 }
        return 4
    }

    // MARK: - Session

    private static func ensureSession() async throws {
        let now = Date().timeIntervalSince1970
        if await SessionStore.shared.isValid(now: now) { return }
        try await refreshSession()
    }

    private static func refreshSession() async throws {
        let body = Data("{\"token\":\"\"}".utf8)
        let (data, http) = try await ShisenHTTPClient.postRaw(
            base + "/api/watch/session", body: body,
            contentType: "application/json; charset=utf-8",
            referer: base + "/")
        guard http.statusCode == 200 else { throw AniChanError.sessionFailed(http.statusCode) }
        var cookies: [String: String] = [:]
        if let fields = http.allHeaderFields as? [String: String] {
            for (key, value) in fields where key.lowercased() == "set-cookie" {
                for part in value.components(separatedBy: ",") {
                    let segments = part.split(separator: ";")
                    if let first = segments.first, let eq = first.firstIndex(of: "=") {
                        let name = first[..<eq].trimmingCharacters(in: .whitespaces)
                        let val = first[first.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                        cookies[String(name)] = String(val)
                    }
                }
            }
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AniChanError.sessionFailed(http.statusCode)
        }
        let now = Date().timeIntervalSince1970
        let token = json["n"] as? String ?? ""
        let exp = json["exp"] as? TimeInterval ?? (now + 7200)
        await SessionStore.shared.update(token: token, expires: exp, cookies: cookies)
    }

    // MARK: - Payload decryption (AES-GCM, key = HMAC-SHA256(O XOR B, tokenN))

    private static func decryptPayload(_ raw: [String: Any]) async throws -> [String: Any] {
        guard raw["v"] as? Int == 1,
              let ivB64 = raw["i"] as? String,
              let cipherB64 = raw["d"] as? String,
              let iv = Data(base64Encoded: ivB64),
              let cipherText = Data(base64Encoded: cipherB64),
              let hmacKey = Secrets.aniChanHMACKey() else {
            return raw
        }
        let tokenN = await SessionStore.shared.token()
        let aesKey = CryptoHelper.hmacSHA256(key: hmacKey, message: Data(tokenN.utf8))
        // Java GCM: nonce = iv ("i"), ciphertext+tag = "d".
        let combined = iv + cipherText
        guard let plain = try? CryptoHelper.aesGCMDecrypt(combined: combined, key: aesKey, nonce: iv),
              let obj = try? JSONSerialization.jsonObject(with: plain) as? [String: Any] else {
            return raw
        }
        return obj
    }
}
