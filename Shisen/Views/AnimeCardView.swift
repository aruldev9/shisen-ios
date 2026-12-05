// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/ui/adapter/AnimeAdapter.java
//              + PosterHorizontalAdapter.java

import SwiftUI

/// Poster card used across home, catalog, genre and search grids.
struct AnimeCardView: View {
    var anime: Anime
    var width: CGFloat = 110
    var titleOverride: String? = nil

    @EnvironmentObject private var themeManager: ThemeManager

    private var isLargeCard: Bool { width >= 150 }
    private var isDesktopHeroCard: Bool { width >= 200 }

    var body: some View {
        VStack(alignment: .leading, spacing: isLargeCard ? 8 : 4) {
            ZStack(alignment: .topTrailing) {
                AsyncImage(url: URL(string: anime.poster)) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        posterPlaceholder
                    case .empty:
                        posterPlaceholder.overlay { ProgressView().tint(.white) }
                    @unknown default:
                        posterPlaceholder
                    }
                }
                .frame(width: width, height: width * 1.42)
                .clipped()
                .cornerRadius(isLargeCard ? 14 : 10)
                if anime.score > 0 {
                    Text(String(format: "★ %.1f", anime.scoreOutOfTen))
                        .font(.system(size: isDesktopHeroCard ? 13 : (isLargeCard ? 11 : 10), weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, isLargeCard ? 8 : 6)
                        .padding(.vertical, isLargeCard ? 4 : 3)
                        .background(.black.opacity(0.74))
                        .cornerRadius(isLargeCard ? 8 : 6)
                        .padding(isLargeCard ? 10 : 6)
                }
                if anime.year > 0 {
                    Text(String(anime.year))
                        .font(.system(size: isDesktopHeroCard ? 13 : (isLargeCard ? 11 : 10), weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, isLargeCard ? 8 : 6)
                        .padding(.vertical, isLargeCard ? 4 : 3)
                        .background(.black.opacity(0.74), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(isLargeCard ? 10 : 6)
                }
            }
            Text(titleOverride ?? anime.displayTitle)
                .font(.system(size: isDesktopHeroCard ? 17 : (isLargeCard ? 14 : 12), weight: .semibold))
                .lineLimit(2)
                .foregroundStyle(.primary)
            if !anime.epsCounter.isEmpty {
                Text(anime.epsCounter)
                    .font(.system(size: isDesktopHeroCard ? 14 : (isLargeCard ? 12 : 10)))
                    .foregroundStyle(.secondary)
            } else if anime.episodesCount > 0 {
                Text("\(anime.episodesCount) Episode")
                    .font(.system(size: isDesktopHeroCard ? 14 : (isLargeCard ? 12 : 10)))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: width, alignment: .leading)
    }

    private var posterPlaceholder: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(themeManager.current.surface)
            .overlay {
                Image(systemName: "film")
                    .foregroundStyle(.secondary)
            }
    }
}

/// Horizontal scrolling poster row with a section header.
/// Mirrors the home feed lanes (PosterHorizontalAdapter).
struct AnimeLaneView: View {
    var title: String
    var subtitle: String? = nil
    var items: [Anime]
    var titleOverrides: [Int: String] = [:]
    var cardWidth: CGFloat = 110
    var onSelect: (Anime) -> Void

    private var isLarge: Bool { cardWidth >= 150 }

    var body: some View {
        VStack(alignment: .leading, spacing: isLarge ? 12 : 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: isLarge ? 21 : 17, weight: .bold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: isLarge ? 14 : 12))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: isLarge ? 16 : 12) {
                    ForEach(items) { anime in
                        Button { onSelect(anime) } label: {
                            AnimeCardView(anime: anime, width: cardWidth,
                                          titleOverride: titleOverrides[anime.id])
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}
