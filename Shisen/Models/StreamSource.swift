// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/model/StreamSource.java
//              + id/shisen/app/data/service/AniSkipClient.java (SkipResult)

import Foundation

/// A resolved playable stream. Mirrors `StreamSource.java`.
struct StreamSource: Codable {
    /// Direct HLS master (.m3u8) or progressive (.mp4) URL.
    var url: String = ""
    var quality: String = "Auto"
    var server: String = ""
    var isHls: Bool = true
    var provider: String = ""
    var subtitles: [SubtitleTrack] = []
    /// HTTP headers the player must send (Referer / Origin anti-hotlinking).
    var headers: [String: String] = [:]
    /// Direct per-resolution URLs for multi-mirror non-ABR sources ("720p", "480p", "360p").
    var qualityUrls: [String: String] = [:]
    var skipTimes: SkipResult?

    init(url: String, quality: String = "Auto", server: String = "", isHls: Bool = true) {
        self.url = url
        self.quality = quality
        self.server = server
        self.isHls = isHls
    }
}

/// OP/ED skip intervals. Mirrors `AniSkipClient.SkipResult` / `SkipInterval`.
struct SkipResult: Codable {
    var intro: SkipInterval?
    var outro: SkipInterval?
}

struct SkipInterval: Codable {
    /// Seconds.
    var startTime: Double = 0
    /// Seconds.
    var endTime: Double = 0
    /// "op" or "ed".
    var type: String = ""

    init(start: Double, end: Double, type: String) {
        self.startTime = start
        self.endTime = end
        self.type = type
    }
}
