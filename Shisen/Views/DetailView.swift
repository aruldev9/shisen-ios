// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/ui/detail/DetailActivity.java

import SwiftUI

private struct PlayerSelection: Identifiable {
    let id = UUID()
    let episodes: [Episode]
    let startIndex: Int
}

/// Anime detail: banner, metadata, synopsis, genres, bookmark, episode list
/// (with range tabs for long series), and franchise relations.
/// Mirrors `DetailActivity.java`.
struct DetailView: View {
    var anime: Anime

    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: ShisenStore

    @State private var episodes: [Episode] = []
    @State private var isLoadingEpisodes = false
    @State private var episodeError: String?
    @State private var selectedRange = 0
    @State private var seasons: [Anime] = []
    @State private var movies: [Anime] = []
    @State private var translatedRelationTitles: [Int: String] = [:]
    @State private var isTranslatingRelationTitles = false
    @State private var relationTitleTranslationError: String?
    @State private var playerSelection: PlayerSelection?
    @State private var isBookmarked = false
    @State private var selectedRelation: Anime?
    @State private var translatedSynopsis: String?
    @State private var isTranslatingSynopsis = false
    @State private var synopsisTranslationError: String?
    @State private var translatedEpisodeTitles: [String: String] = [:]
    @State private var isTranslatingEpisodeTitles = false
    @State private var episodeTitleTranslationError: String?

    private let rangeSize = 100

    var body: some View {
        ZStack {
            themeManager.current.background.ignoresSafeArea()
            // GeometryReader memberi lebar PASTI (= lebar layar) ke isi
            // halaman. Perbaikan v16 (.frame(maxWidth:.infinity) saja)
            // ternyata tidak cukup: begitu gambar banner / lane relasi
            // selesai dimuat, konten async itu tetap mendorong VStack
            // melebar — di HP user: awalnya rapi, lalu melebar. Dengan
            // lebar yang dikunci di sini, tidak ada anak yang bisa
            // melebar lagi; gambar yang lebih lebar terpotong rapi.
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        bannerSection
                        titleSection
                        if !anime.genres.isEmpty { genreChips }
                        if !anime.synopsis.isEmpty { synopsisSection }
                        episodeSection
                        if isTranslatingRelationTitles {
                            Label("Menerjemahkan judul seri terkait…", systemImage: "text.bubble")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 16)
                        }
                        if let relationTitleTranslationError {
                            Text(relationTitleTranslationError)
                                .font(.footnote)
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 16)
                        }
                        if !seasons.isEmpty {
                            relationSection(title: "Season & Series Terkait", items: seasons)
                        }
                        if !movies.isEmpty {
                            relationSection(title: "Movie Terkait", items: movies)
                        }
                    }
                    .frame(width: geo.size.width, alignment: .leading)
                    .padding(.bottom, 24)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    store.toggleBookmark(anime)
                    isBookmarked = store.isBookmarked(slug: anime.slug)
                } label: {
                    Image(systemName: isBookmarked ? "heart.fill" : "heart")
                        .foregroundStyle(isBookmarked ? themeManager.current.accent : .primary)
                }
            }
        }
        .task { await loadAll() }
        .task { await translateSynopsisIfNeeded() }
        .task(id: displayedEpisodeTitlesKey) {
            await translateDisplayedEpisodeTitles()
        }
        .onAppear { isBookmarked = store.isBookmarked(slug: anime.slug) }
        .navigationDestination(item: $selectedRelation) { anime in
            DetailView(anime: anime)
        }
        .fullScreenCover(item: $playerSelection) { selection in
            PlayerView(anime: anime, episodes: selection.episodes,
                       startIndex: selection.startIndex)
        }
    }

    // MARK: - Sections

    private var synopsisSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(translatedSynopsis ?? HTMLHelper.cleanSynopsis(anime.synopsis))
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if isTranslatingSynopsis {
                Label("Menerjemahkan sinopsis ke Bahasa Indonesia…", systemImage: "text.bubble")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let synopsisTranslationError {
                Text(synopsisTranslationError)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 16)
    }

    private func translateSynopsisIfNeeded() async {
        let synopsis = HTMLHelper.cleanSynopsis(anime.synopsis)
        guard EnglishToIndonesianTranslator.isEnglish(synopsis) else { return }
        isTranslatingSynopsis = true
        defer { isTranslatingSynopsis = false }
        do {
            let translation = try await EnglishToIndonesianTranslator.translateEnglish(synopsis)
            try Task.checkCancellation()
            translatedSynopsis = translation
        } catch is CancellationError {
            return
        } catch {
            synopsisTranslationError = "Terjemahan gagal; sinopsis asli tetap ditampilkan."
        }
    }

    private var bannerSection: some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: URL(string: anime.banner.isEmpty ? anime.poster : anime.banner)) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill()
                default: Rectangle().fill(themeManager.current.surface)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 220)
            .clipped()
            LinearGradient(colors: [.clear, themeManager.current.background.opacity(0.9)],
                           startPoint: .top, endPoint: .bottom)
                .frame(maxWidth: .infinity)
                .frame(height: 220)
            HStack(alignment: .bottom, spacing: 12) {
                AsyncImage(url: URL(string: anime.poster)) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    default: RoundedRectangle(cornerRadius: 8).fill(themeManager.current.surface)
                    }
                }
                .frame(width: 90, height: 128)
                .clipped()
                .cornerRadius(8)
                VStack(alignment: .leading, spacing: 4) {
                    if anime.score > 0 {
                        Label(String(format: "%.1f / 10", anime.scoreOutOfTen),
                              systemImage: "star.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.yellow)
                    }
                    if anime.year > 0 {
                        Text("\(anime.season.capitalized) \(anime.year)")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.bottom, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
    }

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(anime.displayTitle)
                .font(.system(size: 20, weight: .bold))
            if !anime.secondaryEnglishTitle.isEmpty {
                Text(anime.secondaryEnglishTitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if !anime.format.isEmpty { metaChip(anime.format) }
                if !anime.status.isEmpty { metaChip(anime.status) }
                if anime.episodesCount > 0 { metaChip("\(anime.episodesCount) Episode") }
                if !anime.studio.isEmpty { metaChip(anime.studio) }
            }
            if let nextDate = anime.nextAiringDate, anime.nextAiringEpisode > 0 {
                Text("Episode \(anime.nextAiringEpisode) tayang \(nextDate.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 12))
                    .foregroundStyle(themeManager.current.accent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
    }

    private func metaChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(themeManager.current.surface)
            .cornerRadius(6)
    }

    private var genreChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(anime.genres, id: \.self) { genre in
                    Text(genre)
                        .font(.system(size: 12))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(themeManager.current.surface)
                        .cornerRadius(14)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var episodeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Episode")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                if isLoadingEpisodes || isTranslatingEpisodeTitles { ProgressView() }
            }
            .padding(.horizontal, 16)
            if let episodeError {
                Text(episodeError)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 16)
            }
            if isTranslatingEpisodeTitles {
                Text("Menerjemahkan judul episode ke Bahasa Indonesia…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }
            if let episodeTitleTranslationError {
                Text(episodeTitleTranslationError)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 16)
            }
            if episodeRanges.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(episodeRanges.indices, id: \.self) { idx in
                            Button {
                                selectedRange = idx
                            } label: {
                                Text(episodeRanges[idx])
                                    .font(.system(size: 12, weight: .semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(selectedRange == idx
                                                ? themeManager.current.accent
                                                : themeManager.current.surface)
                                    .foregroundStyle(selectedRange == idx ? .white : .primary)
                                    .cornerRadius(14)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            LazyVStack(spacing: 8) {
                ForEach(displayedEpisodes) { episode in
                    episodeListRow(episode)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func episodeListRow(_ episode: Episode) -> some View {
        let watched = store.isEpisodeWatched(slug: anime.slug, episode: episode.number)
        let progress = store.episodeProgress(slug: anime.slug, episode: episode.number)
        let originalTitle = episode.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackTitle = originalTitle.isEmpty ? "Episode \(episode.number)" : originalTitle
        let title = translatedEpisodeTitles[episode.id] ?? fallbackTitle
        return Button {
            if let idx = episodes.firstIndex(where: { $0.number == episode.number }) {
                playerSelection = PlayerSelection(episodes: episodes, startIndex: idx)
            }
        } label: {
            HStack(spacing: 12) {
                Text("\(episode.number)")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(watched ? .white : themeManager.current.accent)
                    .frame(width: 44, height: 44)
                    .background(
                        watched ? themeManager.current.accent : themeManager.current.accent.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 5) {
                    Text(title.isEmpty ? "Episode \(episode.number)" : title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if watched {
                        Label("Sudah ditonton", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(themeManager.current.accent)
                    } else if let progress, progress.durationMs > 0 {
                        ProgressView(value: Double(progress.progressMs),
                                     total: Double(progress.durationMs))
                            .tint(themeManager.current.accent)
                            .frame(maxWidth: 180)
                    }
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(themeManager.current.surface)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(watched ? themeManager.current.accent.opacity(0.7) : .white.opacity(0.12),
                            lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Putar episode \(episode.number): \(title)")
    }

    private func relationSection(title: String, items: [Anime]) -> some View {
        AnimeLaneView(title: title, items: items, titleOverrides: translatedRelationTitles) { anime in
            selectedRelation = anime
        }
    }

    // MARK: - Episode ranges (mirrors DetailActivity.renderRangeTabs)

    private var episodeRanges: [String] {
        guard !episodes.isEmpty else { return [] }
        var ranges: [String] = []
        var start = episodes.first!.number
        while start <= episodes.last!.number {
            let end = min(start + rangeSize - 1, episodes.last!.number)
            ranges.append("\(start)-\(end)")
            start = end + 1
        }
        return ranges
    }

    private var displayedEpisodes: [Episode] {
        guard !episodes.isEmpty else { return [] }
        let start = episodes.first!.number + selectedRange * rangeSize
        let end = min(start + rangeSize - 1, episodes.last!.number)
        return episodes.filter { $0.number >= start && $0.number <= end }
    }

    private var displayedEpisodeTitlesKey: String {
        displayedEpisodes.map { "\($0.id):\($0.title)" }.joined(separator: "|")
    }

    private func translateDisplayedEpisodeTitles() async {
        episodeTitleTranslationError = nil
        let targets = displayedEpisodes.filter {
            let title = $0.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return !title.isEmpty && title != "Episode \($0.number)"
        }
        guard !targets.isEmpty else { return }
        isTranslatingEpisodeTitles = true
        defer { isTranslatingEpisodeTitles = false }

        do {
            let translations = try await EnglishToIndonesianTranslator.translateEnglishBatch(
                targets.map(\.title))
            try Task.checkCancellation()
            for (episode, translation) in zip(targets, translations) {
                if let translation, !translation.isEmpty {
                    translatedEpisodeTitles[episode.id] = translation
                }
            }
        } catch is CancellationError {
            return
        } catch {
            episodeTitleTranslationError = "Judul asli tetap ditampilkan karena terjemahan gagal."
        }
    }

    // MARK: - Loading (mirrors DetailActivity.loadAccurateEpisodes)

    private func loadAll() async {
        await loadEpisodes()
        if anime.id > 0 {
            if let relations = try? await AniListClient.getRelations(animeId: anime.id,
                                                                      searchTitle: anime.displayTitle) {
                seasons = settings.filterSafe(relations.seasons)
                movies = settings.filterSafe(relations.movies)
                await translateRelationTitles(in: seasons + movies)
            }
        }
    }

    private func translateRelationTitles(in items: [Anime]) async {
        guard !items.isEmpty else { return }
        isTranslatingRelationTitles = true
        relationTitleTranslationError = nil
        defer { isTranslatingRelationTitles = false }

        do {
            let translations = try await EnglishToIndonesianTranslator.translateAnyLanguageBatch(
                items.map(\.titleForIndonesianTranslation))
            try Task.checkCancellation()
            for (item, translation) in zip(items, translations) {
                if let translation, !translation.isEmpty {
                    translatedRelationTitles[item.id] = translation
                }
            }
        } catch is CancellationError {
            return
        } catch {
            relationTitleTranslationError = "Judul asli tetap ditampilkan karena terjemahan gagal."
        }
    }

    private func loadEpisodes() async {
        isLoadingEpisodes = true
        episodeError = nil
        defer { isLoadingEpisodes = false }

        // Tier 1: HiAnime by title search.
        let primaryQuery = (!anime.title.isEmpty && anime.title.lowercased() != "null")
            ? anime.title : anime.romajiTitle
        if let results = try? await HiAnimeClient.searchAnime(primaryQuery),
           let slug = TitleMatcher.pickBestSlug(candidates: results, anime: anime,
                                                target: primaryQuery, alt: anime.romajiTitle),
           let eps = try? await HiAnimeClient.getEpisodes(slug: slug), !eps.isEmpty {
            episodes = eps
            return
        }
        // Tier 2: AniChan by AniList id.
        let anilistId = anime.anilistId > 0 ? anime.anilistId : anime.id
        if anilistId > 0, let eps = try? await AniChanClient.getEpisodes(anilistId: anilistId), !eps.isEmpty {
            episodes = eps
            return
        }
        // Tier 3: Otakudesu by title search.
        if let results = try? await OtakudesuScraper.searchAnime(primaryQuery),
           let slug = TitleMatcher.pickBestSlug(candidates: results, anime: anime,
                                                target: primaryQuery, alt: anime.romajiTitle),
           let eps = try? await OtakudesuScraper.getEpisodes(slug: slug), !eps.isEmpty {
            episodes = eps
            return
        }
        episodeError = "Daftar episode tidak ditemukan di semua sumber."
    }
}
