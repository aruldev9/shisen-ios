// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/ui/home/MainActivity.java
//              (history + favorites sections; HistoryView/FavoritesActivity)

import SwiftUI

/// Watch history (continue watching). Mirrors the history list in MainActivity.
struct HistoryView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var store: ShisenStore

    @State private var selectedAnime: Anime?
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            ZStack {
                themeManager.current.background.ignoresSafeArea()
                VStack(spacing: 0) {
                let entries = store.historyList()
                if entries.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "clock")
                            .font(.system(size: 44))
                            .foregroundStyle(.secondary)
                        Text("Belum ada riwayat tontonan.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    #if targetEnvironment(macCatalyst)
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: 20)],
                                  spacing: 20) {
                            ForEach(entries, id: \.slug) { entry in
                                HStack(spacing: 16) {
                                    Button {
                                        var anime = Anime()
                                        anime.slug = entry.slug
                                        anime.title = entry.title
                                        anime.poster = entry.poster
                                        anime.lastPlayedEp = entry.lastEp
                                        anime.lastPlayedProgressMs = entry.progressMs
                                        selectedAnime = anime
                                    } label: {
                                        HStack(spacing: 16) {
                                            AsyncImage(url: URL(string: entry.poster)) { phase in
                                                switch phase {
                                                case .success(let image): image.resizable().scaledToFill()
                                                default:
                                                    RoundedRectangle(cornerRadius: 10)
                                                        .fill(themeManager.current.background)
                                                }
                                            }
                                            .frame(width: 92, height: 130)
                                            .clipped()
                                            .cornerRadius(10)
                                            VStack(alignment: .leading, spacing: 6) {
                                                Text(entry.title)
                                                    .font(.system(size: 18, weight: .bold))
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                                    .foregroundStyle(.primary)
                                                Text("Episode \(entry.lastEp)")
                                                    .font(.system(size: 15, weight: .semibold))
                                                    .foregroundStyle(themeManager.current.accent)
                                                if entry.durationMs > 0 {
                                                    ProgressView(value: Double(entry.progressMs),
                                                                 total: Double(entry.durationMs))
                                                        .tint(themeManager.current.accent)
                                                }
                                                Text(entry.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                                    .font(.system(size: 13))
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer(minLength: 0)
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        store.deleteHistory(slug: entry.slug)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 15))
                                            .foregroundStyle(.secondary)
                                            .padding(10)
                                            .background(Color.primary.opacity(0.06), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Hapus riwayat")
                                }
                                .padding(14)
                                .background(themeManager.current.surface, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14)
                                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                                )
                            }
                        }
                        .padding(.horizontal, 44)
                        .padding(.top, 76)
                        .padding(.bottom, 32)
                    }
                    #else
                    List {
                        ForEach(entries, id: \.slug) { entry in
                            Button {
                                var anime = Anime()
                                anime.slug = entry.slug
                                anime.title = entry.title
                                anime.poster = entry.poster
                                anime.lastPlayedEp = entry.lastEp
                                anime.lastPlayedProgressMs = entry.progressMs
                                selectedAnime = anime
                            } label: {
                                HStack(spacing: 12) {
                                    AsyncImage(url: URL(string: entry.poster)) { phase in
                                        switch phase {
                                        case .success(let image): image.resizable().scaledToFill()
                                        default:
                                            RoundedRectangle(cornerRadius: 6)
                                                .fill(themeManager.current.surface)
                                        }
                                    }
                                    .frame(width: 56, height: 80)
                                    .clipped()
                                    .cornerRadius(6)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(entry.title)
                                            .font(.system(size: 14, weight: .semibold))
                                            .lineLimit(2)
                                        Text("Episode \(entry.lastEp)")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                        if entry.durationMs > 0 {
                                            ProgressView(value: Double(entry.progressMs),
                                                         total: Double(entry.durationMs))
                                                .tint(themeManager.current.accent)
                                        }
                                        Text(entry.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(themeManager.current.background)
                            .swipeActions {
                                Button(role: .destructive) {
                                    store.deleteHistory(slug: entry.slug)
                                } label: { Label("Hapus", systemImage: "trash") }
                            }
                        }
                    }
                    .listStyle(.plain)
                    #endif
                }
            }
            }
            #if targetEnvironment(macCatalyst)
            .toolbar(.hidden, for: .navigationBar)
            #else
            .navigationTitle("Riwayat")
            .toolbar {
                if !store.historyList().isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Hapus Semua") { showClearConfirm = true }
                    }
                }
            }
            #endif
            .alert("Hapus semua riwayat?", isPresented: $showClearConfirm) {
                Button("Hapus", role: .destructive) { store.clearAllHistory() }
                Button("Batal", role: .cancel) {}
            }
            .navigationDestination(item: $selectedAnime) { anime in
                DetailView(anime: anime)
            }
        }
    }
}

/// Bookmarked anime. Mirrors the favorites section in MainActivity.
struct FavoritesView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var store: ShisenStore

    @State private var selectedAnime: Anime?

    var body: some View {
        NavigationStack {
            ZStack {
                themeManager.current.background.ignoresSafeArea()
                let entries = store.bookmarkList()
                if entries.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "heart")
                            .font(.system(size: 44))
                            .foregroundStyle(.secondary)
                        Text("Belum ada favorit. Ketuk ♥ di halaman detail anime.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        #if targetEnvironment(macCatalyst)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 24)],
                                  spacing: 28) {
                            ForEach(entries, id: \.slug) { entry in
                                Button {
                                    var anime = Anime()
                                    anime.slug = entry.slug
                                    anime.title = entry.title
                                    anime.poster = entry.poster
                                    selectedAnime = anime
                                } label: {
                                    AnimeCardView(anime: {
                                        var a = Anime()
                                        a.slug = entry.slug
                                        a.title = entry.title
                                        a.poster = entry.poster
                                        return a
                                    }(), width: 210)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 44)
                        .padding(.top, 76)
                        .padding(.bottom, 32)
                        #else
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12)],
                                  spacing: 16) {
                            ForEach(entries, id: \.slug) { entry in
                                Button {
                                    var anime = Anime()
                                    anime.slug = entry.slug
                                    anime.title = entry.title
                                    anime.poster = entry.poster
                                    selectedAnime = anime
                                } label: {
                                    AnimeCardView(anime: {
                                        var a = Anime()
                                        a.slug = entry.slug
                                        a.title = entry.title
                                        a.poster = entry.poster
                                        return a
                                    }())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                        #endif
                    }
                }
            }
            #if targetEnvironment(macCatalyst)
            .toolbar(.hidden, for: .navigationBar)
            #else
            .navigationTitle("Favorit")
            #endif
            .navigationDestination(item: $selectedAnime) { anime in
                DetailView(anime: anime)
            }
        }
    }
}
