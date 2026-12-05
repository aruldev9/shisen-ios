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
/// Beranda Mac (Catalyst) ala Netflix/Nuvio: hero banner sinematik di atas +
/// baris poster besar dengan tipografi desktop. Hanya dipakai di Mac;
/// iOS tetap memakai HomeView di atas tanpa perubahan apa pun.
struct MacHomeView: View {
    var onOpenSearch: (() -> Void)? = nil
    var onOpenFavorites: (() -> Void)? = nil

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
                    VStack(alignment: .leading, spacing: 34) {
                        if let featured {
                            heroBanner(anime: featured)
                        } else {
                            macTopActionBar
                                .padding(.horizontal, 44)
                                .padding(.top, 24)
                        }
                        if let errorMessage {
                            Label(errorMessage, systemImage: "exclamationmark.triangle")
                                .font(.system(size: 14))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 44)
                        }
                        if !store.historyList().isEmpty {
                            continueWatchingSection
                        }
                        if !trending.isEmpty {
                            macLane(title: "Trending Sekarang", items: trending)
                        }
                        if !masihTayang.isEmpty {
                            macLane(title: "Sedang Tayang", items: masihTayang)
                        }
                        if !popular.isEmpty {
                            macLane(title: "Paling Populer", items: popular)
                        }
                        if !nowAiring.isEmpty {
                            macLane(title: "Musim Ini", subtitle: seasonSubtitle,
                                    items: nowAiring)
                        }
                        if isLoading && nowAiring.isEmpty && trending.isEmpty {
                            VStack(spacing: 12) {
                                ProgressView()
                                    .scaleEffect(1.2)
                                Text("Memuat katalog anime…")
                                    .font(.system(size: 15))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                        }
                    }
                    .padding(.bottom, 44)
                }
                .ignoresSafeArea(edges: .top)
                .refreshable { await loadAll() }
            }
            .toolbar(.hidden, for: .navigationBar)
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

    private var macTopActionBar: some View {
        HStack(spacing: 10) {
            Spacer()
            Button {
                if let onOpenSearch { onOpenSearch() } else { showSearch = true }
            } label: {
                Label("Cari", systemImage: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.45), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                if let onOpenFavorites { onOpenFavorites() } else { showFavorites = true }
            } label: {
                Image(systemName: "heart.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.black.opacity(0.45), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                Task { await loadAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.black.opacity(0.45), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Hero banner

    private func heroBanner(anime: Anime) -> some View {
        ZStack(alignment: .bottomLeading) {
            // Color.clear mengunci lebar agar gambar banner yang lebar tidak
            // mendorong ZStack keluar layar (yang membuat teks terpotong di kiri).
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 480)
                .overlay {
                    AsyncImage(url: URL(string: anime.banner.isEmpty ? anime.poster : anime.banner)) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            Rectangle().fill(themeManager.current.surface)
                        }
                    }
                }
                .clipped()

            // Gradasi kiri-ke-kanan agar teks Netflix-style tajam di sisi kiri
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.88), location: 0),
                    .init(color: .black.opacity(0.55), location: 0.45),
                    .init(color: .clear, location: 0.85)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(maxWidth: .infinity)
            .frame(height: 480)

            // Gradasi bawah menyatu mulus ke background tema
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.35),
                    .init(color: themeManager.current.background.opacity(0.75), location: 0.82),
                    .init(color: themeManager.current.background, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(maxWidth: .infinity)
            .frame(height: 480)

            VStack(alignment: .leading, spacing: 0) {
                macTopActionBar
                    .padding(.top, 22)
                Spacer()
                VStack(alignment: .leading, spacing: 14) {
                    Text(anime.displayTitle)
                        .font(.system(size: 42, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.5), radius: 8, y: 2)
                        .frame(maxWidth: 720, alignment: .leading)

                    HStack(spacing: 12) {
                        if anime.score > 0 {
                            Label(String(format: "%.1f / 10", anime.scoreOutOfTen),
                                  systemImage: "star.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.yellow)
                        }
                        if anime.year > 0 {
                            Text(String(anime.year))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        if !anime.format.isEmpty {
                            Text(anime.format)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 5))
                        }
                        if anime.episodesCount > 0 {
                            Text("\(anime.episodesCount) Episode")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }

                    if !anime.genres.isEmpty {
                        HStack(spacing: 8) {
                            ForEach(Array(anime.genres.prefix(5)), id: \.self) { genre in
                                Text(genre)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(.white.opacity(0.18), in: Capsule())
                            }
                        }
                    }

                    if !anime.synopsis.isEmpty {
                        Text(HTMLHelper.cleanSynopsis(anime.synopsis))
                            .font(.system(size: 15))
                            .lineSpacing(3)
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(3)
                            .frame(maxWidth: 640, alignment: .leading)
                    }

                    HStack(spacing: 14) {
                        Button { selectedAnime = anime } label: {
                            Label("Putar Sekarang", systemImage: "play.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 28)
                                .padding(.vertical, 13)
                                .background(.white, in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button { selectedAnime = anime } label: {
                            Label("Info Detail", systemImage: "info.circle")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 26)
                                .padding(.vertical, 13)
                                .background(.white.opacity(0.22), in: Capsule())
                                .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
                .padding(.bottom, 34)
            }
            .padding(.horizontal, 44)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 480)
    }

    // MARK: - Rows

    private func macLane(title: String, subtitle: String? = nil, items: [Anime]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title)
                    .font(.system(size: 22, weight: .bold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 44)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 18) {
                    ForEach(items) { anime in
                        Button { selectedAnime = anime } label: {
                            AnimeCardView(anime: anime, width: 185)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 44)
            }
        }
    }

    private var continueWatchingSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Lanjutkan Menonton")
                .font(.system(size: 22, weight: .bold))
                .padding(.horizontal, 44)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 18) {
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
                            VStack(alignment: .leading, spacing: 8) {
                                ZStack(alignment: .bottomLeading) {
                                    Color.clear
                                        .frame(width: 310, height: 175)
                                        .overlay {
                                            AsyncImage(url: URL(string: entry.poster)) { phase in
                                                switch phase {
                                                case .success(let image): image.resizable().scaledToFill()
                                                default:
                                                    RoundedRectangle(cornerRadius: 12)
                                                        .fill(themeManager.current.surface)
                                                }
                                            }
                                        }
                                        .clipped()
                                        .cornerRadius(12)

                                    LinearGradient(
                                        colors: [.clear, .black.opacity(0.75)],
                                        startPoint: .center,
                                        endPoint: .bottom
                                    )
                                    .frame(width: 310, height: 175)
                                    .cornerRadius(12)

                                    HStack {
                                        Text("Episode \(entry.lastEp)")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(.white)
                                        Spacer()
                                        Image(systemName: "play.circle.fill")
                                            .font(.system(size: 26))
                                            .foregroundStyle(.white)
                                    }
                                    .padding(12)
                                }
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(.white.opacity(0.1), lineWidth: 1)
                                )

                                if entry.durationMs > 0 {
                                    ProgressView(value: Double(entry.progressMs),
                                                 total: Double(entry.durationMs))
                                        .tint(themeManager.current.accent)
                                }
                                Text(entry.title)
                                    .font(.system(size: 15, weight: .semibold))
                                    .lineLimit(1)
                                    .foregroundStyle(.primary)
                            }
                            .frame(width: 310, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 44)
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
