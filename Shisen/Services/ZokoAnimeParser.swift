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
        guard let b64 = HTMLHelper.firstMatch(
            pattern: "window\\.__P\\s*=\\s*[\"']([^\"']+)[\"']", in: pageHTML),
              let jsonStr = HTMLHelper.base64DecodedString(b64),
              let data = jsonStr.data(using: .utf8),
              let cfg = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ZokoError.noConfig
        }
        return try parseConfig(cfg, embedURL: embedURL)
    }

    static func parseConfig(_ cfg: [String: Any], embedURL: String) throws -> StreamSource {
        var masterURL = ""
        if let sources = cfg["sources"] as? [[String: Any]], let first = sources.first {
            masterURL = first["file"] as? String ?? ""
        }
        if masterURL.isEmpty { masterURL = cfg["file"] as? String ?? "" }
        guard !masterURL.isEmpty, masterURL.contains(".m3u8") else { throw ZokoError.noMasterURL }
        if masterURL.hasPrefix("/") {
            if let base = URL(string: embedURL), let host = base.host {
                masterURL = "\(base.scheme ?? "https")://\(host)" + masterURL
            }
        }
        var source = StreamSource(url: masterURL, quality: "HD", server: "ZokoAnime", isHls: true)
        source.provider = "ZokoAnime"
        source.headers["Referer"] = defaultReferer
        source.headers["Origin"] = defaultOrigin
        if let subs = cfg["subtitles"] as? [[String: Any]] {
            for sub in subs {
                let url = sub["src"] as? String ?? sub["file"] as? String ?? ""
                guard !url.isEmpty else { continue }
                let label = sub["label"] as? String ?? "English"
                let lang = SubtitleTrack.inferLanguage(label: label, rawLang: sub["lang"] as? String ?? "")
                source.subtitles.append(SubtitleTrack(url: url, language: lang, label: label,
                                                      isDefault: sub["default"] as? Bool ?? false,
                                                      referer: defaultReferer))
            }
        }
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
