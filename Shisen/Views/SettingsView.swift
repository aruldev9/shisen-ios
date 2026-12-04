// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/ui/settings/SettingsActivity.java
//              + data/db/AppSettings.java (5 themes, subtitle prefs, safe mode)

import SwiftUI

/// Settings. Mirrors SettingsActivity + AppSettings:
/// theme picker (5 themes), default subtitle language, auto-skip OP/ED,
/// playback speed, subtitle font size, safe mode, haptics, and about.
struct SettingsView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        NavigationStack {
            Form {
                Section("Tema") {
                    ForEach(AppTheme.all) { theme in
                        Button {
                            themeManager.setTheme(theme)
                        } label: {
                            HStack {
                                Circle()
                                    .fill(theme.accent)
                                    .frame(width: 20, height: 20)
                                Text(theme.displayName)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if themeManager.currentTheme == theme {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(themeManager.current.accent)
                                }
                            }
                        }
                    }
                }

                Section("Subtitle") {
                    Picker("Bahasa default", selection: $settings.defaultSubtitleLang) {
                        Text("Indonesia").tag("id")
                        Text("English").tag("en")
                        Text("Mati").tag(AppSettings.subLangOff)
                    }
                    HStack {
                        Text("Ukuran font")
                        Spacer()
                        Text("\(Int(settings.subtitleFontSize))")
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.subtitleFontSize, in: 14...25, step: 1)
                }

                Section("Pemutar") {
                    Toggle("Lewati OP/ED otomatis", isOn: $settings.autoSkipEnabled)
                    Picker("Kecepatan default", selection: $settings.playbackSpeed) {
                        Text("0.5×").tag(0.5)
                        Text("0.75×").tag(0.75)
                        Text("1×").tag(1.0)
                        Text("1.25×").tag(1.25)
                        Text("1.5×").tag(1.5)
                        Text("2×").tag(2.0)
                    }
                }

                Section("Konten") {
                    Toggle("Mode aman (sembunyikan konten dewasa)", isOn: $settings.safeModeEnabled)
                    Toggle("Haptic feedback", isOn: $settings.hapticEnabled)
                }

                Section("Sumber Stream") {
                    HStack {
                        Text("Kunci dekripsi stream")
                        Spacer()
                        Text(Secrets.megaplayKey == nil || Secrets.anichanK == nil
                             ? "Belum diisi" : "Terisi")
                            .foregroundStyle(Secrets.megaplayKey == nil || Secrets.anichanK == nil
                                             ? .orange : .green)
                    }
                    Text("HiAnime dan AniChan membutuhkan kunci dekripsi dari source Android-mu. " +
                         "Isi Secrets.swift dengan nilai dari HiAnimeClient.java (MEGA_KEY/MEGA_IV) " +
                         "dan AniChanClient.java (activeK/activeO/activeB). Tanpa kunci, resolver " +
                         "otomatis memakai Otakudesu / Internet Archive.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Tentang") {
                    HStack {
                        Text("Versi")
                        Spacer()
                        Text("1.2.5-beta.3")
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Lisensi")
                        Spacer()
                        Text("GPL-3.0")
                            .foregroundStyle(.secondary)
                    }
                    Link("Source Android (GitHub)", destination: URL(string: "https://github.com/")!)
                        .font(.footnote)
                    Text("Shisen iOS adalah port tidak resmi dari Shisen Android. " +
                         "Konten berasal dari sumber pihak ketiga; gunakan sesuai hukum yang berlaku.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Pengaturan")
        }
    }
}
