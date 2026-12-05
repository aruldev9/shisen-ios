# Shisen iOS

Port iOS dari Shisen v1.2.5-beta.3 (aplikasi streaming anime Android). Ditulis ulang di SwiftUI. Dibuat oleh teman pengembang asli Shisen. Lisensi GPL-3.0.

## Syarat

- iPhone iOS 17 ke atas
- Apple ID (gratis bisa, sertifikat berlaku 7 hari)
- Mac dengan Xcode 16+ (kalau mau build sendiri)

## Cara install

### Opsi A — unduh .ipa dari GitHub Actions (tanpa build)

1. Buka tab [Actions](../../actions), pilih run "Build iOS IPA" terbaru yang sukses.
2. Di bagian bawah halaman run, unduh artifact **Shisen-unsigned-ipa**, lalu ekstrak zip-nya.
3. Install .ipa-nya ke iPhone pakai [Sideloadly](https://sideloadly.io/) (Mac/Windows) atau AltStore.
4. Di iPhone: Pengaturan → Umum → Manajemen VPN & Perangkat → percayai profil developer Apple ID kamu.

### Opsi B — build sendiri di Xcode

1. Clone repo ini, buka `Shisen.xcodeproj` (double-click).
2. Pilih target `Shisen` → Signing & Capabilities → centang **Automatically manage signing**, pilih Team = Apple ID kamu.
3. Colok iPhone, pilih iPhone sebagai destination, tekan **Run (⌘R)**.
4. Kalau mau file .ipa: Product → Archive → Distribute App → Custom → Copy App.

## Sebelum build pertama: isi kunci dekripsi

HiAnime dan AniChan mengenkripsi payload stream-nya (AES-256). Tanpa kunci, resolver otomatis jatuh ke Otakudesu / Internet Archive.

Isi `Shisen/Services/Secrets.swift` dengan nilai dari source Android (`HiAnimeClient.java`: `MEGA_KEY`/`MEGA_IV`, `AniChanClient.java`: `activeK`/`activeO`/`activeB`).
