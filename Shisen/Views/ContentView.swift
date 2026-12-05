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
/// Di Mac (Mac Catalyst) tampilannya desktop: tab yang sama dirender
/// sebagai sidebar (bukan bar bawah ala HP) dan jendela dibuka dengan
/// ukuran minimum desktop. Kode iOS tidak berubah.
struct ContentView: View {
    @StateObject private var themeManager = ThemeManager.shared
    @StateObject private var settings = AppSettings.shared
    @StateObject private var store = ShisenStore.shared

    var body: some View {
        #if targetEnvironment(macCatalyst)
        if #available(iOS 18, *) {
            tabView
                .tabViewStyle(.sidebarAdaptable)
                .onAppear(perform: applyMacWindowSize)
        } else {
            tabView
                .onAppear(perform: applyMacWindowSize)
        }
        #else
        tabView
        #endif
    }

    private var tabView: some View {
        TabView {
            #if targetEnvironment(macCatalyst)
            MacHomeView()
                .tabItem { Label("Beranda", systemImage: "house.fill") }
            #else
            HomeView()
                .tabItem { Label("Beranda", systemImage: "house.fill") }
            #endif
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
            scene.sizeRestrictions?.minimumSize = CGSize(width: 1020, height: 720)
        }
    }
    #endif
}
