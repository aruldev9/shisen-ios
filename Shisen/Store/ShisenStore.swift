// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/db/MenatapDatabase.java
//
// Android tables mapped to SwiftData models:
//   history        -> HistoryEntry
//   bookmarks      -> FavoriteEntry
//   watch_progress -> WatchProgress
//   watched_eps    -> WatchedEpisode
//   cache_kv       -> CacheEntry (anime meta, episode lists, relations, TTL 6h)
//   anilist mapping -> IDMapping (slug -> anilistId / malId)
// The `downloads` table is not ported (episode download is not implemented
// in this iOS version; see README_IOS.md).

import Foundation
import SwiftData

@Model
final class HistoryEntry {
    @Attribute(.unique) var slug: String
    var title: String
    var poster: String
    var lastEp: Int
    var progressMs: Int64
    var durationMs: Int64
    var updatedAt: Date

    init(slug: String, title: String, poster: String, lastEp: Int,
         progressMs: Int64, durationMs: Int64, updatedAt: Date = Date()) {
        self.slug = slug
        self.title = title
        self.poster = poster
        self.lastEp = lastEp
        self.progressMs = progressMs
        self.durationMs = durationMs
        self.updatedAt = updatedAt
    }
}

@Model
final class FavoriteEntry {
    @Attribute(.unique) var slug: String
    /// Full Anime JSON snapshot (mirrors the Android bookmark row storing the Anime object).
    var animeJSON: String
    var addedAt: Date

    init(slug: String, animeJSON: String, addedAt: Date = Date()) {
        self.slug = slug
        self.animeJSON = animeJSON
        self.addedAt = addedAt
    }
}

@Model
final class WatchProgress {
    @Attribute(.unique) var key: String // "\(slug)#\(episode)"
    var slug: String
    var episode: Int
    var progressMs: Int64
    var durationMs: Int64
    var updatedAt: Date

    init(slug: String, episode: Int, progressMs: Int64, durationMs: Int64) {
        self.key = "\(slug)#\(episode)"
        self.slug = slug
        self.episode = episode
        self.progressMs = progressMs
        self.durationMs = durationMs
        self.updatedAt = Date()
    }
}

@Model
final class WatchedEpisode {
    @Attribute(.unique) var key: String // "\(slug)#\(episode)"
    var slug: String
    var episode: Int

    init(slug: String, episode: Int) {
        self.key = "\(slug)#\(episode)"
        self.slug = slug
        self.episode = episode
    }
}

@Model
final class IDMapping {
    @Attribute(.unique) var slug: String
    var anilistId: Int
    var malId: Int

    init(slug: String, anilistId: Int, malId: Int) {
        self.slug = slug
        self.anilistId = anilistId
        self.malId = malId
    }
}

@Model
final class CacheEntry {
    @Attribute(.unique) var key: String
    var value: String
    var expiresAt: Date

    init(key: String, value: String, expiresAt: Date) {
        self.key = key
        self.value = value
        self.expiresAt = expiresAt
    }
}

/// SwiftData store. Mirrors the public API of `MenatapDatabase.java`.
@MainActor
final class ShisenStore: ObservableObject {
    static let shared = ShisenStore()

    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() {
        do {
            // Riwayat & progres HANYA di perangkat ini: SwiftData lokal
            // tanpa CloudKit — tidak disinkronkan ke mana pun, jadi user
            // lain yang mengunduh aplikasi mendapat data kosong.
            let configuration = ModelConfiguration(isStoredInMemoryOnly: false)
            container = try ModelContainer(for: HistoryEntry.self, FavoriteEntry.self,
                                           WatchProgress.self, WatchedEpisode.self,
                                           IDMapping.self, CacheEntry.self,
                                           configurations: configuration)
            // Migrasi: hapus tanda tonton/progres lama yang tersimpan tanpa
            // identitas anime (slug kosong). Baris itu milik semua anime
            // sekaligus — sumber status "Sudah ditonton" yang salah.
            try? container.mainContext.delete(model: WatchedEpisode.self,
                                              where: #Predicate { $0.slug == "" })
            try? container.mainContext.delete(model: WatchProgress.self,
                                              where: #Predicate { $0.slug == "" })
            try? container.mainContext.save()
        } catch {
            fatalError("Gagal membuat SwiftData container: \(error)")
        }
    }

    private func save() { try? context.save() }

    // MARK: - History (mirrors saveHistory / getHistoryList / clearAllHistory)

    func saveHistory(anime: Anime, episode: Int, progressMs: Int64, durationMs: Int64) {
        let descriptor = FetchDescriptor<HistoryEntry>(predicate: #Predicate { $0.slug == anime.storageKey })
        if let existing = try? context.fetch(descriptor).first {
            existing.title = anime.displayTitle
            existing.poster = anime.poster
            existing.lastEp = episode
            existing.progressMs = progressMs
            existing.durationMs = durationMs
            existing.updatedAt = Date()
        } else {
            context.insert(HistoryEntry(slug: anime.storageKey, title: anime.displayTitle,
                                        poster: anime.poster, lastEp: episode,
                                        progressMs: progressMs, durationMs: durationMs))
        }
        save()
    }

    func historyList() -> [HistoryEntry] {
        let descriptor = FetchDescriptor<HistoryEntry>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    func clearAllHistory() {
        try? context.delete(model: HistoryEntry.self)
        try? context.delete(model: WatchProgress.self)
        try? context.delete(model: WatchedEpisode.self)
        save()
    }

    /// Delete one history entry (and its watch progress / watched flag).
    func deleteHistory(slug: String) {
        let descriptor = FetchDescriptor<HistoryEntry>(predicate: #Predicate { $0.slug == slug })
        if let existing = try? context.fetch(descriptor).first {
            context.delete(existing)
        }
        let progressDescriptor = FetchDescriptor<WatchProgress>(
            predicate: #Predicate { $0.slug == slug })
        for row in (try? context.fetch(progressDescriptor)) ?? [] { context.delete(row) }
        save()
    }

    // MARK: - Watch progress (mirrors saveWatchProgress / getEpisodeProgress)

    func saveWatchProgress(slug: String, episode: Int, progressMs: Int64, durationMs: Int64) {
        let key = "\(slug)#\(episode)"
        let descriptor = FetchDescriptor<WatchProgress>(predicate: #Predicate { $0.key == key })
        if let existing = try? context.fetch(descriptor).first {
            existing.progressMs = progressMs
            existing.durationMs = durationMs
            existing.updatedAt = Date()
        } else {
            context.insert(WatchProgress(slug: slug, episode: episode,
                                         progressMs: progressMs, durationMs: durationMs))
        }
        save()
    }

    func episodeProgress(slug: String, episode: Int) -> (progressMs: Int64, durationMs: Int64)? {
        let key = "\(slug)#\(episode)"
        let descriptor = FetchDescriptor<WatchProgress>(predicate: #Predicate { $0.key == key })
        guard let row = try? context.fetch(descriptor).first else { return nil }
        return (row.progressMs, row.durationMs)
    }

    func clearEpisodeProgress(slug: String, episode: Int) {
        let key = "\(slug)#\(episode)"
        let descriptor = FetchDescriptor<WatchProgress>(predicate: #Predicate { $0.key == key })
        if let row = try? context.fetch(descriptor).first { context.delete(row) }
        save()
    }

    /// Resume threshold: resume only when >10s watched and >60s remain.
    /// Mirrors `MenatapDatabase.PlaybackProgress.shouldResume()`.
    static func shouldResume(progressMs: Int64, durationMs: Int64) -> Bool {
        progressMs > 10_000 && durationMs - progressMs > 60_000
    }

    // MARK: - Watched episodes

    func markEpisodeWatched(slug: String, episode: Int) {
        let key = "\(slug)#\(episode)"
        let descriptor = FetchDescriptor<WatchedEpisode>(predicate: #Predicate { $0.key == key })
        if (try? context.fetch(descriptor).first) == nil {
            context.insert(WatchedEpisode(slug: slug, episode: episode))
            save()
        }
    }

    func isEpisodeWatched(slug: String, episode: Int) -> Bool {
        let key = "\(slug)#\(episode)"
        let descriptor = FetchDescriptor<WatchedEpisode>(predicate: #Predicate { $0.key == key })
        return (try? context.fetch(descriptor).first) != nil
    }

    func watchedEpisodeNumbers(slug: String) -> Set<Int> {
        let descriptor = FetchDescriptor<WatchedEpisode>(predicate: #Predicate { $0.slug == slug })
        return Set((try? context.fetch(descriptor))?.map { $0.episode } ?? [])
    }

    func lastWatchedEpisode(slug: String) -> Int {
        watchedEpisodeNumbers(slug: slug).max() ?? 0
    }

    // MARK: - Bookmarks / favorites

    func toggleBookmark(_ anime: Anime) {
        if isBookmarked(slug: anime.storageKey) {
            removeBookmark(slug: anime.storageKey)
        } else {
            addBookmark(anime)
        }
    }

    func addBookmark(_ anime: Anime) {
        guard let data = try? JSONEncoder().encode(anime),
              let json = String(data: data, encoding: .utf8) else { return }
        if isBookmarked(slug: anime.storageKey) { return }
        context.insert(FavoriteEntry(slug: anime.storageKey, animeJSON: json))
        save()
    }

    func removeBookmark(slug: String) {
        let descriptor = FetchDescriptor<FavoriteEntry>(predicate: #Predicate { $0.slug == slug })
        if let row = try? context.fetch(descriptor).first { context.delete(row) }
        save()
    }

    func isBookmarked(slug: String) -> Bool {
        let descriptor = FetchDescriptor<FavoriteEntry>(predicate: #Predicate { $0.slug == slug })
        return (try? context.fetch(descriptor).first) != nil
    }

    func bookmarkList() -> [Anime] {
        let descriptor = FetchDescriptor<FavoriteEntry>(sortBy: [SortDescriptor(\.addedAt, order: .reverse)])
        let rows = (try? context.fetch(descriptor)) ?? []
        return rows.compactMap { row in
            guard let data = row.animeJSON.data(using: .utf8) else { return nil }
            return try? JSONDecoder().decode(Anime.self, from: data)
        }
    }

    // MARK: - Cache (mirrors cache_kv, 6h TTL like FeedCache)

    func setCache(key: String, value: String, ttlSeconds: TimeInterval = 6 * 3600) {
        let descriptor = FetchDescriptor<CacheEntry>(predicate: #Predicate { $0.key == key })
        if let existing = try? context.fetch(descriptor).first {
            existing.value = value
            existing.expiresAt = Date().addingTimeInterval(ttlSeconds)
        } else {
            context.insert(CacheEntry(key: key, value: value,
                                      expiresAt: Date().addingTimeInterval(ttlSeconds)))
        }
        save()
    }

    func getCache(key: String) -> String? {
        let descriptor = FetchDescriptor<CacheEntry>(predicate: #Predicate { $0.key == key })
        guard let row = try? context.fetch(descriptor).first, row.expiresAt > Date() else { return nil }
        return row.value
    }

    // MARK: - AniList / MAL id mappings

    func saveAniListMapping(slug: String, anilistId: Int, malId: Int) {
        let descriptor = FetchDescriptor<IDMapping>(predicate: #Predicate { $0.slug == slug })
        if let existing = try? context.fetch(descriptor).first {
            existing.anilistId = anilistId
            existing.malId = malId
        } else {
            context.insert(IDMapping(slug: slug, anilistId: anilistId, malId: malId))
        }
        save()
    }

    func aniListId(for slug: String) -> Int {
        let descriptor = FetchDescriptor<IDMapping>(predicate: #Predicate { $0.slug == slug })
        return (try? context.fetch(descriptor).first)?.anilistId ?? 0
    }

    func malId(for slug: String) -> Int {
        let descriptor = FetchDescriptor<IDMapping>(predicate: #Predicate { $0.slug == slug })
        return (try? context.fetch(descriptor).first)?.malId ?? 0
    }
}
