// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.

import SwiftUI
import SwiftData

/// App entry point. Mirrors Android's MainActivity as the launch activity,
/// with the shared SwiftData container (ShisenStore) and theme/settings
/// singletons wired as environment objects.
@main
struct ShisenApp: App {
    @StateObject private var themeManager = ThemeManager.shared
    @StateObject private var settings = AppSettings.shared
    @StateObject private var store = ShisenStore.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(themeManager)
                .environmentObject(settings)
                .environmentObject(store)
                .preferredColorScheme(themeManager.current.isDark ? .dark : .light)
        }
    }
}
