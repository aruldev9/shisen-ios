// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/ui/catalog/CatalogActivity.java
//              + data/service/AniListClient.java (getCatalogCrossFiltered)

import SwiftUI

/// Browse catalog with cross filters (format / sort / year / season / status).
/// Mirrors CatalogActivity + `AniListClient.getCatalogCrossFiltered`.
struct CatalogView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var settings: AppSettings

    @State private var items: [Anime] = []
    @State private var page = 1
    @State private var hasNextPage = true
    @State private var isLoading = false
    @State private var errorMessage: String?

    @State private var format = "TV"
    @State private var sort = "POPULARITY_DESC"
    @State private var season = "ANY"
    @State private var status = "ANY"
    @State private var year = "ANY"
    @State private var selectedAnime: Anime?
    @State private var activeFilterPopover: String? = nil

    private let formats = ["TV", "TV_SHORT", "MOVIE", "SPECIAL", "OVA", "ONA", "MUSIC"]
    private let sorts = ["POPULARITY_DESC", "TRENDING_DESC", "SCORE_DESC",
                         "START_DATE_DESC", "FAVOURITES_DESC"]
    private let seasons = ["ANY", "WINTER", "SPRING", "SUMMER", "FALL"]
    private let statuses = ["ANY", "RELEASING", "FINISHED", "NOT_YET_RELEASED", "CANCELLED"]
    private var years: [String] {
        var list = ["ANY"]
        let current = Calendar.current.component(.year, from: Date())
        for y in (1960...current).reversed() { list.append(String(y)) }
        return list
    }

    var body: some View {
        NavigationStack {
            ZStack {
                themeManager.current.background.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 0) {
                    #if targetEnvironment(macCatalyst)
                    Text("Katalog")
                        .font(.system(size: 36, weight: .heavy))
                        .padding(.horizontal, 44)
                        .padding(.top, 76)
                        .padding(.bottom, 10)
                    filterBar
                    #else
                    filterBar
                    #endif
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .padding()
                    }
                    ScrollView {
                        #if targetEnvironment(macCatalyst)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 24)],
                                  spacing: 28) {
                            ForEach(items) { anime in
                                Button { selectedAnime = anime } label: {
                                    AnimeCardView(anime: anime, width: 210)
                                }
                                .buttonStyle(.plain)
                                .onAppear {
                                    if anime.id == items.last?.id, hasNextPage, !isLoading {
                                        Task { await loadMore() }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 44)
                        .padding(.vertical, 24)
                        if isLoading && !items.isEmpty {
                            ProgressView("Memuat lebih banyak…")
                                .frame(maxWidth: .infinity)
                                .padding(.bottom, 32)
                        }
                        #else
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12)],
                                  spacing: 16) {
                            ForEach(items) { anime in
                                Button { selectedAnime = anime } label: {
                                    AnimeCardView(anime: anime)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                        #endif
                        #if !targetEnvironment(macCatalyst)
                        if hasNextPage && !items.isEmpty {
                            Button {
                                Task { await loadMore() }
                            } label: {
                                if isLoading { ProgressView() } else { Text("Muat Lebih Banyak") }
                            }
                            .buttonStyle(.bordered)
                            .padding(.bottom, 24)
                        }
                        #endif
                        if isLoading && items.isEmpty {
                            ProgressView().padding(.top, 40)
                        }
                    }
                }
            }
            #if targetEnvironment(macCatalyst)
            .toolbar(.hidden, for: .navigationBar)
            #else
            .navigationTitle("Katalog")
            #endif
            .navigationDestination(item: $selectedAnime) { anime in
                DetailView(anime: anime)
            }
            .task { if items.isEmpty { await reload() } }
        }
    }

    // Human labels for the raw AniList enum values. The old code showed
    // the raw values in the pills and in the menus ("POPULARITY_DESC",
    // "TV_SHORT", "ANY", …) — Android maps them to readable names.
    private static func displayLabel(_ value: String) -> String {
        switch value {
        case "ANY": return "Semua"
        case "TV": return "TV"
        case "TV_SHORT": return "TV Pendek"
        case "MOVIE": return "Movie"
        case "SPECIAL": return "Spesial"
        case "OVA": return "OVA"
        case "ONA": return "ONA"
        case "MUSIC": return "Musik"
        case "POPULARITY_DESC": return "Paling Populer"
        case "TRENDING_DESC": return "Trending"
        case "SCORE_DESC": return "Skor Tertinggi"
        case "START_DATE_DESC": return "Rilis Terbaru"
        case "FAVOURITES_DESC": return "Paling Difavoritkan"
        case "WINTER": return "Musim Dingin"
        case "SPRING": return "Musim Semi"
        case "SUMMER": return "Musim Panas"
        case "FALL": return "Musim Gugur"
        case "RELEASING": return "Sedang Tayang"
        case "FINISHED": return "Selesai"
        case "NOT_YET_RELEASED": return "Belum Rilis"
        case "CANCELLED": return "Dibatalkan"
        default: return value
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterPicker("Format", selection: $format, options: formats)
                filterPicker("Urutkan", selection: $sort, options: sorts)
                filterPicker("Musim", selection: $season, options: seasons)
                filterPicker("Status", selection: $status, options: statuses)
                filterPicker("Tahun", selection: $year, options: years)
            }
            #if targetEnvironment(macCatalyst)
            .padding(.horizontal, 44)
            .padding(.vertical, 10)
            #else
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            #endif
        }
    }

    @ViewBuilder
    private func filterPicker(_ label: String, selection: Binding<String>,
                              options: [String]) -> some View {
        #if targetEnvironment(macCatalyst)
        let isOpen = Binding<Bool>(
            get: { activeFilterPopover == label },
            set: { activeFilterPopover = $0 ? label : nil }
        )
        let isCustom = selection.wrappedValue != "ANY" && !(label == "Format" && selection.wrappedValue == "TV") && !(label == "Urutkan" && selection.wrappedValue == "POPULARITY_DESC")
        Button {
            activeFilterPopover = label
        } label: {
            HStack(spacing: 8) {
                Text("\(label):")
                    .foregroundStyle(.secondary)
                Text(Self.displayLabel(selection.wrappedValue))
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                isCustom ? themeManager.current.accent.opacity(0.18) : themeManager.current.surface,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(isCustom ? themeManager.current.accent : Color.primary.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .popover(isPresented: isOpen) {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    Text(label)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.top, 6)
                    ForEach(options, id: \.self) { option in
                        Button {
                            selection.wrappedValue = option
                            activeFilterPopover = nil
                            Task { await reload() }
                        } label: {
                            HStack {
                                Text(Self.displayLabel(option))
                                Spacer()
                                if selection.wrappedValue == option {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(themeManager.current.accent)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }
            .frame(width: 210, height: min(360, CGFloat(options.count) * 38 + 44))
        }
        #else
        Menu {
            ForEach(options, id: \.self) { option in
                Button {
                    selection.wrappedValue = option
                    Task { await reload() }
                } label: {
                    Label(Self.displayLabel(option), systemImage:
                            selection.wrappedValue == option ? "checkmark" : "")
                }
            }
        } label: {
            Text("\(label): \(Self.displayLabel(selection.wrappedValue))")
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(themeManager.current.surface)
                .cornerRadius(14)
        }
        #endif
    }

    private func reload() async {
        page = 1
        hasNextPage = true
        items = []
        await loadPage()
    }

    private func loadMore() async {
        guard hasNextPage else { return }
        page += 1
        await loadPage()
    }

    private func loadPage() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await AniListClient.getCatalogCrossFiltered(
                format: format, sort: sort, year: year == "ANY" ? nil : year,
                season: season == "ANY" ? nil : season,
                status: status == "ANY" ? nil : status,
                page: page, perPage: 30)
            items.append(contentsOf: settings.filterSafe(result.items))
            hasNextPage = result.hasNextPage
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

// MARK: - Genre browser

/// Grid of all 82 genres; tapping one opens a filtered catalog.
struct GenreView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var settings: AppSettings

    @State private var items: [Anime] = []
    @State private var page = 1
    @State private var hasNextPage = true
    @State private var isLoading = false
    @State private var selectedGenre: String?
    @State private var selectedAnime: Anime?

    var body: some View {
        NavigationStack {
            ZStack {
                themeManager.current.background.ignoresSafeArea()
                if selectedGenre == nil {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)],
                                  spacing: 10) {
                            ForEach(Genre.all, id: \.self) { genre in
                                Button {
                                    selectedGenre = genre.title
                                    Task { await reload() }
                                } label: {
                                    Text(genre.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                        .background(themeManager.current.surface)
                                        .cornerRadius(10)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                    }
                    .navigationTitle("Genre")
                } else {
                    ScrollView {
                        #if targetEnvironment(macCatalyst)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 24)],
                                  spacing: 28) {
                            ForEach(items) { anime in
                                Button { selectedAnime = anime } label: {
                                    AnimeCardView(anime: anime, width: 210)
                                }
                                .buttonStyle(.plain)
                                .onAppear {
                                    if anime.id == items.last?.id, hasNextPage, !isLoading {
                                        Task { await loadMore() }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 44)
                        .padding(.vertical, 24)
                        if isLoading && !items.isEmpty {
                            ProgressView("Memuat lebih banyak…")
                                .frame(maxWidth: .infinity)
                                .padding(.bottom, 32)
                        }
                        #else
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12)],
                                  spacing: 16) {
                            ForEach(items) { anime in
                                Button { selectedAnime = anime } label: {
                                    AnimeCardView(anime: anime)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                        #endif
                        if hasNextPage && !items.isEmpty {
                            Button { Task { await loadMore() } } label: {
                                if isLoading { ProgressView() } else { Text("Muat Lebih Banyak") }
                            }
                            .buttonStyle(.bordered)
                            .padding(.bottom, 24)
                        }
                        if isLoading && items.isEmpty { ProgressView().padding(.top, 40) }
                    }
                    .navigationTitle(selectedGenre ?? "")
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Semua Genre") {
                                selectedGenre = nil
                                items = []
                            }
                        }
                    }
                }
            }
            .navigationDestination(item: $selectedAnime) { anime in
                DetailView(anime: anime)
            }
        }
    }

    private func reload() async {
        page = 1
        hasNextPage = true
        items = []
        await loadPage()
    }

    private func loadMore() async {
        guard hasNextPage else { return }
        page += 1
        await loadPage()
    }

    private func loadPage() async {
        guard let genre = selectedGenre else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await AniListClient.getCatalogCrossFiltered(
                format: nil, sort: "POPULARITY_DESC", genre: genre, page: page, perPage: 30)
            items.append(contentsOf: settings.filterSafe(result.items))
            hasNextPage = result.hasNextPage
        } catch {
            // Keep whatever loaded so far; silent on genre list errors.
        }
    }
}
