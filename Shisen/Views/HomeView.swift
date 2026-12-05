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

#if targetEnvironment(macCatalyst)
/// Beranda Mac (Catalyst) ala Netflix/Nuvio: hero banner besar di atas +
/// baris poster besar dengan teks yang lebih besar. Hanya dipakai di Mac;
/// iOS tetap memakai HomeView di atas tanpa perubahan apa pun.
struct MacHomeView: View {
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

    /// Anime unggulan hero: trending pertama, kalau belum ada pakai
    /// musim yang sedang tayang.
    private var featured: Anime? { trending.first ?? nowAiring.first }

    var body: some View {
        NavigationStack {
            ZStack {
                themeManager.current.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        if let featured {
                            heroBanner(anime: featured)
                        }
                        if let errorMessage {
                            Label(errorMessage, systemImage: "exclamationmark.triangle")
                                .font(.system(size: 14))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 32)
                        }
                        if !store.historyList().isEmpty {
                            continueWatchingSection
                        }
                        if !trending.isEmpty {
                            macLane(title: "Trending", items: trending)
                        }
                        if !masihTayang.isEmpty {
                            macLane(title: "Sedang Tayang", items: masihTayang)
                        }
                        if !popular.isEmpty {
                            macLane(title: "Populer", items: popular)
                        }
                        if !nowAiring.isEmpty {
                            macLane(title: "Sekarang", subtitle: seasonSubtitle,
                                    items: nowAiring)
                        }
                        if isLoading && nowAiring.isEmpty && trending.isEmpty {
                            ProgressView("Memuat…")
                                .font(.system(size: 16))
                                .frame(maxWidth: .infinity)
                                .padding(.top, 40)
                        }
                    }
                    .padding(.bottom, 32)
                }
                .refreshable { await loadAll() }
            }
            .navigationTitle("Shisen")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSearch = true } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 16))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showFavorites = true } label: {
                        Image(systemName: "heart")
                            .font(.system(size: 16))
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

    // MARK: - Hero banner

    private func heroBanner(anime: Anime) -> some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: URL(string: anime.banner.isEmpty ? anime.poster : anime.banner)) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill()
                default: Rectangle().fill(themeManager.current.surface)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 440)
            .clipped()
            // Gradasi hitam (bukan warna tema) supaya teks putih selalu
            // terbaca di atas banner apa pun.
            LinearGradient(colors: [.clear, .black.opacity(0.35), .black.opacity(0.92)],
                           startPoint: .top, endPoint: .bottom)
                .frame(maxWidth: .infinity)
                .frame(height: 440)
            VStack(alignment: .leading, spacing: 12) {
                Text(anime.displayTitle)
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                HStack(spacing: 10) {
                    if anime.score > 0 {
                        Label(String(format: "%.1f / 10", anime.scoreOutOfTen),
                              systemImage: "star.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.yellow)
                    }
                    if anime.year > 0 {
                        Text(String(anime.year))
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    if !anime.format.isEmpty {
                        Text(anime.format)
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    if anime.episodesCount > 0 {
                        Text("\(anime.episodesCount) Episode")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                if !anime.genres.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(Array(anime.genres.prefix(5)), id: \.self) { genre in
                            Text(genre)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(.white.opacity(0.22), in: Capsule())
                        }
                    }
                }
                if !anime.synopsis.isEmpty {
                    Text(HTMLHelper.cleanSynopsis(anime.synopsis))
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(3)
                        .frame(maxWidth: 680, alignment: .leading)
                }
                HStack(spacing: 12) {
                    Button { selectedAnime = anime } label: {
                        Label("Putar", systemImage: "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 26)
                            .padding(.vertical, 12)
                            .background(.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Button { selectedAnime = anime } label: {
                        Label("Detail", systemImage: "info.circle")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 26)
                            .padding(.vertical, 12)
                            .background(.white.opacity(0.25), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 440)
    }

    // MARK: - Rows

    private func macLane(title: String, subtitle: String? = nil, items: [Anime]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 20, weight: .bold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 32)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(items) { anime in
                        Button { selectedAnime = anime } label: {
                            macPosterCard(anime)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 32)
            }
        }
    }

    private func macPosterCard(_ anime: Anime) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                AsyncImage(url: URL(string: anime.poster)) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        macPosterPlaceholder
                    case .empty:
                        macPosterPlaceholder.overlay { ProgressView().tint(.white) }
                    @unknown default:
                        macPosterPlaceholder
                    }
                }
                .frame(width: 180, height: 270)
                .clipped()
                .cornerRadius(12)
                if anime.score > 0 {
                    Text(String(format: "★ %.1f", anime.scoreOutOfTen))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.65))
                        .cornerRadius(8)
                        .padding(8)
                }
            }
            Text(anime.displayTitle)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(2)
                .foregroundStyle(.primary)
            if !anime.epsCounter.isEmpty {
                Text(anime.epsCounter)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else if anime.episodesCount > 0 {
                Text("\(anime.episodesCount) Episode")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 180, alignment: .leading)
    }

    private var macPosterPlaceholder: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(themeManager.current.surface)
            .overlay {
                Image(systemName: "film")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
            }
    }

    private var continueWatchingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Lanjutkan Menonton")
                .font(.system(size: 20, weight: .bold))
                .padding(.horizontal, 32)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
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
                            VStack(alignment: .leading, spacing: 6) {
                                AsyncImage(url: URL(string: entry.poster)) { phase in
                                    switch phase {
                                    case .success(let image): image.resizable().scaledToFill()
                                    default:
                                        RoundedRectangle(cornerRadius: 12)
                                            .fill(themeManager.current.surface)
                                    }
                                }
                                .frame(width: 300, height: 170)
                                .clipped()
                                .cornerRadius(12)
                                Text(entry.title)
                                    .font(.system(size: 15, weight: .semibold))
                                    .lineLimit(1)
                                Text("Episode \(entry.lastEp)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                if entry.durationMs > 0 {
                                    ProgressView(value: Double(entry.progressMs),
                                                 total: Double(entry.durationMs))
                                        .tint(themeManager.current.accent)
                                }
                            }
                            .frame(width: 300, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 32)
            }
        }
    }

    // MARK: - Loading (sama seperti HomeView)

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
#endif
