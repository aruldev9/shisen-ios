# Shisen iOS

[![Build](https://github.com/aruldev9/shisen-ios/actions/workflows/ios.yml/badge.svg)](https://github.com/aruldev9/shisen-ios/actions)
[![Swift](https://img.shields.io/badge/Swift-5.0-orange.svg)](https://swift.org)
[![iOS](https://img.shields.io/badge/iOS-17%2B-blue.svg)](https://developer.apple.com/ios/)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-green.svg)](LICENSE)

Port iOS dari **Shisen v1.2.5-beta.3** (aplikasi streaming anime Android), ditulis ulang di SwiftUI dari nol — tanpa dependensi eksternal. Dibuat oleh teman pengembang asli Shisen.

## Fitur

- **Beranda** — anime trending, populer, dan top berdasarkan AniList
- **Jadwal** — jadwal tayang mingguan (Senin–Minggu, zona Asia/Jakarta)
- **Katalog** — filter genre (82 genre), tipe, status, dan urutan
- **Kartu poster** — tahun rilis tampil langsung di poster untuk memudahkan mengenali seri lama
- **Pencarian** — cari anime berdasarkan judul
- **Detail** — sinopsis, info anime, dan daftar episode lengkap (judul, tanggal tayang, rating IMDb per episode, sinopsis berbahasa Indonesia)
- **Player** — streaming HLS dengan AVPlayer, subtitle Indonesia, tombol Picture-in-Picture, lanjutkan menonton (resume), lewati opening/ending otomatis (AniSkip), ganti server
- **Riwayat** — riwayat tontonan dan progres per episode
- **Favorit** — simpan anime favorit
- **Pengaturan** — 5 tema warna, ukuran & delay subtitle, latar subtitle, API key OMDb, model Gemini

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

### macOS (Desktop)

| Beranda | Beranda (baris) |
|---|---|
| <img src="docs/screenshots/mac-01-beranda.jpg" width="430"> | <img src="docs/screenshots/mac-02-beranda-baris.jpg" width="430"> |

| Pencarian | Jadwal |
|---|---|
| <img src="docs/screenshots/mac-03-pencarian.jpg" width="430"> | <img src="docs/screenshots/mac-04-jadwal.jpg" width="430"> |

| Katalog | Riwayat |
|---|---|
| <img src="docs/screenshots/mac-05-katalog.jpg" width="430"> | <img src="docs/screenshots/mac-06-riwayat.jpg" width="430"> |

| Pengaturan |
|---|
| <img src="docs/screenshots/mac-07-pengaturan.jpg" width="430"> |

## Syarat

- iPhone iOS 17 ke atas
- Mac macOS 14 ke atas (Apple Silicon & Intel, Universal)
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

## Struktur proyek

```text
shisen-ios/
├── .github/workflows/ios.yml   # Build .ipa otomatis di GitHub Actions
├── Shisen.xcodeproj/            # Project Xcode
├── Shisen/
│   ├── ShisenApp.swift         # Entry point aplikasi
│   ├── Info.plist
│   ├── Assets.xcassets/        # Ikon aplikasi & warna aksen
│   ├── Models/                 # Anime, Episode, Genre, StreamSource, SubtitleModels
│   ├── Views/                  # Home, Schedule, Catalog, Search, Detail,
│   │                           # Player, History, Settings, AnimeCard, Content
│   ├── Services/               # AniList, HiAnime, HianimesSe, AniChan, Otakudesu,
│   │                           # Internet Archive, Kitsu, OMDb, AniSkip,
│   │                           # StreamResolver, SubtitleService, Secrets, dll.
│   ├── Store/                  # AppSettings & ShisenStore (SwiftData)
│   ├── Subtitles/              # Parser, manager & merge engine subtitle
│   └── Themes/                 # AppTheme (5 tema warna)
├── docs/screenshots/            # Screenshot aplikasi (dipakai README)
├── gen_pbxproj.py               # Generator project.pbxproj
├── verify_project.py            # Verifikasi struktur project
└── LICENSE                      # GPL-3.0
```

## Cara kerja

| Bagian | Sumber |
|---|---|
| Metadata anime, jadwal, pencarian | AniList GraphQL |
| Detail episode (judul, tanggal, still) | Kitsu API |
| Rating IMDb per episode | OMDb API (butuh API key, diisi di Pengaturan) |
| Terjemahan judul & sinopsis | Gemini |
| Stream anime | HiAnime → HianimesSe → AniChan → Otakudesu → Internet Archive (otomatis pindah server kalau gagal) |
| Lewati opening/ending | AniSkip |
| Subtitle | SubtitleService + Smart Merge |

## Lisensi

GPL-3.0 — lihat [LICENSE](LICENSE).
