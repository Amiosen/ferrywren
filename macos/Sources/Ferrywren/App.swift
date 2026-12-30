import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onQuit: (() -> Void)?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { onQuit?() }
}

@main
struct FerrywrenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = Store()

    var body: some Scene {
        Window("Ferrywren", id: "main") {
            MainView(store: store)
                .frame(minWidth: 820, minHeight: 660)
                .preferredColorScheme(.dark)
                .onAppear { delegate.onQuit = { MainActor.assumeIsolated { store.shutdown() } } }
        }
        .defaultSize(width: 940, height: 680)
        .windowStyle(.hiddenTitleBar)
        .commands { SettingsCommand() }

        Window("Settings", id: "prefs") {
            PrefsView(store: store)
                .frame(minWidth: 760, minHeight: 560)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 820, height: 620)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra {
            MenuView(store: store)
        } label: {
            Image(systemName: store.status == .on ? "bird.fill" : "bird")
        }
        .menuBarExtraStyle(.window)
    }
}

/// Puts the settings window under the app menu, on ⌘,.
struct SettingsCommand: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { openWindow(id: "prefs") }.keyboardShortcut(",")
        }
    }
}
