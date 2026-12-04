// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
//
// Key material copied from the Android source at the user's instruction
// (HiAnimeClient.java `MEGA_KEY`/`MEGA_IV`, AniChanClient.java
// `activeK`/`activeO`/`activeB`). Note: these same values are already
// published in the public upstream Android repo (asfaraguest/shisen), so
// copying them here adds no new exposure — but if the providers rotate
// them, update both places. If the keys ever stop being public upstream,
// move them to GitHub Secrets instead.
//
// AniList, AniSkip, AnimeTosho, OpenSubtitles, Kitsunekko and Google
// Translate need no key at all and work out of the box.

import Foundation

enum Secrets {
    // MARK: - Megaplay (HiAnimeClient.decryptMegaPayload)
    /// 32-byte AES key: first 16 bytes are "i?LMTAx0Q6,:}50U", rest 0x00.
    static let megaplayKey: Data? = {
        var d = Data("i?LMTAx0Q6,:}50U".utf8)
        d.append(contentsOf: [UInt8](repeating: 0, count: 16))
        return d
    }()
    /// 16-byte IV: "W0;27ToaUpl_P%'c".
    static let megaplayIV: Data? = Data("W0;27ToaUpl_P%'c".utf8)

    // MARK: - AniChan (AniChanClient.decryptPayload)
    /// `X-Wk` header value. From AniChanClient.java `activeK`.
    static let aniChanK: String? = "5939d4a9"
    /// Base64 "O" value. From AniChanClient.java `activeO`.
    static let aniChanO: String? = "dkWA0qORFIXf7TVJbKyaUxMz3ge7v5Wgs180s/y7EqQ="
    /// Base64 "B" value. From AniChanClient.java `activeB`.
    static let aniChanB: String? = "NpQaEnrwsH10xmWCRnJwicm1KZUXASk4vQMAjUpuWNY="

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
