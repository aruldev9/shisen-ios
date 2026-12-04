// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/service/NetworkConfig.java

import Foundation

/// Central configuration for domains, official endpoints and video/subtitle CDNs.
/// Mirrors `NetworkConfig.java`.
enum NetworkConfig {
    // MARK: - Official content & API providers
    static let hiAnimeBase = "https://hianime.at"
    static let hiAnimeHost = "hianime.at"
    static let hiAnimeAltHost = "hianime.to"

    static let otakudesuBase = "https://ww2.otakudesu.biz"
    static let otakudesuHost = "otakudesu.biz"

    static let aniChanBase = "https://anichan.to"
    static let aniChanHost = "anichan.to"

    static let animeToshoBase = "https://animetosho.net"
    static let openSubtitlesBase = "https://opensubtitles.org"
    static let openSubtitlesStremioBase = "https://opensubtitles-v3.strem.io"
    static let kitsunekkoBase = "https://kitsunekko.net"

    static let zokoAnimeBase = "https://zokoanime.video"
    static let hianimesSeBase = "https://hianimes.se"
    static let animeHotAPIBase = "https://animehot.cc/api"
    static let aniTVAPIBase = "https://anitv.cfd/api"
    static let anilistGraphQL = "https://graphql.anilist.co"
    static let kitsuAPIBase = "https://kitsu.io/api/edge"
    static let omdbAPIBase = "https://www.omdbapi.com/"
    static let aniSkipBase = "https://api.aniskip.com/v2/skip-times"

    static let megaplayBase = "https://megaplay.buzz"

    // MARK: - Subtitle CDN bypass referers
    static let subtitleRefererCandidates = [
        "https://megaplay.buzz/",
        "https://hianimes.se/",
        "https://hianime.to/",
        "https://hianime.at/",
        "https://zokoanime.video/",
        "https://zoro.to/",
        "https://aniwave.to/",
        "https://kaido.to/",
        "https://animixplay.to/",
    ]

    // MARK: - Known Megaplay / RapidCloud CDN hosts
    private static let knownMegaCDNHosts: Set<String> = [
        "megaplay.buzz", "megacloud.tv", "rabbitstream.net", "dokicloud.one",
        "rapid-cloud.ru", "nexabloom.xyz", "nexabloom.top", "mysubsplay.com",
        "mysubsplay.xyz", "emeralddrift.world", "emeralddrift.xyz", "ivorysummit.xyz",
        "shiora.xyz", "broforgotsave.xyz", "eclipseharbor.xyz", "silverhaze.xyz",
        "velvet.xyz", "aurora.xyz", "distantdaydreams.org",
    ]

    /// Whether a host is a Megaplay/RapidCloud-style CDN that needs anti-hotlinking
    /// Referer/Origin headers. Mirrors `NetworkConfig.isMegaCdnHost()`.
    static func isMegaCdnHost(_ host: String, path: String, fullURL: String) -> Bool {
        let h = host.lowercased()
        // Never inject Megaplay headers into official providers or public APIs.
        for marker in ["anichan", "otakudesu", "animetosho", "opensubtitles", "github.com",
                       "googleapis.com", "groq.com", "openai.com", "anilist.co",
                       "animehot", "anitv", "hianimes.se"] where h.contains(marker) {
            return false
        }
        for cdn in knownMegaCDNHosts where h == cdn || h.hasSuffix("." + cdn) {
            return true
        }
        if h.contains("megaplay") || h.contains("megacloud") || h.contains("rabbitstream")
            || h.contains("dokicloud") || h.contains("rapid-cloud") || h.contains("shiora")
            || h.contains("broforgotsave") || h.contains("velvet") || h.contains("aurora") {
            return true
        }
        if isMediaURL(path: path, fullURL: fullURL) {
            let tlds = [".world", ".buzz", ".top", ".xyz", ".to", ".cc", ".site", ".space",
                        ".cfd", ".biz", ".monster", ".quest", ".live", ".stream", ".cloud",
                        ".press", ".lat", ".fun", ".lol", ".tech", ".link", ".video", ".vip", ".tv"]
            if tlds.contains(where: { h.hasSuffix($0) }) { return true }
            if h.contains("cdn") || h.contains("stream") || h.contains("play") || h.contains("edge") {
                return true
            }
        }
        return false
    }

    /// Whether a path/URL points at a streaming media file or subtitle file.
    /// Mirrors `NetworkConfig.isMediaUrl()`.
    static func isMediaURL(path: String, fullURL: String) -> Bool {
        let p = path.lowercased()
        let f = fullURL.lowercased()
        return p.contains("/anime/") || p.contains("/ep/")
            || p.contains("/tracks/") || p.contains("/subtitles/")
            || p.hasSuffix(".m3u8") || p.hasSuffix(".ts") || p.hasSuffix(".m4s") || p.hasSuffix(".mp4")
            || p.hasSuffix(".vtt") || p.hasSuffix(".srt")
            || f.contains(".m3u8") || f.contains(".ts") || f.contains(".m4s")
            || f.contains(".vtt") || f.contains(".srt")
    }

    /// Pick the right Referer for a host/provider/target URL (anti-403).
    /// Mirrors `NetworkConfig.resolveAppropriateReferer()`.
    static func resolveAppropriateReferer(host: String, provider: String, fullURL: String) -> String {
        let h = host.lowercased()
        let prov = provider.lowercased()
        let f = fullURL.lowercased()
        if h.contains("dramahot") || h.contains("zokoanime") || h.contains("drama1")
            || f.contains("drama1") || prov.contains("zoko") {
            return zokoAnimeBase + "/"
        }
        if h.contains("otakudesu") || h.contains("putarin") || prov.contains("otaku") {
            return otakudesuBase + "/"
        }
        if h.contains("anichan") || prov.contains("anichan") {
            return aniChanBase + "/"
        }
        if h.contains("animehot") || h.contains("anitv") || h.contains("hianimes.se") || prov.contains("hianimes") {
            return hianimesSeBase + "/"
        }
        if h.contains("animetosho") || prov.contains("animetosho") {
            return animeToshoBase + "/"
        }
        if h.contains("opensubtitles") || prov.contains("opensubtitles") {
            return openSubtitlesBase + "/"
        }
        if h.contains("hianime.to") || h.contains("hianime.at") || prov.contains("hianime") {
            return megaplayBase + "/"
        }
        return megaplayBase + "/"
    }
}
