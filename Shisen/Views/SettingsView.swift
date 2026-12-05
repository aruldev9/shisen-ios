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
            ZStack {
                themeManager.current.background.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 0) {
                    Text("Pengaturan")
                        .font(.system(size: 36, weight: .heavy))
                        .padding(.horizontal, 44)
                        .padding(.top, 76)
                        .padding(.bottom, 8)
                        .frame(maxWidth: 980, alignment: .leading)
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
                    .formStyle(.grouped)
                    .scrollContentBackground(.hidden)
                    .font(.system(size: 16))
                    .controlSize(.large)
                    .environment(\.defaultMinListRowHeight, 46)
                    .frame(maxWidth: 980)
                }
                .frame(maxWidth: .infinity)
            }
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
}
