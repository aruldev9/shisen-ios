# Changelog

Semua perubahan penting pada proyek **Shisen iOS** dicatat di file ini.

## [v1.2.5-beta.4] - 2026-12-05

### Ditambahkan
- **Tombol Picture-in-Picture (PiP)** di player video (`PlayerView.swift`) untuk melanjutkan tontonan dalam jendela mengambang.
- **Tahun rilis di kartu poster** (`AnimeCardView.swift`) untuk memudahkan mengenali tahun tayang seri anime langsung dari daftar poster.

### Diperbaiki & Ditingkatkan
- Perbaikan error build pada controller Picture-in-Picture di `PlayerView.swift`.
- Pembaruan workflow GitHub Actions (`.github/workflows/ios.yml`) untuk menerbitkan build `main` sebagai prerelease otomatis dan rilis tag `v*` sebagai release.
- Pembaruan dokumentasi `README.md` (fitur PiP, tahun rilis poster, screenshot aplikasi, dan struktur proyek).

## [v1.2.5-beta.3]

### Rilis Awal
- Port iOS dari **Shisen v1.2.5-beta.3** menggunakan SwiftUI tanpa dependensi eksternal.
- Beranda, Jadwal mingguan, Katalog (82 genre), Pencarian, Detail anime & episode, Player HLS (AVPlayer, subtitle Indonesia, resume, AniSkip, ganti server), Riwayat, Favorit, dan Pengaturan tema/subtitle/API key.
