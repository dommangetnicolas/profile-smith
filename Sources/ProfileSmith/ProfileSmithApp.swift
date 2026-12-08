import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Show in the Dock and come to the front, even when run as a bare binary (`swift run`).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ProfileSmithApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = AppStore()

    var body: some Scene {
        Window("ProfileSmith", id: "main") {
            ContentView()
                .environmentObject(store)
        }
        .defaultSize(width: 1040, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .newItem) {
                Button("Choose Edge Data Folder…") { store.chooseUserDataFolder() }
                    .keyboardShortcut("o")
                Button("Use Default Edge Data Folder") { store.resetUserDataFolder() }
                Divider()
                Button("Reload Profiles") { store.reload() }
                    .keyboardShortcut("r")
            }
            CommandGroup(replacing: .help) {
                Link("ProfileSmith Website", destination: URL(string: "https://profile-smith.nicolas-dmg.fr")!)
                Link("Report an Issue", destination: URL(string: "https://github.com/dommangetnicolas/profile-smith/issues")!)
            }
        }
    }
}
