// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/ui/settings/SettingsActivity.java
//              + data/db/AppSettings.java (5 themes, subtitle prefs, safe mode)

import SwiftUI

/// Settings. Mirrors SettingsActivity + AppSettings:
/// theme picker (5 themes), default subtitle language, auto-skip OP/ED,
/// playback speed, subtitle font size and position, safe mode, haptics, and about.
///
/// NOTE: each Section lives in its own computed property. Keeping the whole
/// Form in one `body` expression made the Swift compiler time out on
/// type-checking ("unable to type-check this expression in reasonable time").
struct SettingsView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var settings: AppSettings
    @State private var geminiAPIKeyInput = ""
    @State private var hasGeminiAPIKey = false
    @State private var omdbAPIKeyInput = ""
    @State private var hasOMDbAPIKey = false
    @State private var showGeminiAlert = false
    @State private var geminiAlertMessage = ""

    /// Field teks yang sedang aktif. Dipakai toolbar keyboard "Selesai":
    /// tanpa ini keyboard TextEditor "Instruksi Terjemahan" (dan field
    /// lainnya) tidak bisa ditutup dan pengguna harus keluar dari aplikasi.
    private enum SettingsField: Hashable {
        case geminiAPIKey, omdbAPIKey, geminiModel, geminiPrompt
    }
    @FocusState private var focusedField: SettingsField?

    private static let androidSourceURL = URL(string: "https://github.com/asfaraguest/shisen")!
    private static let forkSourceURL = URL(string: "https://github.com/aruldev9/shisen-ios")!

    private var keysConfigured: Bool {
        Secrets.hasMegaplayKeys && Secrets.hasAniChanKeys
    }

    var body: some View {
        NavigationStack {
            #if targetEnvironment(macCatalyst)
            macSettingsView
                .toolbar(.hidden, for: .navigationBar)
                .onAppear(perform: refreshGeminiKeyStatus)
                .alert("API Key", isPresented: $showGeminiAlert) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(geminiAlertMessage)
                }
            #else
            Form {
                themeSection
                subtitleSection
                aiSubtitleSection
                geminiAPIKeySection
                omdbAPIKeySection
                geminiModelSection
                geminiPromptSection
                playerSection
                contentSection
                streamSection
                aboutSection
            }
            .navigationTitle("Pengaturan")
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Selesai") { focusedField = nil }
                }
            }
            .onAppear(perform: refreshGeminiKeyStatus)
            .alert("API Key", isPresented: $showGeminiAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(geminiAlertMessage)
            }
            #endif
        }
    }

    private var themeSection: some View {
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
    }

    private var subtitleSection: some View {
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
            HStack {
                Text("Posisi subtitle")
                Spacer()
                Text("\(Int(((1 - settings.subtitleVerticalPosition) * 100).rounded()))% dari bawah")
                    .foregroundStyle(.secondary)
            }
            Slider(value: $settings.subtitleVerticalPosition,
                   in: AppSettings.minimumSubtitleVerticalPosition...AppSettings.maximumSubtitleVerticalPosition,
                   step: 0.01)
                .accessibilityLabel("Jarak subtitle dari bawah")
            Text("Default sekitar 12% dari bawah gambar video; geser untuk menyesuaikan.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            // Delay subtitle (Android: subtitle offset picker).
            // Nilai ini sebelumnya tersimpan tapi tidak ada UI-nya dan
            // tidak pernah dipakai player — sekarang keduanya diperbaiki.
            HStack {
                Text("Delay subtitle")
                Spacer()
                Text(offsetLabel)
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { Double(settings.subtitleOffsetMs) / 1000 },
                set: { settings.subtitleOffsetMs = Int64($0 * 1000) }
            ), in: -5...5, step: 0.5)
            Toggle("Latar belakang subtitle", isOn: $settings.subtitleBackgroundEnabled)
        }
    }

    private var offsetLabel: String {
        let s = Double(settings.subtitleOffsetMs) / 1000
        if s == 0 { return "0 dtk" }
        return String(format: "%+.1f dtk", s)
    }

    private var aiSubtitleSection: some View {
        Section("AI Subtitle (Gemini)") {
            Toggle("Terjemahkan subtitle dengan Gemini", isOn: $settings.geminiTranslationEnabled)
            Text("Pilih Gemini AI di player untuk menerjemahkan subtitle Inggris. Kini 60 baris per batch, sampai 3 permintaan bersamaan, dan hasil disimpan sementara agar pemutaran ulang lebih cepat.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if settings.geminiTranslationEnabled && !hasGeminiAPIKey {
                Label("API key belum disimpan.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            Text("Kuota mengikuti project dan model Gemini. Jika batas sementara tercapai, aplikasi akan mencoba ulang otomatis.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text("Sinopsis dan judul episode diterjemahkan terpisah tanpa memakai API key Gemini.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var geminiAPIKeySection: some View {
        Section("API Key Gemini") {
            SecureField("API key Gemini", text: $geminiAPIKeyInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.password)
                .focused($focusedField, equals: .geminiAPIKey)

            Button("Simpan API key") {
                saveGeminiAPIKey()
            }
            .disabled(geminiAPIKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if hasGeminiAPIKey {
                Button("Hapus API key", role: .destructive) {
                    deleteGeminiAPIKey()
                }
            }

            Label(
                hasGeminiAPIKey ? "API key tersimpan di Keychain perangkat" : "API key belum diatur",
                systemImage: hasGeminiAPIKey ? "checkmark.circle.fill" : "key"
            )
            .font(.footnote)
            .foregroundStyle(hasGeminiAPIKey ? .green : .secondary)

            Link("Buat API key Gemini", destination: URL(string: "https://aistudio.google.com/apikey")!)
                .font(.footnote)
            Link("Lihat kuota & penggunaan", destination: URL(string: "https://aistudio.google.com/rate-limit?timeRange=last-28-days")!)
                .font(.footnote)
        }
    }

    private var omdbAPIKeySection: some View {
        Section("Rating IMDb per Episode (OMDb)") {
            SecureField("API key OMDb", text: $omdbAPIKeyInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.password)
                .focused($focusedField, equals: .omdbAPIKey)

            Button("Simpan API key OMDb") {
                saveOMDbAPIKey()
            }
            .disabled(omdbAPIKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if hasOMDbAPIKey {
                Button("Hapus API key OMDb", role: .destructive) {
                    deleteOMDbAPIKey()
                }
            }

            Label(
                hasOMDbAPIKey ? "API key tersimpan di Keychain perangkat" : "API key belum diatur",
                systemImage: hasOMDbAPIKey ? "checkmark.circle.fill" : "key"
            )
            .font(.footnote)
            .foregroundStyle(hasOMDbAPIKey ? .green : .secondary)

            Link("Buat API key OMDb", destination: URL(string: "https://www.omdbapi.com/apikey.aspx")!)
                .font(.footnote)
            Text("Rating episode hanya ditampilkan jika tersedia dari OMDb dan cocok dengan seri serta nomor season/episode. Data OMDb berlisensi CC BY-NC 4.0; ikuti ketentuan penggunaannya.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var geminiModelSection: some View {
        Section("Model Gemini") {
            TextField("Nama model", text: $settings.geminiModel)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focusedField, equals: .geminiModel)
            Text("Flash Lite direkomendasikan untuk terjemahan lebih cepat.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Gunakan model cepat") {
                settings.geminiModel = AppSettings.defaultGeminiModel
            }
            .disabled(settings.geminiModel == AppSettings.defaultGeminiModel)
        }
    }

    private var geminiPromptSection: some View {
        Section("Instruksi Terjemahan") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Tambahan opsional untuk gaya terjemahan.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextEditor(text: $settings.geminiCustomPrompt)
                    .frame(minHeight: 100)
                    .focused($focusedField, equals: .geminiPrompt)
            }
        }
    }

    private func refreshGeminiKeyStatus() {
        do {
            hasGeminiAPIKey = try AppSettings.hasGeminiAPIKey()
            hasOMDbAPIKey = try AppSettings.hasOMDbAPIKey()
        } catch {
            geminiAlertMessage = error.localizedDescription
            showGeminiAlert = true
        }
    }

    private func saveGeminiAPIKey() {
        do {
            try AppSettings.saveGeminiAPIKey(geminiAPIKeyInput)
            focusedField = nil
            geminiAPIKeyInput = ""
            hasGeminiAPIKey = true
            geminiAlertMessage = "API key Gemini tersimpan aman di Keychain perangkat."
            showGeminiAlert = true
        } catch {
            geminiAlertMessage = error.localizedDescription
            showGeminiAlert = true
        }
    }

    private func deleteGeminiAPIKey() {
        do {
            try AppSettings.deleteGeminiAPIKey()
            hasGeminiAPIKey = false
            settings.geminiTranslationEnabled = false
            geminiAlertMessage = "API key Gemini sudah dihapus."
            showGeminiAlert = true
        } catch {
            geminiAlertMessage = error.localizedDescription
            showGeminiAlert = true
        }
    }

    private func saveOMDbAPIKey() {
        do {
            try AppSettings.saveOMDbAPIKey(omdbAPIKeyInput)
            focusedField = nil
            omdbAPIKeyInput = ""
            hasOMDbAPIKey = true
            geminiAlertMessage = "API key OMDb tersimpan aman di Keychain perangkat."
            showGeminiAlert = true
        } catch {
            geminiAlertMessage = error.localizedDescription
            showGeminiAlert = true
        }
    }

    private func deleteOMDbAPIKey() {
        do {
            try AppSettings.deleteOMDbAPIKey()
            hasOMDbAPIKey = false
            geminiAlertMessage = "API key OMDb sudah dihapus."
            showGeminiAlert = true
        } catch {
            geminiAlertMessage = error.localizedDescription
            showGeminiAlert = true
        }
    }

    private var playerSection: some View {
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
    }

    private var contentSection: some View {
        Section("Konten") {
            Toggle("Mode aman (sembunyikan konten dewasa)", isOn: $settings.safeMode)
            Toggle("Haptic feedback", isOn: $settings.hapticEnabled)
        }
    }

    private var streamSection: some View {
        Section("Sumber Stream") {
            HStack {
                Text("Kunci dekripsi stream")
                Spacer()
                Text(keysConfigured ? "Terisi" : "Belum diisi")
                    .foregroundStyle(keysConfigured ? .green : .orange)
            }
            Text("HiAnime dan AniChan membutuhkan kunci dekripsi dari source Android-mu. Isi Secrets.swift dengan nilai dari HiAnimeClient.java (MEGA_KEY/MEGA_IV) dan AniChanClient.java (activeK/activeO/activeB). Tanpa kunci, resolver otomatis memakai Otakudesu / Internet Archive.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var aboutSection: some View {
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
            Link("Fork by aruldev9", destination: Self.forkSourceURL)
                .font(.footnote)
            Link("Source Android (GitHub)", destination: Self.androidSourceURL)
                .font(.footnote)
            Text("Shisen iOS adalah port tidak resmi dari Shisen Android. Konten berasal dari sumber pihak ketiga; gunakan sesuai hukum yang berlaku.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    #if targetEnvironment(macCatalyst)
    private var macSettingsView: some View {
        ZStack {
            themeManager.current.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Pengaturan")
                            .font(.system(size: 36, weight: .heavy))
                        Text("Sesuaikan tema, tampilan subtitle, terjemahan AI, pemutar, dan API key.")
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 76)

                    // Tema
                    macCard(title: "Tema Tampilan", icon: "paintpalette.fill") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 12)], spacing: 12) {
                            ForEach(AppTheme.all) { theme in
                                let active = themeManager.currentTheme == theme
                                Button {
                                    themeManager.setTheme(theme)
                                } label: {
                                    HStack(spacing: 10) {
                                        Circle()
                                            .fill(theme.accent)
                                            .frame(width: 18, height: 18)
                                        Text(theme.displayName)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                        if active {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(theme.accent)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .background(
                                        active ? theme.accent.opacity(0.14) : themeManager.current.background.opacity(0.55),
                                        in: RoundedRectangle(cornerRadius: 12)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .stroke(active ? theme.accent : Color.primary.opacity(0.08), lineWidth: active ? 1.5 : 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Subtitle
                    macCard(title: "Subtitle", icon: "captions.bubble.fill") {
                        VStack(alignment: .leading, spacing: 18) {
                            HStack {
                                Text("Bahasa Default")
                                    .font(.system(size: 15, weight: .semibold))
                                Spacer()
                                HStack(spacing: 8) {
                                    macPillChoice(title: "Indonesia", active: settings.defaultSubtitleLang == "id") {
                                        settings.defaultSubtitleLang = "id"
                                    }
                                    macPillChoice(title: "English", active: settings.defaultSubtitleLang == "en") {
                                        settings.defaultSubtitleLang = "en"
                                    }
                                    macPillChoice(title: "Mati", active: settings.defaultSubtitleLang == AppSettings.subLangOff) {
                                        settings.defaultSubtitleLang = AppSettings.subLangOff
                                    }
                                }
                            }

                            Divider().opacity(0.15)

                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Ukuran Font")
                                        .font(.system(size: 15, weight: .semibold))
                                    Spacer()
                                    Text("\(Int(settings.subtitleFontSize)) pt")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(themeManager.current.accent)
                                }
                                Slider(value: $settings.subtitleFontSize, in: 14...25, step: 1)
                                    .tint(themeManager.current.accent)
                            }

                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Posisi Subtitle")
                                        .font(.system(size: 15, weight: .semibold))
                                    Spacer()
                                    Text("\(Int(((1 - settings.subtitleVerticalPosition) * 100).rounded()))% dari bawah")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(themeManager.current.accent)
                                }
                                Slider(value: $settings.subtitleVerticalPosition,
                                       in: AppSettings.minimumSubtitleVerticalPosition...AppSettings.maximumSubtitleVerticalPosition,
                                       step: 0.01)
                                    .tint(themeManager.current.accent)
                            }

                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Delay Subtitle")
                                        .font(.system(size: 15, weight: .semibold))
                                    Spacer()
                                    Text(offsetLabel)
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(themeManager.current.accent)
                                }
                                Slider(value: Binding(
                                    get: { Double(settings.subtitleOffsetMs) / 1000 },
                                    set: { settings.subtitleOffsetMs = Int64($0 * 1000) }
                                ), in: -5...5, step: 0.5)
                                    .tint(themeManager.current.accent)
                            }

                            Divider().opacity(0.15)

                            Toggle(isOn: $settings.subtitleBackgroundEnabled) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Latar Belakang Subtitle")
                                        .font(.system(size: 15, weight: .semibold))
                                    Text("Tambahkan kotak gelap transparan di belakang teks subtitle.")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(themeManager.current.accent)
                        }
                    }

                    // Pemutar Video
                    macCard(title: "Pemutar Video", icon: "play.rectangle.fill") {
                        VStack(alignment: .leading, spacing: 18) {
                            Toggle(isOn: $settings.autoSkipEnabled) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Lewati OP/ED Otomatis")
                                        .font(.system(size: 15, weight: .semibold))
                                    Text("Otomatis melompati intro dan outro jika data AniSkip tersedia.")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(themeManager.current.accent)

                            Divider().opacity(0.15)

                            HStack {
                                Text("Kecepatan Default")
                                    .font(.system(size: 15, weight: .semibold))
                                Spacer()
                                HStack(spacing: 8) {
                                    ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { spd in
                                        macPillChoice(title: String(format: "%.2g×", spd),
                                                      active: settings.playbackSpeed == spd) {
                                            settings.playbackSpeed = spd
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // AI Subtitle & API Keys
                    macCard(title: "AI Subtitle & API Key", icon: "sparkles") {
                        VStack(alignment: .leading, spacing: 18) {
                            Toggle(isOn: $settings.geminiTranslationEnabled) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Terjemahkan Subtitle dengan Gemini")
                                        .font(.system(size: 15, weight: .semibold))
                                    Text("Terjemahkan subtitle Inggris ke Bahasa Indonesia secara otomatis (60 baris/batch).")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(themeManager.current.accent)

                            Divider().opacity(0.15)

                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("API Key Gemini")
                                        .font(.system(size: 15, weight: .semibold))
                                    Spacer()
                                    Label(hasGeminiAPIKey ? "Tersimpan" : "Belum diatur",
                                          systemImage: hasGeminiAPIKey ? "checkmark.circle.fill" : "key")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(hasGeminiAPIKey ? .green : .secondary)
                                }
                                HStack(spacing: 10) {
                                    SecureField("Masukkan API key Gemini…", text: $geminiAPIKeyInput)
                                        .textFieldStyle(.plain)
                                        .font(.system(size: 14))
                                        .padding(11)
                                        .background(themeManager.current.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                                        .focused($focusedField, equals: .geminiAPIKey)
                                    Button("Simpan") { saveGeminiAPIKey() }
                                        .buttonStyle(.borderedProminent)
                                        .tint(themeManager.current.accent)
                                        .disabled(geminiAPIKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                    if hasGeminiAPIKey {
                                        Button("Hapus", role: .destructive) { deleteGeminiAPIKey() }
                                            .buttonStyle(.bordered)
                                    }
                                }
                                HStack(spacing: 16) {
                                    Link("Buat API key Gemini", destination: URL(string: "https://aistudio.google.com/apikey")!)
                                    Link("Lihat kuota & penggunaan", destination: URL(string: "https://aistudio.google.com/rate-limit?timeRange=last-28-days")!)
                                }
                                .font(.system(size: 13))
                            }

                            Divider().opacity(0.15)

                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("API Key OMDb (Rating IMDb Episode)")
                                        .font(.system(size: 15, weight: .semibold))
                                    Spacer()
                                    Label(hasOMDbAPIKey ? "Tersimpan" : "Belum diatur",
                                          systemImage: hasOMDbAPIKey ? "checkmark.circle.fill" : "key")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(hasOMDbAPIKey ? .green : .secondary)
                                }
                                HStack(spacing: 10) {
                                    SecureField("Masukkan API key OMDb…", text: $omdbAPIKeyInput)
                                        .textFieldStyle(.plain)
                                        .font(.system(size: 14))
                                        .padding(11)
                                        .background(themeManager.current.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                                        .focused($focusedField, equals: .omdbAPIKey)
                                    Button("Simpan") { saveOMDbAPIKey() }
                                        .buttonStyle(.borderedProminent)
                                        .tint(themeManager.current.accent)
                                        .disabled(omdbAPIKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                    if hasOMDbAPIKey {
                                        Button("Hapus", role: .destructive) { deleteOMDbAPIKey() }
                                            .buttonStyle(.bordered)
                                    }
                                }
                                Link("Buat API key OMDb", destination: URL(string: "https://www.omdbapi.com/apikey.aspx")!)
                                    .font(.system(size: 13))
                            }

                            Divider().opacity(0.15)

                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Model Gemini")
                                        .font(.system(size: 15, weight: .semibold))
                                    Spacer()
                                    Button("Reset ke Default") {
                                        settings.geminiModel = AppSettings.defaultGeminiModel
                                    }
                                    .font(.system(size: 13, weight: .semibold))
                                    .disabled(settings.geminiModel == AppSettings.defaultGeminiModel)
                                }
                                TextField("Nama model", text: $settings.geminiModel)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 14))
                                    .padding(11)
                                    .background(themeManager.current.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                                    .focused($focusedField, equals: .geminiModel)
                            }
                        }
                    }

                    // Konten & Tentang
                    macCard(title: "Konten & Tentang", icon: "info.circle.fill") {
                        VStack(alignment: .leading, spacing: 14) {
                            Toggle(isOn: $settings.safeMode) {
                                Text("Mode Aman (sembunyikan konten dewasa)")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            .tint(themeManager.current.accent)

                            Divider().opacity(0.15)

                            HStack {
                                Text("Kunci Dekripsi Stream")
                                    .font(.system(size: 14))
                                Spacer()
                                Text(keysConfigured ? "Terisi" : "Belum diisi")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(keysConfigured ? .green : .orange)
                            }

                            HStack {
                                Text("Versi Aplikasi")
                                    .font(.system(size: 14))
                                Spacer()
                                Text("1.2.5-beta.4 (Mac Desktop)")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.secondary)
                            }

                            HStack(spacing: 16) {
                                Link("Fork by aruldev9", destination: Self.forkSourceURL)
                                Link("Source Android (GitHub)", destination: Self.androidSourceURL)
                            }
                            .font(.system(size: 13, weight: .semibold))
                        }
                    }
                }
                .padding(.horizontal, 44)
                .padding(.bottom, 48)
                .frame(maxWidth: 960)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func macCard<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(title, systemImage: icon)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.primary)
            content()
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.current.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func macPillChoice(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? .white : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    active ? themeManager.current.accent : themeManager.current.background.opacity(0.6),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .stroke(active ? themeManager.current.accent : Color.primary.opacity(0.12), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
    #endif
}
