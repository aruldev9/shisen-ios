// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/ui/home/MainActivity.java

import SwiftUI

/// Home feed. Mirrors MainActivity's sections:
/// "Sekarang" (current season), "Sedang Tayang" (airing dual lane),
/// Trending, Populer, plus a continue-watching row from local history.
struct HomeView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: ShisenStore

    @State private var nowAiring: [Anime] = []
    @State private var masihTayang: [Anime] = []
    @State private var trending: [Anime] = []
    @State private var popular: [Anime] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedAnime: Anime?
    @State private var showSearch = false
    @State private var showFavorites = false

    var body: some View {
        NavigationStack {
            ZStack {
                themeManager.current.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if let errorMessage {
                            Label(errorMessage, systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 16)
                        }
                        if !store.historyList().isEmpty {
                            continueWatchingSection
                        }
                        if !nowAiring.isEmpty {
                            AnimeLaneView(title: "Sekarang",
                                          subtitle: seasonSubtitle,
                                          items: nowAiring) { selectedAnime = $0 }
                        }
                        if !masihTayang.isEmpty {
                            AnimeLaneView(title: "Sedang Tayang",
                                          items: masihTayang) { selectedAnime = $0 }
                        }
                        if !trending.isEmpty {
                            AnimeLaneView(title: "Trending", items: trending) { selectedAnime = $0 }
                        }
                        if !popular.isEmpty {
                            AnimeLaneView(title: "Populer", items: popular) { selectedAnime = $0 }
                        }
                        if isLoading && nowAiring.isEmpty {
                            ProgressView("Memuat…")
                                .frame(maxWidth: .infinity)
                                .padding(.top, 40)
                        }
                    }
                    .padding(.vertical, 12)
                }
                .refreshable { await loadAll() }
            }
            .navigationTitle("Shisen")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSearch = true } label: {
                        Image(systemName: "magnifyingglass")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showFavorites = true } label: {
                        Image(systemName: "heart")
                    }
                }
            }
            .navigationDestination(item: $selectedAnime) { anime in
                DetailView(anime: anime)
            }
            .navigationDestination(isPresented: $showSearch) { SearchView() }
            .navigationDestination(isPresented: $showFavorites) { FavoritesView() }
            .task { if nowAiring.isEmpty { await loadAll() } }
        }
    }

    private var seasonSubtitle: String {
        let pair = AniListClient.currentSeasonPair()
        return "\(pair.season.capitalized) \(pair.year)"
    }

    private var continueWatchingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Lanjutkan Menonton")
                .font(.system(size: 17, weight: .bold))
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(store.historyList(), id: \.slug) { entry in
                        Button {
                            var anime = Anime()
                            anime.slug = entry.slug
                            anime.title = entry.title
                            anime.poster = entry.poster
                            anime.lastPlayedEp = entry.lastEp
                            anime.lastPlayedProgressMs = entry.progressMs
                            selectedAnime = anime
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                AsyncImage(url: URL(string: entry.poster)) { phase in
                                    switch phase {
                                    case .success(let image): image.resizable().scaledToFill()
                                    default:
                                        RoundedRectangle(cornerRadius: 10)
                                            .fill(themeManager.current.surface)
                                    }
                                }
                                .frame(width: 150, height: 84)
                                .clipped()
                                .cornerRadius(10)
                                Text(entry.title)
                                    .font(.system(size: 12, weight: .semibold))
                                    .lineLimit(1)
                                Text("Episode \(entry.lastEp)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                if entry.durationMs > 0 {
                                    ProgressView(value: Double(entry.progressMs),
                                                 total: Double(entry.durationMs))
                                        .tint(themeManager.current.accent)
                                }
                            }
                            .frame(width: 150, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func loadAll() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        async let now = AniListClient.getCurrentSeasonAiring(page: 1, perPage: 24)
        async let airing = AniListClient.getMasihTayangDualLane(page: 1, perPage: 24)
        async let trend = AniListClient.getTrending(page: 1, perPage: 24)
        async let pop = AniListClient.getPopular(page: 1, perPage: 24)
        do {
            let (nowResult, airingResult, trendResult, popResult) =
                try await (now, airing, trend, pop)
            nowAiring = settings.filterSafe(nowResult.items)
            masihTayang = settings.filterSafe(airingResult.items)
            trending = settings.filterSafe(trendResult.items)
            popular = settings.filterSafe(popResult.items)
        } catch {
            // Pembatalan tugas (mis. pindah tab saat data masih dimuat)
            // bukan error: jangan tampilkan "cancelled" sebagai spanduk.
            // URLSession bisa melempar CancellationError ATAU
            // URLError(.cancelled) saat tugas dibatalkan — abaikan keduanya.
            if error is CancellationError
                || (error as? URLError)?.code == .cancelled { return }
            errorMessage = error.localizedDescription
        }
    }
}
