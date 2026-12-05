# Shisen iOS

Port iOS dari Shisen v1.2.5-beta.3 (aplikasi streaming anime Android). Ditulis ulang di SwiftUI. Dibuat oleh teman pengembang asli Shisen. Lisensi GPL-3.0.

## Tampilan

| Beranda | Detail | Episode |
|---|---|---|
| <img src="docs/screenshots/01-beranda.jpg" width="250"> | <img src="docs/screenshots/02-detail.jpg" width="250"> | <img src="docs/screenshots/03-episode.jpg" width="250"> |

| Jadwal | Katalog | Riwayat |
|---|---|---|
| <img src="docs/screenshots/04-jadwal.jpg" width="250"> | <img src="docs/screenshots/05-katalog.jpg" width="250"> | <img src="docs/screenshots/06-riwayat.jpg" width="250"> |

| Pengaturan |
|---|
| <img src="docs/screenshots/07-pengaturan.jpg" width="250"> |

## Syarat

- iPhone iOS 17 ke atas
- Apple ID (gratis bisa, sertifikat berlaku 7 hari)
- Mac dengan Xcode 16+ (kalau mau build sendiri)

## Cara install

### Opsi A — unduh .ipa dari halaman Releases (tanpa build)

1. Buka halaman [Releases](../../releases), unduh file `Shisen-unsigned.ipa` dari rilis terbaru.
2. Install .ipa-nya ke iPhone pakai [Sideloadly](https://sideloadly.io/) (Mac/Windows) atau AltStore.
3. Di iPhone: Pengaturan → Umum → Manajemen VPN & Perangkat → percayai profil developer Apple ID kamu.

### Opsi B — build sendiri di Xcode

1. Clone repo ini, buka `Shisen.xcodeproj` (double-click).
2. Pilih target `Shisen` → Signing & Capabilities → centang **Automatically manage signing**, pilih Team = Apple ID kamu.
3. Colok iPhone, pilih iPhone sebagai destination, tekan **Run (⌘R)**.
4. Kalau mau file .ipa: Product → Archive → Distribute App → Custom → Copy App.

## Sebelum build pertama: isi kunci dekripsi

HiAnime dan AniChan mengenkripsi payload stream-nya (AES-256). Tanpa kunci, resolver otomatis jatuh ke Otakudesu / Internet Archive.

Isi `Shisen/Services/Secrets.swift` dengan nilai dari source Android (`HiAnimeClient.java`: `MEGA_KEY`/`MEGA_IV`, `AniChanClient.java`: `activeK`/`activeO`/`activeB`).
