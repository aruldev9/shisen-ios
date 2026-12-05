// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.

import SwiftUI
import SwiftData
import UIKit

@MainActor
final class ShisenAppDelegate: NSObject, UIApplicationDelegate {
    static var orientationMask: UIInterfaceOrientationMask = .portrait

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.orientationMask
    }
}

@MainActor
enum InterfaceOrientationManager {
    static func set(_ orientationMask: UIInterfaceOrientationMask) {
        ShisenAppDelegate.orientationMask = orientationMask
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }

        scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientationMask)) { error in
            NSLog("Could not update interface orientation: %@", error.localizedDescription)
        }
        scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
}

/// App entry point. Mirrors Android's MainActivity as the launch activity,
/// with the shared SwiftData container (ShisenStore) and theme/settings
/// singletons wired as environment objects.
@main
struct ShisenApp: App {
    @UIApplicationDelegateAdaptor(ShisenAppDelegate.self) private var appDelegate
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
        #if targetEnvironment(macCatalyst)
        .windowStyle(.hiddenTitleBar)
        #endif
    }
}
