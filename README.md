# Shisen iOS

Port iOS dari **Shisen v1.2.5-beta.3**, aplikasi streaming anime Android native (100% Java). Ditulis ulang di SwiftUI, tanpa dependensi eksternal. Lisensi GPL-3.0.

> Port tidak resmi. Bukan aplikasi resmi Shisen, dan tidak terafiliasi dengan pengembang aslinya. Konten berasal dari sumber pihak ketiga; gunakan sesuai hukum yang berlaku.

## Fitur

- Beranda, jadwal mingguan, katalog + filter, genre, dan pencarian (AniList)
- Detail anime lengkap: sinopsis, musim & seri terkait, film terkait
- Daftar episode grid 3 kolom, episode yang sudah ditonton ditandai "DITONTON"
- Pemutar AVPlayer: ganti server, kecepatan, subtitle, PiP, lewati OP/ED otomatis (AniSkip)
- Riwayat tonton + lanjutkan dari posisi terakhir (tersimpan per episode)
- Favorit, 5 tema, mode aman, pengaturan subtitle (bahasa, ukuran font, delay, latar)
- Sumber stream: HiAnime, AniChan, Otakudesu, Internet Archive

Yang belum ada: unduh episode, notifikasi jadwal.

## Syarat

- iPhone iOS 17 ke atas
- Mac dengan Xcode 16+ (kalau mau build sendiri)
- Apple ID (gratis bisa, sertifikat berlaku 7 hari)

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

Isi `Shisen/Services/Secrets.swift` dengan nilai dari source Android (`HiAnimeClient.java`: `MEGA_KEY`/`MEGA_IV`, `AniChanClient.java`: `activeK`/`activeO`/`activeB`). Kunci yang sama juga sudah dipublikasikan di repo Android upstream, jadi menyalinnya dari sana tidak menambah eksposur apa pun.

## Struktur project

```
Shisen/
├── ShisenApp.swift          # Entry point, SwiftData
├── Models/                  # Anime, Episode, HistoryEntry, WatchProgress
├── Services/                # AniList, HiAnime, AniChan, Otakudesu, StreamResolver
├── Subtitles/               # Parser + Smart Merge (fansub vs bawaan)
├── Views/                   # Home, Catalog, Detail, Player, Settings, History
├── Store/                   # AppSettings, ThemeManager, ShisenStore
└── Resources/               # AppIcon, Assets
.github/workflows/ios.yml    # Build .ipa unsigned di GitHub Actions
```

## Build otomatis

Setiap push ke `main` menjalankan workflow **Build iOS IPA** di GitHub Actions (runner `macos-15`, unsigned build). Artifact `Shisen-unsigned-ipa` muncul di halaman run kalau build sukses.

## Kontribusi

Pull request dan issue dipersilakan. Kalau mengubah tampilan atau perilaku, usahakan tetap sama dengan aplikasi Android-nya. Sebelum push, pastikan project tetap bisa di-build (`⌘B` di Xcode) karena tidak ada test otomatis di repo ini.

## Lisensi

GPL-3.0 — lihat [LICENSE](LICENSE). Source Android © Shisen contributors.
