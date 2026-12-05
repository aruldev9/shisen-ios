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
                        if let featured = trending.first ?? nowAiring.first {
                            iosHeroCard(anime: featured)
                        }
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
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $selectedAnime) { anime in
                DetailView(anime: anime)
            }
            .navigationDestination(isPresented: $showSearch) { SearchView() }
            .navigationDestination(isPresented: $showFavorites) { FavoritesView() }
            .task { if nowAiring.isEmpty { await loadAll() } }
            .onReceive(heroTimer) { _ in
                guard heroItems.count > 1, selectedAnime == nil else { return }
                withAnimation(.easeInOut(duration: 0.45)) {
                    heroIndex = (heroIndex + 1) % heroItems.count
                }
            }
        }
    }

    private var seasonSubtitle: String {
        let pair = AniListClient.currentSeasonPair()
        return "\(pair.season.capitalized) \(pair.year)"
    }

    private func iosHeroCard(anime: Anime) -> some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .frame(height: 250)
                .overlay {
                    AsyncImage(url: URL(string: anime.banner.isEmpty ? anime.poster : anime.banner)) { phase in
                        switch phase {
                        case .success(let image): image.resizable().scaledToFill()
                        default: Rectangle().fill(themeManager.current.surface)
                        }
                    }
                }
                .clipped()
                .cornerRadius(22)

            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.15),
                    .init(color: .black.opacity(0.88), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 250)
            .cornerRadius(22)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Spacer()
                    Button { showSearch = true } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .liquidGlassCircle()
                    }
                    .buttonStyle(.plain)

                    Button { showFavorites = true } label: {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .liquidGlassCircle()
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Text(anime.displayTitle)
                    .font(.system(size: 21, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    if anime.score > 0 {
                        Label(String(format: "%.1f", anime.scoreOutOfTen), systemImage: "star.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.yellow)
                    }
                    if anime.year > 0 {
                        Text(String(anime.year))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    if !anime.format.isEmpty {
                        Text(anime.format)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .liquidGlassCapsule()
                    }
                }

                HStack(spacing: 10) {
                    Button { selectedAnime = anime } label: {
                        Label("Putar", systemImage: "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .liquidGlassCapsule(tint: themeManager.current.accent, borderOpacity: 0.45)
                    }
                    .buttonStyle(.plain)

                    Button { selectedAnime = anime } label: {
                        Label("Detail", systemImage: "info.circle")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .liquidGlassCapsule()
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
            .padding(18)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(.white.opacity(0.2), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
        .padding(.horizontal, 16)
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
/// Beranda Mac (Catalyst) ala Nuvio: hero banner sinematik full-bleed 600pt
/// dengan indikator carousel, kartu Lanjutkan Menonton 16:9 besar, dan
/// baris poster besar agar proporsional meski Catalyst memakai skala 77%.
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
    @State private var heroItems: [Anime] = []
    @State private var heroIndex = 0
    private let heroTimer = Timer.publish(every: 6.5, on: .main, in: .common).autoconnect()

    private var featured: Anime? {
        guard !heroItems.isEmpty else { return nil }
        return heroItems[min(heroIndex, heroItems.count - 1)]
    }

    var body: some View {
        NavigationStack {
            ZStack {
                themeManager.current.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 40) {
                        if let featured {
                            heroBanner(anime: featured)
                        } else {
                            Spacer().frame(height: 110)
                        }
                        if let errorMessage {
                            Label(errorMessage, systemImage: "exclamationmark.triangle")
                                .font(.system(size: 16))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 48)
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
                            VStack(spacing: 14) {
                                ProgressView()
                                    .scaleEffect(1.4)
                                Text("Memuat katalog anime…")
                                    .font(.system(size: 17))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 80)
                        }
                    }
                    .padding(.bottom, 56)
                }
                .ignoresSafeArea(edges: .top)
                .refreshable { await loadAll() }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $selectedAnime) { anime in
                DetailView(anime: anime)
            }
            .task { if nowAiring.isEmpty { await loadAll() } }
            .onReceive(heroTimer) { _ in
                guard heroItems.count > 1, selectedAnime == nil else { return }
                withAnimation(.easeInOut(duration: 0.45)) {
                    heroIndex = (heroIndex + 1) % heroItems.count
                }
            }
        }
    }

    private var seasonSubtitle: String {
        let pair = AniListClient.currentSeasonPair()
        return "\(pair.season.capitalized) \(pair.year)"
    }

    private func iosHeroCard(anime: Anime) -> some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .frame(height: 250)
                .overlay {
                    AsyncImage(url: URL(string: anime.banner.isEmpty ? anime.poster : anime.banner)) { phase in
                        switch phase {
                        case .success(let image): image.resizable().scaledToFill()
                        default: Rectangle().fill(themeManager.current.surface)
                        }
                    }
                }
                .clipped()
                .cornerRadius(22)

            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.15),
                    .init(color: .black.opacity(0.88), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 250)
            .cornerRadius(22)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Spacer()
                    Button { showSearch = true } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .liquidGlassCircle()
                    }
                    .buttonStyle(.plain)

                    Button { showFavorites = true } label: {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .liquidGlassCircle()
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Text(anime.displayTitle)
                    .font(.system(size: 21, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    if anime.score > 0 {
                        Label(String(format: "%.1f", anime.scoreOutOfTen), systemImage: "star.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.yellow)
                    }
                    if anime.year > 0 {
                        Text(String(anime.year))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    if !anime.format.isEmpty {
                        Text(anime.format)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .liquidGlassCapsule()
                    }
                }

                HStack(spacing: 10) {
                    Button { selectedAnime = anime } label: {
                        Label("Putar", systemImage: "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .liquidGlassCapsule(tint: themeManager.current.accent, borderOpacity: 0.45)
                    }
                    .buttonStyle(.plain)

                    Button { selectedAnime = anime } label: {
                        Label("Detail", systemImage: "info.circle")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .liquidGlassCapsule()
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
            .padding(18)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(.white.opacity(0.2), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
        .padding(.horizontal, 16)
    }

    // MARK: - Hero banner ala Nuvio

    private func heroBanner(anime: Anime) -> some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 600)
                .overlay {
                    AsyncImage(url: URL(string: anime.banner.isEmpty ? anime.poster : anime.banner)) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            Rectangle().fill(themeManager.current.surface)
                        }
                    }
                    .id(anime.id)
                }
                .clipped()

            // Gradasi kiri-ke-kanan agar teks tajam seperti Nuvio
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.92), location: 0),
                    .init(color: .black.opacity(0.58), location: 0.45),
                    .init(color: .clear, location: 0.85)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(maxWidth: .infinity)
            .frame(height: 600)

            // Gradasi bawah menyatu mulus ke background tema
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.35),
                    .init(color: themeManager.current.background.opacity(0.8), location: 0.82),
                    .init(color: themeManager.current.background, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(maxWidth: .infinity)
            .frame(height: 600)

            HStack(alignment: .bottom, spacing: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    Text(anime.displayTitle)
                        .font(.system(size: 52, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.55), radius: 10, y: 3)
                        .frame(maxWidth: 780, alignment: .leading)

                    HStack(spacing: 12) {
                        if !anime.format.isEmpty {
                            Text(anime.format)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                        }
                        if !anime.genres.isEmpty {
                            Text("•  \(anime.genres.prefix(2).joined(separator: ", "))")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.white.opacity(0.88))
                        }
                        if anime.year > 0 {
                            Text("•  \(String(anime.year))")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.white.opacity(0.88))
                        }
                    }

                    HStack(spacing: 10) {
                        if anime.episodesCount > 0 {
                            Text("\(anime.episodesCount) EPISODE")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.25), lineWidth: 1))
                        }
                        if anime.score > 0 {
                            Label(String(format: "%.1f", anime.scoreOutOfTen),
                                  systemImage: "star.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.yellow)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }

                    if !anime.synopsis.isEmpty {
                        Text(HTMLHelper.cleanSynopsis(anime.synopsis))
                            .font(.system(size: 18))
                            .lineSpacing(4)
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(3)
                            .frame(maxWidth: 680, alignment: .leading)
                    }

                    HStack(spacing: 14) {
                        Button { selectedAnime = anime } label: {
                            Label("Lihat Detail", systemImage: "play.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 34)
                                .padding(.vertical, 15)
                                .background(.white, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 6)
                }

                Spacer()

                // Indikator carousel ala Nuvio di kanan bawah
                if heroItems.count > 1 {
                    HStack(spacing: 8) {
                        ForEach(heroItems.indices, id: \.self) { idx in
                            Button {
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    heroIndex = idx
                                }
                            } label: {
                                Capsule()
                                    .fill(idx == heroIndex ? Color.white : Color.white.opacity(0.38))
                                    .frame(width: idx == heroIndex ? 28 : 8, height: 8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 10)
                }
            }
            .padding(.horizontal, 48)
            .padding(.top, 110)
            .padding(.bottom, 42)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 600)
    }

    // MARK: - Rows

    private func macLane(title: String, subtitle: String? = nil, items: [Anime]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title)
                    .font(.system(size: 26, weight: .bold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 48)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 22) {
                    ForEach(items) { anime in
                        Button { selectedAnime = anime } label: {
                            AnimeCardView(anime: anime, width: 215)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 48)
            }
        }
    }

    private var continueWatchingSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Lanjutkan Menonton")
                .font(.system(size: 26, weight: .bold))
                .padding(.horizontal, 48)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 20) {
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
                            VStack(alignment: .leading, spacing: 10) {
                                ZStack(alignment: .bottomLeading) {
                                    AsyncImage(url: URL(string: entry.poster)) { phase in
                                        switch phase {
                                        case .success(let image): image.resizable().scaledToFill()
                                        default:
                                            RoundedRectangle(cornerRadius: 14)
                                                .fill(themeManager.current.surface)
                                        }
                                    }
                                    .frame(width: 370, height: 210)
                                    .clipped()
                                    .cornerRadius(14)

                                    LinearGradient(
                                        colors: [.clear, .black.opacity(0.82)],
                                        startPoint: .center,
                                        endPoint: .bottom
                                    )
                                    .frame(width: 370, height: 210)
                                    .cornerRadius(14)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Episode \(entry.lastEp)")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundStyle(.white.opacity(0.9))
                                        Text(entry.title)
                                            .font(.system(size: 18, weight: .bold))
                                            .lineLimit(1)
                                            .foregroundStyle(.white)
                                    }
                                    .padding(16)
                                }
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14)
                                        .stroke(.white.opacity(0.12), lineWidth: 1)
                                )

                                if entry.durationMs > 0 {
                                    ProgressView(value: Double(entry.progressMs),
                                                 total: Double(entry.durationMs))
                                        .tint(themeManager.current.accent)
                                }
                            }
                            .frame(width: 370, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 48)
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
            rebuildRandomHeroPool()
        } catch {
            if error is CancellationError
                || (error as? URLError)?.code == .cancelled { return }
            errorMessage = error.localizedDescription
        }
    }

    private func rebuildRandomHeroPool() {
        var seen = Set<Int>()
        let combined = (trending + popular + masihTayang).filter { seen.insert($0.id).inserted }
        let withBanner = combined.filter { !$0.banner.isEmpty }
        let pool = withBanner.isEmpty ? combined : withBanner
        heroItems = Array(pool.shuffled().prefix(7))
        heroIndex = 0
    }
}
#endif
