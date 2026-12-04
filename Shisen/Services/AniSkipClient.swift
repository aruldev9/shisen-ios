// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/service/AniSkipClient.java

import Foundation

/// AniSkip v2 OP/ED skip-times client (no API key required).
/// Mirrors `AniSkipClient.java`.
enum AniSkipClient {
    /// Fetch skip times for an episode. Returns empty intervals when there is
    /// no MAL id or no data — never an error for missing data, mirroring
    /// `getSkipTimesWithFallback()` (empty SkipResult, not an error).
    static func getSkipTimes(malId: Int, episodeNumber: Int,
                             durationSeconds: Double) async -> SkipResult {
        guard malId > 0, episodeNumber > 0 else { return SkipResult() }
        let url = "\(NetworkConfig.aniSkipBase)/\(malId)/\(episodeNumber)"
            + "?types=op&types=ed&episodeLength=\(Int(durationSeconds > 0 ? durationSeconds : 0))"
        guard let text = try? await ShisenHTTPClient.getString(url),
              let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["found"] as? Bool == true,
              let results = root["results"] as? [[String: Any]] else {
            return SkipResult()
        }
        var result = SkipResult()
        for item in results {
            let skipType = (item["skipType"] as? String ?? "").lowercased()
            guard let interval = item["interval"] as? [String: Any] else { continue }
            let start = interval["startTime"] as? Double ?? 0
            let end = interval["endTime"] as? Double ?? 0
            if skipType == "op" {
                result.intro = SkipInterval(start: start, end: end, type: "op")
            } else if skipType == "ed" {
                result.outro = SkipInterval(start: start, end: end, type: "ed")
            }
        }
        return result
    }

    /// Merge AniSkip data into a resolved stream's skip times when the stream
    /// itself did not carry intro/outro info (Megaplay usually does).
    static func enrichIfNeeded(source: inout StreamSource, malId: Int,
                               episodeNumber: Int, durationSeconds: Double) async {
        guard source.skipTimes == nil else { return }
        let skips = await getSkipTimes(malId: malId, episodeNumber: episodeNumber,
                                       durationSeconds: durationSeconds)
        if skips.intro != nil || skips.outro != nil {
            source.skipTimes = skips
        }
    }
}
