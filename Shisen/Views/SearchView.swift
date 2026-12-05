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
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                    TextField("Cari anime…", text: $query)
                        #if targetEnvironment(macCatalyst)
                        .font(.system(size: 16))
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
                        .buttonStyle(.plain)
                    }
                }
                #if targetEnvironment(macCatalyst)
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .background(themeManager.current.surface)
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                )
                .frame(maxWidth: 720)
                .padding(.horizontal, 32)
                .padding(.top, 20)
                .padding(.bottom, 12)
                #else
                .padding(10)
                .background(themeManager.current.surface)
                .cornerRadius(12)
                .padding(16)
                #endif
                if isSearching {
                    ProgressView().padding(.top, 24)
                } else if results.isEmpty && !query.isEmpty {
                    Text("Tidak ada hasil untuk \"\(query)\".")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 24)
                } else {
                    ScrollView {
                        #if targetEnvironment(macCatalyst)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 175), spacing: 20)],
                                  spacing: 24) {
                            ForEach(results) { anime in
                                Button { selectedAnime = anime } label: {
                                    AnimeCardView(anime: anime, width: 175)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 32)
                        .padding(.vertical, 16)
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
        .navigationTitle("Cari")
        .navigationBarTitleDisplayMode(.inline)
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
