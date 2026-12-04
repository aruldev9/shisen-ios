// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.

import SwiftUI

/// Root tab navigation. Mirrors Android's MainActivity bottom menu:
/// Musim (Beranda) / Airing (Sedang Tayang) / Jadwal / Riwayat / Favorit /
/// Katalog / Genre / Settings — grouped into 5 tabs here.
struct ContentView: View {
    @StateObject private var themeManager = ThemeManager.shared
    @StateObject private var settings = AppSettings.shared
    @StateObject private var store = ShisenStore.shared

    var body: some View {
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
}
