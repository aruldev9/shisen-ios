# Shisen iOS

Port iOS (SwiftUI) dari **Shisen v1.2.5-beta.3** — aplikasi streaming anime
Android native (100% Java, lisensi **GPL-3.0**). Project Xcode lengkap, siap
dibuka dan di-build di Mac. **File .ipa tidak bisa dibuat di Linux** — kamu
yang menekan Build/Archive di Xcode di MacBook Pro M5-mu.

> Source Android: `/Users/fatchurrozi/Downloads/shisen-1.2.5-beta.3`
> (tidak diubah sama sekali — port ini hanya membaca filenya).

---

## Cara buka di Xcode

1. Di Mac, buka `Shisen.xcodeproj` (double-click).
2. Xcode akan membuka project. Pastikan **deployment target iOS 17.0** dan
   scheme **Shisen** terpilih (bar atas Xcode).
3. Pilih **Signing & Capabilities** di target `Shisen`:
   - Centang **Automatically manage signing**.
   - Pilih **Team** = Apple ID kamu (gratis boleh, lihat bagian install).
   - Bundle Identifier sudah `id.shisen.app` — kalau bentrok dengan App ID
     yang sudah ada, ganti jadi mis. `id.shisen.app.ios`.
4. Colok iPhone, pilih iPhone sebagai run destination, lalu **Run (⌘R)**.

## Cara Build / Archive jadi .ipa

1. Di Xcode: **Product → Archive**. Tunggu sampai selesai.
2. Di jendela Organizer yang muncul, klik **Distribute App → Custom →
   Copy App** (atau **Development**), lalu **Export**. Xcode akan
   menghasilkan folder berisi `Shisen.ipa`.
3. Alternatif cepat tanpa Archive: **Product → Build For → Running**,
   lalu ambil `.app` dari `~/Library/Developer/Xcode/DerivedData/Shisen-*/Build/Products/Debug-iphoneos/Shisen.app`
   dan zip menjadi `.ipa` lewat **Payload** (lihat "Cara install" di bawah).

## Cara install di iPhone

### Opsi A — Xcode gratis (paling mudah, sertifikat 7 hari)

1. Colok iPhone ke Mac, buka Xcode, pilih iPhone sebagai destination.
2. Tekan **Run (⌘R)**. Xcode menginstal Shisen langsung ke iPhone.
3. Di iPhone: **Pengaturan → Umum → Manajemen VPN & Perangkat** → percayai
   profil developer Apple ID kamu.
4. Sertifikat gratis berlaku **7 hari** — setelah itu ulangi Run dari Xcode.

### Opsi B — AltStore (7 hari, tanpa kabel setelah setup awal)

1. Install AltStore di Mac (altstore.io) dan AltStore di iPhone.
2. Di AltStore iPhone: **+** → pilih file `Shisen.ipa`.
3. Refresh tiap 7 hari dari AltStore (bisa otomatis lewat Wi-Fi).

### Opsi C — ESign / SideStore

1. Buka ESign di iPhone, import `Shisen.ipa`, sign dengan sertifikatmu,
   lalu install. Berlaku sesuai masa sertifikat yang dipakai.

---

## Sebelum pertama kali build — WAJIB: isi kunci dekripsi

HiAnime dan AniChan mengenkripsi payload stream-nya (AES-256). Kunci **tidak**
disertakan di project ini (bukan milik publik). Tanpa kunci, resolver otomatis
jatuh ke Otakudesu / Internet Archive.

1. Buka `Shisen/Services/Secrets.swift`.
2. Salin nilai dari source Android-mu sendiri:
   - `HiAnimeClient.java` → `MEGA_KEY` / `MEGA_IV` → isi `megaplayKey` / `megaplayIV`
   - `AniChanClient.java` → `activeK` / `activeO` / `activeB` → isi
     `anichanK` / `anichanO` / `anichanB`
3. Jangan commit file itu ke repo publik.

Cek status di aplikasi: **Pengaturan → Sumber Stream**.

## Fitur yang sudah di-port

| Fitur | Status | Catatan |
|---|---|---|
| Home: Sekarang / Sedang Tayang / Trending / Populer | ✅ | AniList GraphQL |
| Jadwal mingguan | ✅ | AniList airing schedule |
| Katalog + filter (format/sort/tahun/musim/status) | ✅ | AniList |
| Genre (82 genre) | ✅ | AniList |
| Pencarian (AniList + HiAnime) | ✅ | |
| Detail anime + relasi season/movie | ✅ | AniList |
| Episode list + range tabs (>100 eps) | ✅ | HiAnime → AniChan → Otakudesu |
| Rating IMDb per episode | ✅* | Opsional; API key OMDb milik pengguna disimpan di Keychain |
| Player AVPlayer (HLS/MP4) | ✅ | |
| Subtitle (ASS/SRT/VTT) + Smart Merge | ✅ | AnimeTosho + OpenSubtitles + Kitsunekko |
| Terjemahan subtitle AI (Gemini) | ✅* | Opsional; pakai API key milik pengguna yang disimpan di Keychain |
| Auto-skip OP/ED + tombol Lewati | ✅ | AniSkip + data dari server |
| Resume prompt | ✅ | |
| Riwayat + progress tontonan | ✅ | SwiftData |
| Favorit (bookmark) | ✅ | SwiftData |
| 5 tema (Shinkai, Aincrad, Sakura, Cyber, Ghibli) | ✅ | |
| Safe mode (filter konten dewasa) | ✅ | |
| Kecepatan playback 0.5–2× | ✅ | |
| Picture-in-Picture | ✅ | |
| Ganti server (HiAnime / HiAnimes.se / AniChan / Otakudesu) | ✅ | |
| Streaming HiAnime (Megaplay) | ✅* | *butuh kunci di Secrets.swift |
| Streaming AniChan | ✅* | *butuh kunci di Secrets.swift |
| Streaming Otakudesu | ✅ | |
| Streaming Internet Archive | ✅ | fallback |

## Fitur yang BELUM di-port

| Fitur | Alasan |
|---|---|
| Download episode | Belum diimplementasikan (tabel `downloads` tidak di-port) |
| Varian Android TV | Tidak relevan di iOS |
| TLS-desync / DPI-bypass | Spesifik Android (Cronet/OkHttp); iOS memakai URLSession standar |
| Double-tap seek kiri/kanan | Diganti tombol ±10 detik di player |
| In-app updater (APK) | Tidak relevan di iOS |
| Notifikasi jadwal | Belum diimplementasikan |
| Chromecast / AirPlay penuh | AirPlay tersedia via kontrol sistem; cast khusus belum ada |

### Mengaktifkan terjemahan Gemini

Di **Pengaturan → AI Subtitle (Gemini)**, masukkan API key dari
`https://aistudio.google.com/apikey`, simpan, lalu aktifkan terjemahan.
Subtitle Inggris akan diterjemahkan otomatis ke bahasa Indonesia jika subtitle
Indonesia bawaan tidak tersedia. API key disimpan di Keychain perangkat; teks
subtitle dikirim ke Google Gemini. Penggunaan API dapat dikenai kuota atau biaya
sesuai akun Google.

### Mengaktifkan rating IMDb per episode

Di **Pengaturan → Rating IMDb per Episode (OMDb)**, masukkan API key dari
`https://www.omdbapi.com/apikey.aspx`. Kunci disimpan di Keychain perangkat.
Rating hanya muncul saat OMDb memiliki nilai episode dan seri/season/episode
cocok; nilai yang tidak tersedia tidak diganti dengan rating seri. Data OMDb
berlisensi CC BY-NC 4.0, jadi gunakan sesuai ketentuan lisensinya.

## Arsitektur

```
Shisen/
├── ShisenApp.swift            Entry point (SwiftUI App)
├── Info.plist                 Bundle id id.shisen.app, ATS, audio bg mode
├── Assets.xcassets/           AppIcon (placeholder), AccentColor
├── Models/
│   ├── Anime.swift            Anime, Episode, StreamSource, SkipTimes
│   ├── SubtitleModels.swift   SubtitleTrack, SubtitleCue
│   └── Genre.swift            82 genre + adult tags
├── Services/
│   ├── NetworkConfig.swift    User-Agent, shared URLSession, cache
│   ├── ShisenHTTPClient.swift GET/POST + JSON + form + cookie jar
│   ├── HTMLHelper.swift       Ekstraksi regex (pengganti Jsoup)
│   ├── CryptoHelper.swift     AES-CBC (CommonCrypto) + AES-GCM/HMAC (CryptoKit)
│   ├── Secrets.swift          Placeholder kunci (ISI MANUAL)
│   ├── AniListClient.swift    GraphQL: home, katalog, jadwal, search, relasi
│   ├── HiAnimeClient.swift    Search, episode, server, Megaplay stream
│   ├── HianimesSeClient.swift Hianimes.se + TitleMatcher
│   ├── AniChanClient.swift    Session, episode, server, AES-GCM
│   ├── ZokoAnimeParser.swift  Parser window.__P ZokoAnime
│   ├── OtakudesuScraper.swift Search, episode, mirror embed
│   ├── InternetArchiveClient.swift Fallback stream + subtitle
│   ├── StreamResolver.swift   Urutan resolver + negative cache
│   ├── AniSkipClient.swift    Intro/outro (OP/ED) timing
│   ├── OMDbClient.swift       Rating IMDb per season/episode
│   └── SubtitleService.swift  AnimeTosho, OpenSubtitles, Kitsunekko, GtxTranslator + Gemini
├── Subtitles/
│   ├── SubtitleParser.swift   Parser ASS/SSA, WebVTT, SRT
│   ├── SubtitleMergeEngine.swift Smart Merge (offset, snap, gap-fill)
│   └── SubtitleManager.swift  Orchestrator + currentText(at:)
├── Store/
│   ├── ShisenStore.swift      SwiftData: history, bookmark, progress, cache
│   └── AppSettings.swift      Tema, subtitle, API key Gemini/OMDb, safe mode, haptics
├── Themes/
│   └── AppTheme.swift         5 tema + ThemeManager
└── Views/
    ├── ContentView.swift      TabView (Beranda/Jadwal/Katalog/Riwayat/Pengaturan)
    ├── AnimeCardView.swift    Kartu poster + lane horizontal
    ├── HomeView.swift         Feed home + lanjutkan menonton
    ├── DetailView.swift       Detail + episode + relasi
    ├── PlayerView.swift       AVPlayer + kontrol + subtitle + PiP
    ├── ScheduleView.swift     Jadwal mingguan
    ├── CatalogView.swift      Katalog + GenreView
    ├── SearchView.swift       Pencarian
    ├── HistoryView.swift      Riwayat + Favorit
    └── SettingsView.swift     Pengaturan
```

Tidak ada dependency eksternal — hanya framework Apple (SwiftUI, SwiftData,
AVKit, CryptoKit, CommonCrypto). Deployment target **iOS 17.0**.

## Lisensi

GPL-3.0 — lihat file `LICENSE`. Setiap file Swift membawa header lisensi.
Project ini adalah karya turunan dari Shisen Android (GPL-3.0); perubahan
dan porting tetap di bawah GPL-3.0.

## Build di cloud (tanpa Xcode di Mac)

Kalau tidak mau install Xcode, `.ipa` bisa dibangun di GitHub Actions (gratis, kuota
cukup untuk beberapa build per bulan). Hasilnya `.ipa` **unsigned** — pasang ke
iPhone lewat Sideloadly (sudah terpasang di Mac), yang akan menandatangani ulang
dengan Apple ID gratis (sertifikat 7 hari).

1. Buat akun GitHub (kalau belum ada) di https://github.com, lalu buat repository
   baru (misal `shisen-ios`, boleh Private).
2. Upload SEMUA isi folder project ini ke repository itu (lewat web GitHub:
   Add file → Upload files). Pastikan folder `.github/workflows/ios.yml` ikut
   ter-upload — file itu yang menjalankan build otomatis.
3. Setelah upload selesai, build jalan otomatis. Pantau di tab **Actions** →
   workflow "Build iOS IPA".
4. Kalau build sukses: buka hasil run → bagian **Artifacts** → unduh
   `Shisen-unsigned-ipa` → dapat file `Shisen-unsigned.ipa`.
5. Buka Sideloadly di Mac, colok iPhone, drag `Shisen-unsigned.ipa` ke
   Sideloadly, masukkan Apple ID, tunggu sampai terpasang.

Catatan jujur: build pertama kemungkinan **gagal** karena error compile — kode ini
belum pernah di-compile di Xcode. Kalau gagal, kirimkan log error dari tab Actions
(salin bagian merahnya) dan kodenya akan diperbaiki, lalu ulangi dari langkah 2
(upload ulang file yang diperbaiki).
