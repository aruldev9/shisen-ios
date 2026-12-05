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
/// Di Mac (Mac Catalyst) tampilannya desktop ala Netflix/Nuvio dengan
/// sidebar kustom tetap di kiri. Kode iOS tidak berubah.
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
        tabView
        #endif
    }

    private var tabView: some View {
        TabView {
            HomeView()
                .tabItem { Label("Beranda", systemImage: "house.fill") }
            ScheduleView()
                .tabItem { Label("Jadwal", systemImage: "calendar") }
            CatalogView()
                .tabItem { Label("Katalog", systemImage: "square.grid.2x2.fill") }
            HistoryView()
                .tabItem { Label("Riwayat", systemImage: "clock.fill") }
            SettingsView()
                .tabItem { Label("Pengaturan", systemImage: "gearshape.fill") }
        }
        .tint(themeManager.current.accent)
        .environmentObject(themeManager)
        .environmentObject(settings)
        .environmentObject(store)
    }

    #if targetEnvironment(macCatalyst)
    /// Jendela Mac dibuka selebar desktop, bukan selebar layar HP.
    private func applyMacWindowSize() {
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
            scene.sizeRestrictions?.minimumSize = CGSize(width: 1100, height: 740)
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

/// Shell desktop Mac ala Nuvio/Netflix: sidebar kiri tetap dengan branding,
/// tombol cari cepat, navigasi utama, dan area konten penuh di kanan.
private struct MacRootShell: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var selectedTab: MacNavTab = .home

    private let primaryTabs: [MacNavTab] = [.home, .schedule, .catalog, .favorites, .history]

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 224)
                .background(sidebarBackground)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 1)
                }

            ZStack {
                themeManager.current.background.ignoresSafeArea()
                switch selectedTab {
                case .home:
                    MacHomeView(onOpenSearch: { selectedTab = .search },
                                onOpenFavorites: { selectedTab = .favorites })
                case .search:
                    NavigationStack { SearchView() }
                case .schedule:
                    ScheduleView()
                case .catalog:
                    CatalogView()
                case .favorites:
                    FavoritesView()
                case .history:
                    HistoryView()
                case .settings:
                    SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(themeManager.current.background.ignoresSafeArea())
    }

    private var sidebarBackground: some View {
        Group {
            if themeManager.current.isDark {
                Color(red: 0.06, green: 0.06, blue: 0.09)
            } else {
                themeManager.current.surface
            }
        }
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Brand header
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(themeManager.current.accent)
                    .frame(width: 34, height: 34)
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                    }
                VStack(alignment: .leading, spacing: 1) {
                    Text("SHISEN")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                    Text("DESKTOP")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .tracking(1.5)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 12)

            // Quick Search pill
            Button {
                selectedTab = .search
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Cari Anime…")
                        .font(.system(size: 14, weight: .medium))
                    Spacer()
                }
                .foregroundStyle(selectedTab == .search ? .white : .secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    selectedTab == .search
                        ? themeManager.current.accent
                        : Color.primary.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 10)
                )
            }
            .buttonStyle(.plain)
            .keyboardShortcut("f", modifiers: .command)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            // Primary Navigation
            VStack(alignment: .leading, spacing: 4) {
                ForEach(primaryTabs) { tab in
                    sidebarButton(tab)
                }
            }
            .padding(.horizontal, 12)

            Spacer()

            Divider()
                .opacity(0.2)
                .padding(.horizontal, 16)

            // Settings at bottom
            sidebarButton(.settings)
                .padding(.horizontal, 12)
                .padding(.bottom, 18)
        }
    }

    private func sidebarButton(_ tab: MacNavTab) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 12) {
                Image(systemName: tab.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 22)
                Text(tab.rawValue)
                    .font(.system(size: 14, weight: isSelected ? .bold : .medium))
                Spacer()
            }
            .foregroundStyle(isSelected ? .white : .primary.opacity(0.82))
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(themeManager.current.accent)
                    } else {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.clear)
                    }
                }
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}
#endif
