// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
//
// !!! TIDAK ADA KUNCI DI SINI — JANGAN COMMIT KUNCI ASLI !!!
//
// The Android source embeds two sets of decryption key material that the
// stream providers require:
//
//   1. Megaplay AES-256-CBC key (32 bytes) + IV (16 bytes)
//      Android: HiAnimeClient.java — `MEGA_KEY` / `MEGA_IV`
//   2. AniChan AES-GCM key material (base64 strings "O" and "B") + the
//      `X-Wk` header value ("K")
//      Android: AniChanClient.java — `activeK` / `activeO` / `activeB`
//
// Those values are deliberately NOT copied into this project. To enable
// HiAnime/Megaplay and AniChan playback, fill the constants below with the
// values from YOUR OWN copy of the Android source (the files above), then
// rebuild. Until then, those two providers return a clear error and the
// resolver falls through to the next tier (Otakudesu / Internet Archive).
//
// AniList, AniSkip, AnimeTosho, OpenSubtitles, Kitsunekko and Google
// Translate need no key at all and work out of the box.

import Foundation

enum Secrets {
    // MARK: - Megaplay (HiAnimeClient.decryptMegaPayload)
    /// 32-byte AES key. Copy from HiAnimeClient.java `MEGA_KEY`.
    static let megaplayKey: Data? = nil
    /// 16-byte IV. Copy from HiAnimeClient.java `MEGA_IV`.
    static let megaplayIV: Data? = nil

    // MARK: - AniChan (AniChanClient.decryptPayload)
    /// `X-Wk` header value. Copy from AniChanClient.java `activeK`.
    static let aniChanK: String? = nil
    /// Base64 "O" value. Copy from AniChanClient.java `activeO`.
    static let aniChanO: String? = nil
    /// Base64 "B" value. Copy from AniChanClient.java `activeB`.
    static let aniChanB: String? = nil

    /// True when the Megaplay key material has been filled in.
    static var hasMegaplayKeys: Bool {
        megaplayKey?.count == 32 && megaplayIV?.count == 16
    }

    /// True when the AniChan key material has been filled in.
    static var hasAniChanKeys: Bool {
        aniChanK != nil && aniChanO != nil && aniChanB != nil
    }

    /// HMAC key for the AniChan payload: byte-wise XOR of the decoded O and B
    /// values (truncated to the shorter one). Mirrors AniChanClient.decryptPayload().
    static func aniChanHMACKey() -> Data? {
        guard let oStr = aniChanO, let bStr = aniChanB,
              let rawO = Data(base64Encoded: oStr),
              let rawB = Data(base64Encoded: bStr) else { return nil }
        let count = min(rawO.count, rawB.count)
        var out = Data(count: count)
        for i in 0..<count { out[i] = rawO[i] ^ rawB[i] }
        return out
    }
}
