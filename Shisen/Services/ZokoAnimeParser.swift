// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/service/ZokoAnimeParser.java

import Foundation

/// ZokoAnime embed parser. Mirrors `ZokoAnimeParser.java`.
/// The embed page carries `window.__P = "<base64 JSON>"` holding the
/// stream config (master .m3u8 + subtitle tracks).
enum ZokoAnimeParser {
    static let defaultReferer = "https://zokoanime.video/"
    static let defaultOrigin = "https://zokoanime.video"
    /// XOR key for the `window.__P` blob (ZokoAnimeParser.java: XOR_KEY).
    static let xorKey = Array("otaku-embed-v1".utf8)

    enum ZokoError: LocalizedError {
        case noConfig
        case noMasterURL
        var errorDescription: String? {
            switch self {
            case .noConfig: return "Konfigurasi ZokoAnime tidak ditemukan"
            case .noMasterURL: return "Valid m3u8 stream URL not found in ZokoAnime config"
            }
        }
    }

    /// Deobfuscate the `window.__P` base64 blob: base64-decode, then byte-wise
    /// XOR with "otaku-embed-v1". The iOS port previously treated the blob as
    /// plain base64 JSON, which always failed (the decoded bytes are gibberish
    /// without the XOR step) — so the whole Zoko tier never produced a stream.
    static func deobfuscate(_ b64: String) -> String? {
        var normalized = b64.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while normalized.count % 4 != 0 { normalized += "=" }
        guard let raw = Data(base64Encoded: normalized) else {
            return nil
        }
        var bytes = [UInt8](raw)
        for i in bytes.indices { bytes[i] ^= xorKey[i % xorKey.count] }
        return String(bytes: bytes, encoding: .utf8)
    }

    struct AudioTrack {
        var name: String
        var language: String
        var uri: String
        var isDefault: Bool
    }

    static func fetchAndParse(_ url: String, referer: String) async throws -> StreamSource {
        let html = try await ShisenHTTPClient.getString(url, referer: referer)
        return try parseEmbed(html, embedURL: url)
    }

    static func parseEmbed(_ pageHTML: String, embedURL: String) throws -> StreamSource {
        // 1. 404 page detection (mirrors the Java parser).
        if pageHTML.contains("<title>Player</title>") && pageHTML.contains("Not ")
            && pageHTML.contains("found.") {
            throw ZokoError.noConfig
        }
        guard let b64 = HTMLHelper.firstMatch(
            pattern: "window\\.__P\\s*=\\s*[\"']([^\"']+)[\"']", in: pageHTML),
              let jsonStr = deobfuscate(b64),
              let data = jsonStr.data(using: .utf8),
              let cfg = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ZokoError.noConfig
        }
        return try parseConfig(cfg, embedURL: embedURL)
    }

    static func parseConfig(_ cfg: [String: Any], embedURL: String) throws -> StreamSource {
        // The config uses "src", not "file" (Java: cfg.optString("src")).
        var masterURL = cfg["src"] as? String ?? ""
        if masterURL.isEmpty,
           let sources = cfg["sources"] as? [[String: Any]], let first = sources.first {
            masterURL = first["src"] as? String ?? first["file"] as? String ?? ""
        }
        if masterURL.isEmpty { masterURL = cfg["file"] as? String ?? "" }
        guard !masterURL.isEmpty, masterURL.contains(".m3u8") else { throw ZokoError.noMasterURL }
        if masterURL.hasPrefix("/") {
            if let base = URL(string: embedURL), let host = base.host {
                masterURL = "\(base.scheme ?? "https")://\(host)" + masterURL
            }
        }
        // Referer/Origin follow the embed host (Java parser), not a fixed host.
        var referer = defaultReferer
        var origin = defaultOrigin
        if let base = URL(string: embedURL), let host = base.host {
            origin = "\(base.scheme ?? "https")://\(host)"
            referer = origin + "/"
        }
        var source = StreamSource(url: masterURL, quality: "HD", server: "ZokoAnime", isHls: true)
        source.provider = "ZokoAnime"
        source.headers["Referer"] = referer
        source.headers["Origin"] = origin
        if let subs = cfg["subtitles"] as? [[String: Any]] {
            for sub in subs {
                let url = sub["src"] as? String ?? sub["file"] as? String ?? ""
                guard !url.isEmpty else { continue }
                let label = sub["label"] as? String ?? "English"
                let lang = SubtitleTrack.inferLanguage(label: label, rawLang: sub["lang"] as? String ?? "")
                source.subtitles.append(SubtitleTrack(url: url, language: lang, label: label,
                                                      isDefault: sub["default"] as? Bool ?? false,
                                                      referer: referer))
            }
        }
        // Intro / outro from cfg["skip"] (Java parser).
        var skips = SkipResult()
        if let skip = cfg["skip"] as? [String: Any] {
            if let intro = skip["intro"] as? [String: Any] {
                let start = intro["start"] as? Double ?? 0
                let end = intro["end"] as? Double ?? 0
                if end > start && (end - start) >= 5.0 {
                    skips.intro = SkipInterval(start: start, end: end, type: "op")
                }
            }
            if let outro = skip["outro"] as? [String: Any] {
                let start = outro["start"] as? Double ?? 0
                let end = outro["end"] as? Double ?? 0
                if end > start && (end - start) >= 5.0 {
                    skips.outro = SkipInterval(start: start, end: end, type: "ed")
                }
            }
        }
        if skips.intro != nil || skips.outro != nil { source.skipTimes = skips }
        return source
    }

    /// Parse demuxed HLS audio tracks from a master .m3u8 playlist.
    /// Mirrors `ZokoAnimeParser` audio parsing. (AVPlayer also exposes these
    /// via its media selection groups; this is kept for parity.)
    static func parseAudioTracks(fromMasterPlaylist m3u8: String, baseURL: String) -> [AudioTrack] {
        var tracks: [AudioTrack] = []
        let lines = m3u8.components(separatedBy: .newlines)
        for line in lines where line.contains("#EXT-X-MEDIA:TYPE=AUDIO") {
            let name = HTMLHelper.firstMatch(pattern: "NAME=[\"']([^\"']*)[\"']", in: line) ?? "Audio"
            let language = HTMLHelper.firstMatch(pattern: "LANGUAGE=[\"']([^\"']*)[\"']", in: line) ?? ""
            var uri = HTMLHelper.firstMatch(pattern: "URI=[\"']([^\"']*)[\"']", in: line) ?? ""
            let isDefault = line.contains("DEFAULT=YES")
            if uri.hasPrefix("/") {
                if let base = URL(string: baseURL), let host = base.host {
                    uri = "\(base.scheme ?? "https")://\(host)" + uri
                }
            } else if !uri.hasPrefix("http"), let base = URL(string: baseURL) {
                uri = base.deletingLastPathComponent().absoluteString + uri
            }
            tracks.append(AudioTrack(name: name, language: language, uri: uri, isDefault: isDefault))
        }
        return tracks
    }
}
