// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/ui/schedule/ScheduleActivity.java
//              + data/service/AniListClient.java (schedule)

import SwiftUI

/// Weekly airing schedule. Mirrors ScheduleActivity: weekday picker and
/// grouped AniList airing entries. Indonesian day names.
struct ScheduleView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var settings: AppSettings

    private let days = ["Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu", "Minggu"]
    @State private var selectedDay = 0
    @State private var entries: [ScheduleEntry] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedAnime: Anime?

    var body: some View {
        NavigationStack {
            ZStack {
                themeManager.current.background.ignoresSafeArea()
                VStack(spacing: 0) {
                    #if targetEnvironment(macCatalyst)
                    let dayPickerSpacing: CGFloat = 10
                    #else
                    let dayPickerSpacing: CGFloat = 8
                    #endif
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: dayPickerSpacing) {
                            ForEach(days.indices, id: \.self) { idx in
                                Button {
                                    selectedDay = idx
                                    Task { await loadDay() }
                                } label: {
                                    #if targetEnvironment(macCatalyst)
                                    Text(days[idx])
                                        .font(.system(size: 15, weight: .semibold))
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 10)
                                        .background(selectedDay == idx
                                                    ? themeManager.current.accent
                                                    : themeManager.current.surface)
                                        .foregroundStyle(selectedDay == idx ? .white : .primary)
                                        .cornerRadius(12)
                                    #else
                                    Text(days[idx])
                                        .font(.system(size: 13, weight: .semibold))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(selectedDay == idx
                                                    ? themeManager.current.accent
                                                    : themeManager.current.surface)
                                        .foregroundStyle(selectedDay == idx ? .white : .primary)
                                        .cornerRadius(16)
                                    #endif
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        #if targetEnvironment(macCatalyst)
                        .padding(.horizontal, 32)
                        .padding(.vertical, 14)
                        #else
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        #endif
                    }
                    #if targetEnvironment(macCatalyst)
                    .frame(height: 68)
                    .padding(.top, 74)
                    #else
                    .frame(height: 56)
                    #endif
                    if isLoading {
                        ProgressView().padding(.top, 40)
                    } else if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .padding()
                    } else if entries.isEmpty {
                        Text("Tidak ada jadwal untuk hari ini.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.top, 40)
                    } else {
                        #if targetEnvironment(macCatalyst)
                        ScrollView {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: 3),
                                      spacing: 18) {
                                ForEach(entries) { entry in
                                    Button { selectedAnime = entry.anime } label: {
                                        HStack(alignment: .top, spacing: 16) {
                                            AsyncImage(url: URL(string: entry.anime.poster)) { phase in
                                                switch phase {
                                                case .success(let image): image.resizable().scaledToFill()
                                                default:
                                                    RoundedRectangle(cornerRadius: 10)
                                                        .fill(themeManager.current.background)
                                                }
                                            }
                                            .frame(width: 96, height: 138)
                                            .clipped()
                                            .cornerRadius(10)

                                            VStack(alignment: .leading, spacing: 6) {
                                                Text(entry.anime.displayTitle)
                                                    .font(.system(size: 17, weight: .bold))
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                                    .foregroundStyle(.primary)

                                                HStack(spacing: 8) {
                                                    Text("Episode \(entry.episode)")
                                                        .font(.system(size: 13, weight: .bold))
                                                        .foregroundStyle(themeManager.current.accent)
                                                    Text("• \(entry.airingTime)")
                                                        .font(.system(size: 13, weight: .medium))
                                                        .foregroundStyle(.secondary)
                                                }

                                                HStack(spacing: 8) {
                                                    if entry.anime.score > 0 {
                                                        Label(String(format: "%.1f", entry.anime.scoreOutOfTen),
                                                              systemImage: "star.fill")
                                                            .font(.system(size: 12, weight: .bold))
                                                            .foregroundStyle(.yellow)
                                                    }
                                                    if !entry.anime.format.isEmpty {
                                                        Text(entry.anime.format)
                                                            .font(.system(size: 11, weight: .semibold))
                                                            .foregroundStyle(.secondary)
                                                    }
                                                    if entry.anime.year > 0 {
                                                        Text(String(entry.anime.year))
                                                            .font(.system(size: 12))
                                                            .foregroundStyle(.secondary)
                                                    }
                                                }

                                                if !entry.anime.genres.isEmpty {
                                                    Text(entry.anime.genres.prefix(3).joined(separator: " • "))
                                                        .font(.system(size: 12))
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                }

                                                if !entry.anime.synopsis.isEmpty {
                                                    Text(HTMLHelper.cleanSynopsis(entry.anime.synopsis))
                                                        .font(.system(size: 12))
                                                        .foregroundStyle(.secondary.opacity(0.85))
                                                        .lineLimit(2)
                                                        .multilineTextAlignment(.leading)
                                                }
                                            }
                                            Spacer(minLength: 0)
                                        }
                                        .padding(14)
                                        .frame(maxWidth: .infinity, minHeight: 166, alignment: .topLeading)
                                        .background(themeManager.current.surface, in: RoundedRectangle(cornerRadius: 14))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14)
                                                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 44)
                            .padding(.vertical, 20)
                        }
                        #else
                        List {
                            ForEach(entries) { entry in
                                Button { selectedAnime = entry.anime } label: {
                                    HStack(spacing: 12) {
                                        AsyncImage(url: URL(string: entry.anime.poster)) { phase in
                                            switch phase {
                                            case .success(let image): image.resizable().scaledToFill()
                                            default:
                                                RoundedRectangle(cornerRadius: 6)
                                                    .fill(themeManager.current.surface)
                                            }
                                        }
                                        .frame(width: 48, height: 68)
                                        .clipped()
                                        .cornerRadius(6)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(entry.anime.displayTitle)
                                                .font(.system(size: 14, weight: .semibold))
                                                .lineLimit(2)
                                            Text("Episode \(entry.episode) • \(entry.airingTime)")
                                                .font(.system(size: 12))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .listRowBackground(themeManager.current.background)
                            }
                        }
                        .listStyle(.plain)
                        #endif
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            #if targetEnvironment(macCatalyst)
            .toolbar(.hidden, for: .navigationBar)
            #else
            .navigationTitle("Jadwal")
            #endif
            .navigationDestination(item: $selectedAnime) { anime in
                DetailView(anime: anime)
            }
            .task {
                // Default to today (Monday = 0 … Sunday = 6).
                let weekday = Calendar.current.component(.weekday, from: Date())
                selectedDay = (weekday + 5) % 7
                await loadDay()
            }
        }
    }

    private func loadDay() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            // One query for this exact day (WIB), sorted by air time.
            // The old code fetched the top-50 popular titles and grouped
            // them, with the weekday shifted by one day, so most days
            // showed a spinner and then an empty list.
            let items = try await AniListClient.getScheduleForDay(selectedDay)
            entries = settings.filterSafe(items).map {
                ScheduleEntry(anime: $0, episode: $0.nextAiringEpisode,
                              airingTime: $0.airingDay.isEmpty
                                ? ($0.nextAiringDate?.formatted(date: .omitted, time: .shortened) ?? "")
                                : $0.airingDay)
            }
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

struct ScheduleEntry: Identifiable {
    let anime: Anime
    let episode: Int
    let airingTime: String
    var id: Int { anime.id }
}
