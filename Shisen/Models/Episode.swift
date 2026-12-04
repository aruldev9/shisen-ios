// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/data/model/Episode.java

import Foundation

/// One episode. Mirrors `Episode.java`.
struct Episode: Identifiable, Codable, Hashable {
    var id: String { "\(number)-\(epId)" }
    var number: Int
    var title: String
    var slug: String = ""
    /// Provider episode id (HiAnime numeric `data-id`, AniChan episode number, ...).
    var epId: String = ""
    /// Which provider supplied this episode ("hianime", "anichan", "otakudesu", ...).
    var provider: String = ""
    var url: String = ""
    var thumbnailURL: String = ""
    var synopsis: String = ""
    var airDate: String = ""
    var seasonNumber: Int = 0
    var imdbRating: Double?
    var isWatched: Bool = false
    var progressMs: Int64 = 0
    var durationMs: Int64 = 0

    init(number: Int) {
        self.number = number
        self.title = "Episode \(number)"
    }

    init(number: Int, title: String, slug: String) {
        self.number = number
        self.title = title
        self.slug = slug
    }
}
