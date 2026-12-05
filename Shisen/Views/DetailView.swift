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
    @Environment(\.dismiss) private var dismiss

    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: ShisenStore

    @State private var episodes: [Episode] = []
    @State private var isLoadingEpisodes = false
    @State private var isLoadingEpisodeMetadata = false
    @State private var episodeMetadataError: String?
    @State private var loadedEpisodeMetadataKey: String?
    @State private var isLoadingEpisodeRatings = false
    @State private var episodeRatingError: String?
    @State private var loadedEpisodeRatingsKey: String?
    @State private var hasOMDbAPIKey = false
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
    @State private var translatedEpisodeSynopses: [String: String] = [:]
    @State private var isTranslatingEpisodeSynopses = false
    @State private var episodeSynopsisTranslationError: String?
    @State private var hdBannerURL: String?
    @State private var hdPosterURL: String?

    private var resolvedBannerURL: String {
        if !anime.banner.isEmpty { return anime.banner }
        return hdBannerURL ?? ""
    }

    private var resolvedPosterURL: String {
        if let hdPosterURL, !hdPosterURL.isEmpty { return hdPosterURL }
        return anime.poster
    }

    private let rangeSize = 100

    // Ukuran khusus Mac (Catalyst): kartu episode iPhone terlalu kecil di
    // jendela desktop. iOS memakai nilai aslinya.
    #if targetEnvironment(macCatalyst)
    private let horizontalPad: CGFloat = 44
    private let episodeThumbWidth: CGFloat = 260
    private let episodeThumbHeight: CGFloat = 146
    private let episodeTitleFontSize: CGFloat = 18
    private let episodeMetaFontSize: CGFloat = 14
    private let episodeBodyFontSize: CGFloat = 14
    private let episodeSectionTitleSize: CGFloat = 24
    private let episodeWatchedFontSize: CGFloat = 13
    private let episodeProgressWidth: CGFloat = 280
    #else
    private let horizontalPad: CGFloat = 16
    private let episodeThumbWidth: CGFloat = 112
    private let episodeThumbHeight: CGFloat = 124
    private let episodeTitleFontSize: CGFloat = 15
    private let episodeMetaFontSize: CGFloat = 12
    private let episodeBodyFontSize: CGFloat = 12
    private let episodeSectionTitleSize: CGFloat = 17
    private let episodeWatchedFontSize: CGFloat = 11
    private let episodeProgressWidth: CGFloat = 180
    #endif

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
                    .frame(width: detailContentWidth(for: geo.size.width), alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.bottom, 24)
                }
            }
        }
        #if targetEnvironment(macCatalyst)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            NotificationCenter.default.post(name: .macDetailOpened, object: nil)
            isBookmarked = store.isBookmarked(slug: anime.storageKey)
            refreshOMDbKeyStatus()
        }
        .onDisappear {
            NotificationCenter.default.post(name: .macDetailClosed, object: nil)
        }
        #else
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 36, height: 36)
                        .liquidGlassCircle()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Kembali")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    store.toggleBookmark(anime)
                    isBookmarked = store.isBookmarked(slug: anime.storageKey)
                } label: {
                    Image(systemName: isBookmarked ? "heart.fill" : "heart")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isBookmarked ? themeManager.current.accent : .primary)
                        .frame(width: 36, height: 36)
                        .liquidGlassCircle()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isBookmarked ? "Hapus dari favorit" : "Tambahkan ke favorit")
            }
        }
        .onAppear {
            NotificationCenter.default.post(name: .iosDetailOpened, object: nil)
            isBookmarked = store.isBookmarked(slug: anime.storageKey)
            refreshOMDbKeyStatus()
        }
        .onDisappear {
            NotificationCenter.default.post(name: .iosDetailClosed, object: nil)
        }
        #endif
        .task { await loadAll() }
        .task { await translateSynopsisIfNeeded() }
        .task(id: displayedEpisodeTitlesKey) {
            await translateDisplayedEpisodeTitles()
        }
        .task(id: displayedEpisodeSynopsesKey) {
            await translateDisplayedEpisodeSynopses()
        }
        .task(id: displayedEpisodeMetadataKey) {
            await loadDisplayedEpisodeMetadata()
        }
        .task(id: displayedEpisodeRatingsKey) {
            await loadDisplayedEpisodeRatings()
        }
        .navigationDestination(item: $selectedRelation) { anime in
            DetailView(anime: anime)
        }
        .fullScreenCover(item: $playerSelection) { selection in
            PlayerView(anime: anime, episodes: selection.episodes,
                       startIndex: selection.startIndex)
        }
    }

    /// Lebar konten detail: di Mac dibatasi supaya kartu episode tidak
    /// melebar ke seluruh jendela (lalu ditengahkan oleh frame di atas);
    /// di iPhone memakai lebar layar penuh.
    private func detailContentWidth(for available: CGFloat) -> CGFloat {
        return available
    }

    // MARK: - Sections

    private var synopsisSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(translatedSynopsis ?? HTMLHelper.cleanSynopsis(anime.synopsis))
                .font(.system(size: episodeBodyFontSize + 1))
                .lineSpacing(4)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                #if targetEnvironment(macCatalyst)
                .frame(maxWidth: 860, alignment: .leading)
                #else
                .frame(maxWidth: .infinity, alignment: .leading)
                #endif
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
        .padding(.horizontal, horizontalPad)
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
        #if targetEnvironment(macCatalyst)
        let hasWideBanner = !resolvedBannerURL.isEmpty
        return ZStack(alignment: .topLeading) {
            // Jika banner tersedia tampilkan tajam full-bleed; jika tidak ada,
            // pakai backdrop blur halus + poster HD tajam agar tidak pecah/buram.
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 520)
                .overlay {
                    AsyncImage(url: URL(string: hasWideBanner ? resolvedBannerURL : resolvedPosterURL)) { phase in
                        switch phase {
                        case .success(let image):
                            if !hasWideBanner {
                                image.resizable().scaledToFill().blur(radius: 26).scaleEffect(1.15)
                            } else {
                                image.resizable().scaledToFill()
                            }
                        default:
                            Rectangle().fill(themeManager.current.surface)
                        }
                    }
                }
                .clipped()

            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.92), location: 0),
                    .init(color: .black.opacity(0.55), location: 0.45),
                    .init(color: .clear, location: 0.85)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(maxWidth: .infinity)
            .frame(height: 520)

            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.25),
                    .init(color: themeManager.current.background.opacity(0.8), location: 0.8),
                    .init(color: themeManager.current.background, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(maxWidth: .infinity)
            .frame(height: 520)

            VStack(alignment: .leading, spacing: 0) {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.black.opacity(0.55), in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .padding(.top, 46)

                Spacer()

                HStack(alignment: .bottom, spacing: 28) {
                    if !hasWideBanner && !resolvedPosterURL.isEmpty {
                        AsyncImage(url: URL(string: resolvedPosterURL)) { phase in
                            switch phase {
                            case .success(let image): image.resizable().scaledToFill()
                            default: RoundedRectangle(cornerRadius: 14).fill(themeManager.current.surface)
                            }
                        }
                        .frame(width: 200, height: 285)
                        .clipped()
                        .cornerRadius(14)
                        .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        Text(anime.displayTitle)
                            .font(.system(size: 46, weight: .heavy))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .shadow(color: .black.opacity(0.55), radius: 10, y: 3)
                            .frame(maxWidth: 820, alignment: .leading)

                        if !anime.secondaryEnglishTitle.isEmpty {
                            Text(anime.secondaryEnglishTitle)
                                .font(.system(size: 16))
                                .foregroundStyle(.white.opacity(0.75))
                                .lineLimit(1)
                        }

                        HStack(spacing: 12) {
                            if anime.year > 0 {
                                Text("\(anime.season.capitalized) \(String(anime.year))")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            if anime.episodesCount > 0 {
                                Text("•  \(anime.episodesCount) Episode")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.9))
                            }
                            if !anime.format.isEmpty {
                                Text(anime.format)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 6))
                            }
                            if anime.score > 0 {
                                Label(String(format: "%.1f", anime.scoreOutOfTen),
                                      systemImage: "star.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.yellow)
                            }
                        }

                        if !anime.genres.isEmpty {
                            Text(anime.genres.prefix(4).joined(separator: " • "))
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.white.opacity(0.82))
                        }

                        HStack(spacing: 14) {
                            if !episodes.isEmpty {
                                Button {
                                    let resumeEp = max(1, anime.lastPlayedEp)
                                    let idx = episodes.firstIndex(where: { $0.number == resumeEp }) ?? 0
                                    let playerEpisodes = episodes.map { ep in
                                        var copy = ep
                                        if let translated = translatedEpisodeTitles[ep.id],
                                           !translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                            copy.title = translated
                                        }
                                        return copy
                                    }
                                    playerSelection = PlayerSelection(episodes: playerEpisodes, startIndex: idx)
                                } label: {
                                    Label(anime.lastPlayedEp > 0 ? "Lanjutkan Ep \(anime.lastPlayedEp)" : "Putar Episode 1",
                                          systemImage: "play.fill")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 36)
                                        .padding(.vertical, 15)
                                        .background(.white, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }

                            Button {
                                store.toggleBookmark(anime)
                                isBookmarked = store.isBookmarked(slug: anime.storageKey)
                            } label: {
                                Image(systemName: isBookmarked ? "heart.fill" : "heart")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(isBookmarked ? themeManager.current.accent : .white)
                                    .frame(width: 50, height: 50)
                                    .background(.white.opacity(0.2), in: Circle())
                                    .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(isBookmarked ? "Hapus dari Favorit" : "Tambah Favorit")
                        }
                        .padding(.top, 8)
                    }
                }
                .padding(.bottom, 32)
            }
            .padding(.horizontal, 44)
            .frame(height: 520)
        }
        .frame(maxWidth: .infinity)
        #else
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
        #endif
    }

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            #if targetEnvironment(macCatalyst)
            if let nextDate = anime.nextAiringDate, anime.nextAiringEpisode > 0 {
                Text("Episode \(anime.nextAiringEpisode) tayang \(nextDate.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(themeManager.current.accent)
            }
            #else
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
            if !episodes.isEmpty {
                Button {
                    let resumeEp = max(1, anime.lastPlayedEp)
                    let idx = episodes.firstIndex(where: { $0.number == resumeEp }) ?? 0
                    let playerEpisodes = episodes.map { ep in
                        var copy = ep
                        if let translated = translatedEpisodeTitles[ep.id],
                           !translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            copy.title = translated
                        }
                        return copy
                    }
                    playerSelection = PlayerSelection(episodes: playerEpisodes, startIndex: idx)
                } label: {
                    Label(anime.lastPlayedEp > 0 ? "Lanjutkan Ep \(anime.lastPlayedEp)" : "Putar Episode 1",
                          systemImage: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .liquidGlassCapsule(tint: themeManager.current.accent, borderOpacity: 0.45)
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, horizontalPad)
    }

    private func metaChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .liquidGlassCapsule(borderOpacity: 0.22)
    }

    private var genreChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(anime.genres, id: \.self) { genre in
                    Text(genre)
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .liquidGlassCapsule(borderOpacity: 0.22)
                }
            }
            .padding(.horizontal, horizontalPad)
        }
    }

    private var episodeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Episode")
                    .font(.system(size: episodeSectionTitleSize, weight: .bold))
                Spacer()
                if isLoadingEpisodes || isLoadingEpisodeMetadata || isLoadingEpisodeRatings
                    || isTranslatingEpisodeTitles || isTranslatingEpisodeSynopses {
                    ProgressView()
                }
            }
            .padding(.horizontal, horizontalPad)
            if let episodeError {
                Text(episodeError)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, horizontalPad)
            }
            if let episodeMetadataError {
                Text(episodeMetadataError)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, horizontalPad)
            }
            if let episodeRatingError {
                Text(episodeRatingError)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, horizontalPad)
            } else if !hasOMDbAPIKey,
                      displayedEpisodes.contains(where: { $0.seasonNumber > 0 }) {
                Text("Tambahkan API key OMDb di Pengaturan untuk melihat rating IMDb per episode.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, horizontalPad)
            }
            if isTranslatingEpisodeTitles {
                Text("Menerjemahkan judul episode ke Bahasa Indonesia…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }
            if isTranslatingEpisodeSynopses {
                Text("Menerjemahkan deskripsi episode ke Bahasa Indonesia…")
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
            if let episodeSynopsisTranslationError {
                Text(episodeSynopsisTranslationError)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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
            #if targetEnvironment(macCatalyst)
            LazyVStack(spacing: 12) {
                ForEach(displayedEpisodes) { episode in
                    episodeListRow(episode)
                }
            }
            .padding(.horizontal, 44)
            #else
            LazyVStack(spacing: 8) {
                ForEach(displayedEpisodes) { episode in
                    episodeListRow(episode)
                }
            }
            .padding(.horizontal, 16)
            #endif
        }
    }

    private func episodeListRow(_ episode: Episode) -> some View {
        let watched = store.isEpisodeWatched(slug: anime.storageKey, episode: episode.number)
        let progress = store.episodeProgress(slug: anime.storageKey, episode: episode.number)
        let originalTitle = episode.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackTitle = originalTitle.isEmpty ? "Episode \(episode.number)" : originalTitle
        let title = translatedEpisodeTitles[episode.id] ?? fallbackTitle
        let synopsis = translatedEpisodeSynopses[episode.id] ?? episode.synopsis
        let thumbnailURL = episode.thumbnailURL.isEmpty ? anime.poster : episode.thumbnailURL
        let seasonEpisodeLabel = episode.seasonNumber > 0
            ? "S\(episode.seasonNumber) E\(episode.number)" : "E\(episode.number)"
        return Button {
            if let idx = episodes.firstIndex(where: { $0.number == episode.number }) {
                // Teruskan judul Indonesia (hasil terjemahan Gemini) ke player,
                // supaya judul episode tampil di layar loading dan bar atas.
                // Episode yang belum sempat diterjemahkan memakai judul aslinya.
                let playerEpisodes = episodes.map { episode in
                    var copy = episode
                    if let translated = translatedEpisodeTitles[episode.id],
                       !translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        copy.title = translated
                    }
                    return copy
                }
                playerSelection = PlayerSelection(episodes: playerEpisodes, startIndex: idx)
            }
        } label: {
            HStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .frame(width: episodeThumbWidth)
                        .frame(minHeight: episodeThumbHeight, maxHeight: .infinity)
                        .overlay {
                            AsyncImage(url: URL(string: thumbnailURL)) { phase in
                                switch phase {
                                case .success(let image):
                                    image.resizable().scaledToFill()
                                case .failure:
                                    episodeThumbnailPlaceholder
                                case .empty:
                                    episodeThumbnailPlaceholder.overlay {
                                        ProgressView().tint(.white)
                                    }
                                @unknown default:
                                    episodeThumbnailPlaceholder
                                }
                            }
                        }
                        .clipped()

                    Text(seasonEpisodeLabel)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.78), in: Capsule())
                        .padding(7)

                    if watched {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 24))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .black.opacity(0.85))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                            .padding(6)
                    }
                }
                .frame(width: episodeThumbWidth)

                VStack(alignment: .leading, spacing: 6) {
                    Text("\(episode.number). \(title.isEmpty ? "Episode \(episode.number)" : title)")
                        .font(.system(size: episodeTitleFontSize, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let airDate = formattedEpisodeAirDate(episode.airDate) {
                        Text(airDate)
                            .font(.system(size: episodeMetaFontSize))
                            .foregroundStyle(.secondary)
                    }

                    if let rating = episode.imdbRating {
                        HStack(spacing: 4) {
                            Text("IMDb")
                                .font(.system(size: 10, weight: .heavy))
                            Text(String(format: "%.1f", rating))
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(.black)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.yellow, in: Capsule())
                    }

                    if !synopsis.isEmpty {
                        Text(synopsis)
                            .font(.system(size: episodeBodyFontSize))
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if watched {
                        Label("Sudah ditonton", systemImage: "checkmark.circle.fill")
                            .font(.system(size: episodeWatchedFontSize, weight: .medium))
                            .foregroundStyle(themeManager.current.accent)
                    } else if let progress, progress.durationMs > 0 {
                        ProgressView(value: Double(progress.progressMs),
                                     total: Double(progress.durationMs))
                            .tint(themeManager.current.accent)
                            .frame(maxWidth: episodeProgressWidth)
                    }
                }
                .padding(12)
            }
            .fixedSize(horizontal: false, vertical: true)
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

    private var episodeThumbnailPlaceholder: some View {
        ZStack {
            themeManager.current.surface
            Image(systemName: "film")
                .font(.system(size: 24))
                .foregroundStyle(.secondary)
        }
    }

    private func formattedEpisodeAirDate(_ value: String) -> String? {
        guard !value.isEmpty else { return nil }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: value) else { return value }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "id_ID")
        formatter.dateStyle = .medium
        return formatter.string(from: date)
    }

    private func relationSection(title: String, items: [Anime]) -> some View {
        #if targetEnvironment(macCatalyst)
        let cardW: CGFloat = 165
        #else
        let cardW: CGFloat = 110
        #endif
        return AnimeLaneView(title: title, items: items,
                             titleOverrides: translatedRelationTitles,
                             cardWidth: cardW) { anime in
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

    private var displayedEpisodeSynopsesKey: String {
        displayedEpisodes.map { "\($0.id):\($0.synopsis)" }.joined(separator: "|")
    }

    private var displayedEpisodeMetadataKey: String {
        guard let first = displayedEpisodes.first, let last = displayedEpisodes.last else {
            return ""
        }
        return "\(anime.id):\(anime.idMal):\(first.number)-\(last.number)"
    }

    private var displayedEpisodeRatingsKey: String {
        guard let first = displayedEpisodes.first,
              let last = displayedEpisodes.last,
              first.seasonNumber > 0 else {
            return ""
        }
        return "\(anime.id):\(first.seasonNumber):\(first.number)-\(last.number)"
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
            let translations = try await EnglishToIndonesianTranslator.translateAnyLanguageBatch(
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

    private func translateDisplayedEpisodeSynopses() async {
        let targets = displayedEpisodes.filter { $0.synopsis.count >= 20 }
        guard !targets.isEmpty else { return }
        isTranslatingEpisodeSynopses = true
        episodeSynopsisTranslationError = nil
        defer { isTranslatingEpisodeSynopses = false }

        do {
            let translations = try await EnglishToIndonesianTranslator.translateAnyLanguageBatch(
                targets.map(\.synopsis))
            try Task.checkCancellation()
            for (episode, translation) in zip(targets, translations) {
                if let translation, !translation.isEmpty {
                    translatedEpisodeSynopses[episode.id] = translation
                }
            }
        } catch is CancellationError {
            return
        } catch {
            episodeSynopsisTranslationError = "Deskripsi asli tetap ditampilkan karena terjemahan gagal."
        }
    }

    // MARK: - Loading (mirrors DetailActivity.loadAccurateEpisodes)

    private func loadAll() async {
        if anime.banner.isEmpty || hdPosterURL == nil {
            Task {
                let art = await KitsuClient.getHDArtwork(for: anime)
                if let banner = art.banner, !banner.isEmpty { hdBannerURL = banner }
                if let poster = art.poster, !poster.isEmpty { hdPosterURL = poster }
            }
        }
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

    private func loadDisplayedEpisodeMetadata() async {
        let key = displayedEpisodeMetadataKey
        guard !key.isEmpty, key != loadedEpisodeMetadataKey,
              let first = displayedEpisodes.first,
              let last = displayedEpisodes.last else { return }
        isLoadingEpisodeMetadata = true
        episodeMetadataError = nil
        defer { isLoadingEpisodeMetadata = false }

        do {
            // Tiap halaman Kitsu (20 episode) langsung diterapkan + still-nya
            // langsung diunduh ke cache, jadi baris episode sudah menampilkan
            // poster API saat di-scroll tanpa spinner per baris. Rating IMDb
            // ikut lebih cepat karena nomor season sudah diketahui dari
            // halaman pertama, bukan setelah semua halaman selesai.
            let metadata = try await KitsuClient.getEpisodeMetadata(
                anime: anime, episodeRange: first.number...last.number,
                onPage: { page in
                    self.applyEpisodeMetadata(page)
                    Task { await Self.prefetchThumbnails(page.values.map(\.thumbnailURL)) }
                })
            try Task.checkCancellation()
            applyEpisodeMetadata(metadata)
            loadedEpisodeMetadataKey = key
            if metadata.isEmpty {
                episodeMetadataError = "Info tambahan episode belum tersedia untuk anime ini."
            }
        } catch is CancellationError {
            return
        } catch {
            episodeMetadataError = "Info episode tambahan tidak tersedia saat ini."
        }
    }

    private func applyEpisodeMetadata(_ metadata: [Int: KitsuClient.EpisodeMetadata]) {
        episodes = episodes.map { episode in
            guard let details = metadata[episode.number] else { return episode }
            var enriched = episode
            if !details.title.isEmpty { enriched.title = details.title }
            enriched.thumbnailURL = details.thumbnailURL
            enriched.synopsis = details.synopsis
            enriched.airDate = details.airDate
            enriched.seasonNumber = details.seasonNumber
            return enriched
        }
    }

    /// Unduh still episode ke URLCache bersama sebelum barisnya muncul di
    /// layar. AsyncImage memakai URLSession.shared yang sama, jadi saat
    /// baris di-scroll gambarnya langsung tampil dari cache.
    private static func prefetchThumbnails(_ urls: [String]) async {
        let targets = Array(Set(urls.filter { !$0.isEmpty })).compactMap(URL.init(string:))
        guard !targets.isEmpty else { return }
        var start = targets.startIndex
        while start < targets.endIndex {
            if Task.isCancelled { return }
            let end = targets.index(start, offsetBy: 4, limitedBy: targets.endIndex) ?? targets.endIndex
            await withTaskGroup(of: Void.self) { group in
                for url in targets[start..<end] {
                    group.addTask { _ = try? await URLSession.shared.data(from: url) }
                }
            }
            start = end
        }
    }

    private func refreshOMDbKeyStatus() {
        do {
            hasOMDbAPIKey = try AppSettings.hasOMDbAPIKey()
        } catch {
            episodeRatingError = error.localizedDescription
        }
    }

    private func loadDisplayedEpisodeRatings() async {
        let key = displayedEpisodeRatingsKey
        guard !key.isEmpty, key != loadedEpisodeRatingsKey,
              let first = displayedEpisodes.first else { return }
        isLoadingEpisodeRatings = true
        episodeRatingError = nil
        defer { isLoadingEpisodeRatings = false }

        do {
            guard let apiKey = try AppSettings.omdbAPIKey(), !apiKey.isEmpty else {
                hasOMDbAPIKey = false
                loadedEpisodeRatingsKey = key
                return
            }
            hasOMDbAPIKey = true
            let ratings = try await OMDbClient.episodeRatings(
                anime: anime, season: first.seasonNumber, apiKey: apiKey)
            try Task.checkCancellation()
            episodes = episodes.map { episode in
                guard episode.seasonNumber == first.seasonNumber else { return episode }
                var updated = episode
                updated.imdbRating = ratings[episode.number]
                return updated
            }
            loadedEpisodeRatingsKey = key
        } catch {
            // Pembatalan tugas bukan error (URLSession juga bisa melempar
            // URLError(.cancelled)): jangan tampilkan "cancelled".
            if error is CancellationError
                || (error as? URLError)?.code == .cancelled { return }
            episodeRatingError = error.localizedDescription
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
        // Jangan timpa daftar episode yang sudah dimuat. Saat halaman ini
        // muncul lagi (pindah tab/menu lalu kembali, atau kembali dari
        // player), .task menjalankan loadAll ulang — menimpa episodes yang
        // sudah diperkaya metadata Kitsu + rating OMDb dengan daftar dasar
        // (poster anime, tanpa season, tanpa rating). Sementara itu kunci
        // "sudah dimuat" yang lama menghalangi pemuatan ulang, jadi detail
        // episode ke-reset sendiri ke poster default dan rating hilang.
        // Daftar baru tetap dimuat saat pertama dibuka (episodes kosong)
        // dan dicoba lagi kalau pemuatan pertama gagal.
        guard episodes.isEmpty else { return }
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
