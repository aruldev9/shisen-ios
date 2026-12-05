// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.

import SwiftUI

#if targetEnvironment(macCatalyst)
import UIKit
#endif

/// Root tab navigation. Mirrors Android's MainActivity bottom menu:
/// Musim (Beranda) / Airing (Sedang Tayang) / Jadwal / Riwayat / Favorit /
/// Katalog / Genre / Settings — grouped into 5 tabs here.
///
/// Di Mac (Mac Catalyst) tampilannya desktop penuh ala Nuvio dengan
/// floating pill navigation bar di atas. Kode iOS tidak berubah.
struct ContentView: View {
    @StateObject private var themeManager = ThemeManager.shared
    @StateObject private var settings = AppSettings.shared
    @StateObject private var store = ShisenStore.shared

    var body: some View {
        #if targetEnvironment(macCatalyst)
        MacRootShell()
            .tint(themeManager.current.accent)
            .environmentObject(themeManager)
            .environmentObject(settings)
            .environmentObject(store)
            .onAppear(perform: applyMacWindowSize)
        #else
        IOSLiquidGlassShell()
            .tint(themeManager.current.accent)
            .environmentObject(themeManager)
            .environmentObject(settings)
            .environmentObject(store)
        #endif
    }

    #if targetEnvironment(macCatalyst)
    /// Jendela Mac dibuka selebar desktop, bukan selebar layar HP, dengan
    /// titlebar transparan penuh tanpa border abu-abu di atas (ala Nuvio).
    private func applyMacWindowSize() {
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
            scene.sizeRestrictions?.minimumSize = CGSize(width: 1180, height: 760)
            if let titlebar = scene.titlebar {
                titlebar.titleVisibility = .hidden
                titlebar.toolbar = nil
                titlebar.separatorStyle = .none
            }
        }
    }
    #endif
}

#if targetEnvironment(macCatalyst)
private enum MacNavTab: String, CaseIterable, Identifiable {
    case home = "Beranda"
    case search = "Cari"
    case schedule = "Jadwal"
    case catalog = "Katalog"
    case favorites = "Favorit"
    case history = "Riwayat"
    case settings = "Pengaturan"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .search: return "magnifyingglass"
        case .schedule: return "calendar"
        case .catalog: return "square.grid.2x2.fill"
        case .favorites: return "heart.fill"
        case .history: return "clock.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

/// Shell desktop Mac ala Nuvio: konten penuh layar dengan floating glass
/// pill navigation bar di bagian atas (tanpa sidebar samping yang memakan tempat).
private struct MacRootShell: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var selectedTab: MacNavTab = .home
    @State private var detailDepth = 0

    var body: some View {
        ZStack(alignment: .top) {
            themeManager.current.background.ignoresSafeArea()

            ZStack {
                MacHomeView(onOpenSearch: { selectedTab = .search },
                            onOpenFavorites: { selectedTab = .favorites })
                    .opacity(selectedTab == .home ? 1 : 0)
                    .allowsHitTesting(selectedTab == .home)

                NavigationStack { SearchView() }
                    .opacity(selectedTab == .search ? 1 : 0)
                    .allowsHitTesting(selectedTab == .search)

                ScheduleView()
                    .opacity(selectedTab == .schedule ? 1 : 0)
                    .allowsHitTesting(selectedTab == .schedule)

                CatalogView()
                    .opacity(selectedTab == .catalog ? 1 : 0)
                    .allowsHitTesting(selectedTab == .catalog)

                FavoritesView()
                    .opacity(selectedTab == .favorites ? 1 : 0)
                    .allowsHitTesting(selectedTab == .favorites)

                HistoryView()
                    .opacity(selectedTab == .history ? 1 : 0)
                    .allowsHitTesting(selectedTab == .history)

                SettingsView()
                    .opacity(selectedTab == .settings ? 1 : 0)
                    .allowsHitTesting(selectedTab == .settings)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if detailDepth == 0 {
                floatingTopNav
                    .padding(.top, 20)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(themeManager.current.background.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: .macDetailOpened)) { _ in
            detailDepth += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: .macDetailClosed)) { _ in
            detailDepth = max(0, detailDepth - 1)
        }
    }

    private var floatingTopNav: some View {
        HStack(spacing: 6) {
            ForEach(MacNavTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    selectedTab = tab
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 16, weight: .semibold))
                        if isSelected {
                            Text(tab.rawValue)
                                .font(.system(size: 15, weight: .bold))
                        }
                    }
                    .foregroundStyle(isSelected ? .black : .white.opacity(0.85))
                    .padding(.horizontal, isSelected ? 16 : 13)
                    .padding(.vertical, 10)
                    .background(
                        isSelected ? Color.white : Color.clear,
                        in: Capsule()
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(tab.rawValue)
            }
        }
        .padding(6)
        .background(.black.opacity(0.68), in: Capsule())
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .stroke(.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 16, y: 6)
    }
}

extension Notification.Name {
    static let macDetailOpened = Notification.Name("shisen.macDetailOpened")
    static let macDetailClosed = Notification.Name("shisen.macDetailClosed")
}
#endif

#if !targetEnvironment(macCatalyst)
private enum IOSTab: String, CaseIterable, Identifiable {
    case home = "Beranda"
    case schedule = "Jadwal"
    case catalog = "Katalog"
    case history = "Riwayat"
    case settings = "Pengaturan"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .schedule: return "calendar"
        case .catalog: return "square.grid.2x2.fill"
        case .history: return "clock.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

/// Navigasi utama iOS dengan floating Liquid Glass capsule navbar ala iOS 26.
private struct IOSLiquidGlassShell: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var selectedTab: IOSTab = .home
    @State private var detailDepth = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                HomeView()
                    .tag(IOSTab.home)
                    .toolbar(.hidden, for: .tabBar)
                    .contentMargins(.bottom, 82, for: .scrollContent)
                ScheduleView()
                    .tag(IOSTab.schedule)
                    .toolbar(.hidden, for: .tabBar)
                    .contentMargins(.bottom, 82, for: .scrollContent)
                CatalogView()
                    .tag(IOSTab.catalog)
                    .toolbar(.hidden, for: .tabBar)
                    .contentMargins(.bottom, 82, for: .scrollContent)
                HistoryView()
                    .tag(IOSTab.history)
                    .toolbar(.hidden, for: .tabBar)
                    .contentMargins(.bottom, 82, for: .scrollContent)
                SettingsView()
                    .tag(IOSTab.settings)
                    .toolbar(.hidden, for: .tabBar)
                    .contentMargins(.bottom, 82, for: .scrollContent)
            }

            if detailDepth == 0 {
                floatingLiquidGlassBar
                    .padding(.horizontal, 18)
                    .padding(.bottom, 2)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .iosDetailOpened)) { _ in
            withAnimation(.easeInOut(duration: 0.2)) { detailDepth += 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: .iosDetailClosed)) { _ in
            withAnimation(.easeInOut(duration: 0.2)) { detailDepth = max(0, detailDepth - 1) }
        }
    }

    private var floatingLiquidGlassBar: some View {
        HStack(spacing: 4) {
            ForEach(IOSTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 17, weight: .semibold))
                        Text(tab.rawValue)
                            .font(.system(size: 10, weight: isSelected ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? .white : .white.opacity(0.68))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(themeManager.current.accent.opacity(0.32))
                                .overlay(
                                    Capsule()
                                        .stroke(.white.opacity(0.35), lineWidth: 1)
                                )
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .liquidGlassCapsule(borderOpacity: 0.42)
    }
}

extension Notification.Name {
    static let iosDetailOpened = Notification.Name("shisen.iosDetailOpened")
    static let iosDetailClosed = Notification.Name("shisen.iosDetailClosed")
}
#endif
