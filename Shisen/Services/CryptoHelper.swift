// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/service/HiAnimeClient.java
//              (decryptMegaPayload) + AniChanClient.java (decryptPayload)

import Foundation
import CommonCrypto
import CryptoKit

/// Symmetric decryption helpers for the stream providers' encrypted payloads.
///
/// IMPORTANT: the key material itself is NOT included in this project
/// (see Secrets.swift). The user fills it from their own Android source
/// copy. The algorithms below are direct ports of the Java implementations:
/// - Megaplay: AES-256-CBC, PKCS7 padding (`Cipher.getInstance("AES/CBC/PKCS5Padding")`)
/// - AniChan: AES-256-GCM, 128-bit tag (`Cipher.getInstance("AES/GCM/NoPadding")`)
///   with the key derived as HMAC-SHA256(key: O XOR B, message: session token N)
enum CryptoHelper {
    enum CryptoError: LocalizedError {
        case invalidKeyMaterial
        case decryptionFailed

        var errorDescription: String? {
            switch self {
            case .invalidKeyMaterial: return "Materi kunci dekripsi tidak valid"
            case .decryptionFailed: return "Gagal mendekripsi payload stream"
            }
        }
    }

    /// AES-256-CBC decrypt (PKCS7). `ciphertext` is raw bytes.
    static func aesCBCDecrypt(ciphertext: Data, key: Data, iv: Data) throws -> Data {
        guard key.count == 32, iv.count == 16 else { throw CryptoError.invalidKeyMaterial }
        var out = Data(count: ciphertext.count + kCCBlockSizeAES128)
        var outLength = 0
        let outCapacity = out.count
        let status = out.withUnsafeMutableBytes { outPtr in
            ciphertext.withUnsafeBytes { dataPtr in
                key.withUnsafeBytes { keyPtr in
                    iv.withUnsafeBytes { ivPtr in
                        CCCrypt(CCOperation(kCCDecrypt),
                                CCAlgorithm(kCCAlgorithmAES),
                                CCOptions(kCCOptionPKCS7Padding),
                                keyPtr.baseAddress, key.count,
                                ivPtr.baseAddress,
                                dataPtr.baseAddress, ciphertext.count,
                                outPtr.baseAddress, outCapacity,
                                &outLength)
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw CryptoError.decryptionFailed }
        out.count = outLength
        return out
    }

    /// AES-256-CBC decrypt of a base64 (standard or URL-safe) payload, returning UTF-8 text.
    /// Mirrors `HiAnimeClient.decryptMegaPayload()`.
    static func decryptMegaPayload(_ base64URLData: String, key: Data, iv: Data) -> String? {
        var b64 = base64URLData.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let cipherBytes = Data(base64Encoded: b64) else { return nil }
        guard let plain = try? aesCBCDecrypt(ciphertext: cipherBytes, key: key, iv: iv) else { return nil }
        return String(data: plain, encoding: .utf8)
    }

    /// AES-256-GCM decrypt. `combined` must be ciphertext+tag (tag appended, 16 bytes).
    static func aesGCMDecrypt(combined: Data, key: Data, nonce: Data) throws -> Data {
        let symmetricKey = SymmetricKey(data: key)
        let sealedBox = try AES.GCM.SealedBox(combined: combined)
        _ = nonce // nonce is embedded in the sealed box's combined form for this provider
        return try AES.GCM.open(sealedBox, using: symmetricKey)
    }

    /// HMAC-SHA256. Mirrors the `Mac.getInstance("HmacSHA256")` usage in AniChanClient.
    static func hmacSHA256(key: Data, message: Data) -> Data {
        let symmetricKey = SymmetricKey(data: key)
        let mac = HMAC<SHA256>.authenticationCode(for: message, using: symmetricKey)
        return Data(mac)
    }
}
