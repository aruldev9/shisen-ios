# Changelog

Semua perubahan penting pada proyek **Shisen iOS & Mac OS** dicatat di file ini.

## [v1.2.7] - 2026-12-06

### Ditambahkan
- **Versi macOS (Mac Catalyst, Universal)** — aplikasi desktop dengan tampilan ala Netflix/Nuvio: hero banner, baris poster besar, navigasi atas; tersedia sebagai `Shisen-macOS.dmg` di halaman Releases.
- **Judul episode di player** — judul episode tampil di layar loading dan bar atas player.

### Diperbaiki & Ditingkatkan
- **Spanduk "cancelled" tidak lagi muncul** — error pembatalan saat pindah tab/menu (termasuk `URLError(.cancelled)`) kini diabaikan.
- **Subtitle tidak lagi tertutup dock macOS** saat kontrol player tampil.
- Build macOS kini memakai scheme Xcode bersama dan binary Universal (Apple Silicon & Intel); DMG tidak lagi dibuat bila executable gagal terbentuk.
- Pembaruan dokumentasi `README.md` (penjelasan versi macOS, screenshot desktop, dan cara install DMG).

## [v1.2.5-beta.4] - 2026-12-05

### Ditambahkan
- **Tombol Picture-in-Picture (PiP)** di player video (`PlayerView.swift`) untuk melanjutkan tontonan dalam jendela mengambang.
- **Tahun rilis di kartu poster** (`AnimeCardView.swift`) untuk memudahkan mengenali tahun tayang seri anime langsung dari daftar poster.
- **Layar loading player bermerek** — judul dan banner anime tampil saat stream dimuat, bukan layar hitam.
- **Riwayat tontonan lokal per perangkat** — riwayat hanya tersimpan di perangkat masing-masing, tidak disinkronkan antar pengguna.

### Diperbaiki & Ditingkatkan
- Perbaikan error build pada controller Picture-in-Picture di `PlayerView.swift`.
- **Perbaikan keyboard Pengaturan** — keyboard di kolom Instruksi Terjemahan dan kolom teks Pengaturan lainnya kini bisa ditutup dengan tombol "Selesai".
- **Detail episode tidak lagi ke-reset** — poster Kitsu, rating IMDb, dan tanggal tayang tetap tampil saat pindah menu/tab atau kembali dari player.
- **Perbaikan status "Sudah ditonton" yang bocor antar anime** — kunci penyimpanan kini unik per anime; tanda tonton lama yang salah dibersihkan sekali saat pertama dibuka.
- **Poster & rating IMDb dimuat lebih awal** — saat membuka detail anime, poster episode dan rating IMDb sudah diambil duluan sehingga langsung tampil saat scroll.
- Pembaruan workflow GitHub Actions (`.github/workflows/ios.yml`) untuk menerbitkan build `main` sebagai prerelease otomatis dan rilis tag `v*` sebagai release.
- Pembaruan dokumentasi `README.md` (fitur PiP, tahun rilis poster, screenshot aplikasi, dan struktur proyek).

## [v1.2.5-beta.3]

### Rilis Awal
- Port iOS dari **Shisen v1.2.5-beta.3** menggunakan SwiftUI tanpa dependensi eksternal.
- Beranda, Jadwal mingguan, Katalog (82 genre), Pencarian, Detail anime & episode, Player HLS (AVPlayer, subtitle Indonesia, resume, AniSkip, ganti server), Riwayat, Favorit, dan Pengaturan tema/subtitle/API key.
