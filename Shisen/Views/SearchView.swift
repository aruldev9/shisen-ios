// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/ui/home/MainActivity.java
//              (search: AniList + HiAnime, merged, AniList first)

import SwiftUI

/// Search across AniList and HiAnime. Mirrors MainActivity's search flow.
struct SearchView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var settings: AppSettings

    @State private var query = ""
    @State private var results: [Anime] = []
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?
    @State private var selectedAnime: Anime?

    var body: some View {
        ZStack {
            themeManager.current.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                #if targetEnvironment(macCatalyst)
                Text("Pencarian")
                    .font(.system(size: 36, weight: .heavy))
                    .padding(.horizontal, 44)
                    .padding(.top, 76)
                    .padding(.bottom, 14)
                #endif
                #if targetEnvironment(macCatalyst)
                let searchFieldSpacing: CGFloat = 12
                #else
                let searchFieldSpacing: CGFloat = 8
                #endif
                HStack(spacing: searchFieldSpacing) {
                    Image(systemName: "magnifyingglass")
                        #if targetEnvironment(macCatalyst)
                        .font(.system(size: 18))
                        #endif
                        .foregroundStyle(.secondary)
                    TextField("Cari anime…", text: $query)
                        #if targetEnvironment(macCatalyst)
                        .textFieldStyle(.plain)
                        .font(.system(size: 18))
                        .focusEffectDisabled()
                        #endif
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: query) { _, newValue in
                            searchTask?.cancel()
                            searchTask = Task {
                                try? await Task.sleep(nanoseconds: 400_000_000)
                                guard !Task.isCancelled else { return }
                                await search(newValue)
                            }
                        }
                    if !query.isEmpty {
                        Button { query = ""; results = [] } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                #if targetEnvironment(macCatalyst)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .background(themeManager.current.surface)
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.primary.opacity(0.16), lineWidth: 1)
                )
                .padding(.horizontal, 44)
                .padding(.bottom, 20)
                #else
                .padding(10)
                .background(themeManager.current.surface)
                .cornerRadius(12)
                .padding(16)
                #endif
                if isSearching {
                    #if targetEnvironment(macCatalyst)
                    VStack(spacing: 12) {
                        ProgressView()
                            .scaleEffect(1.2)
                        Text("Mencari \"\(query)\"…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 48)
                    #else
                    ProgressView().padding(.top, 24)
                    #endif
                } else if results.isEmpty && !query.isEmpty {
                    #if targetEnvironment(macCatalyst)
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 36))
                            .foregroundStyle(.secondary)
                        Text("Tidak ada hasil untuk \"\(query)\".")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 48)
                    #else
                    Text("Tidak ada hasil untuk \"\(query)\".")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 24)
                    #endif
                } else if results.isEmpty && query.isEmpty {
                    #if targetEnvironment(macCatalyst)
                    VStack(spacing: 10) {
                        Image(systemName: "sparkles.tv")
                            .font(.system(size: 40))
                            .foregroundStyle(.secondary.opacity(0.7))
                        Text("Ketik judul anime yang ingin dicari")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                    #else
                    EmptyView()
                    #endif
                } else {
                    ScrollView {
                        #if targetEnvironment(macCatalyst)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 24)],
                                  spacing: 28) {
                            ForEach(results) { anime in
                                Button { selectedAnime = anime } label: {
                                    AnimeCardView(anime: anime, width: 210)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 44)
                        .padding(.vertical, 20)
                        #else
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12)],
                                  spacing: 16) {
                            ForEach(results) { anime in
                                Button { selectedAnime = anime } label: {
                                    AnimeCardView(anime: anime)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                        #endif
                    }
                }
                Spacer()
            }
        }
        #if targetEnvironment(macCatalyst)
        .toolbar(.hidden, for: .navigationBar)
        #else
        .navigationTitle("Cari")
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationDestination(item: $selectedAnime) { anime in
            DetailView(anime: anime)
        }
    }

    private func search(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            results = []
            return
        }
        isSearching = true
        defer { isSearching = false }
        var merged: [Anime] = []
        if let anilist = try? await AniListClient.searchAnime(trimmed) {
            merged.append(contentsOf: anilist)
        }
        if let hianime = try? await HiAnimeClient.searchAnime(trimmed) {
            for item in hianime where !merged.contains(where: { $0.displayTitle.lowercased() == item.displayTitle.lowercased() }) {
                merged.append(item)
            }
        }
        results = settings.filterSafe(merged)
    }
}
