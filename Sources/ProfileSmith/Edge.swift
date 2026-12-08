import AppKit
import Foundation

/// Where Edge keeps its data, and whether it's running.
enum Edge {
    /// Edge channels on macOS: the User Data folder name and the app's bundle id.
    struct Channel: Hashable {
        var name: String
        var folderName: String
        var bundleIdentifier: String
    }

    static let channels: [Channel] = [
        Channel(name: "Microsoft Edge", folderName: "Microsoft Edge", bundleIdentifier: "com.microsoft.edgemac"),
        Channel(name: "Microsoft Edge Beta", folderName: "Microsoft Edge Beta", bundleIdentifier: "com.microsoft.edgemac.Beta"),
        Channel(name: "Microsoft Edge Dev", folderName: "Microsoft Edge Dev", bundleIdentifier: "com.microsoft.edgemac.Dev"),
        Channel(name: "Microsoft Edge Canary", folderName: "Microsoft Edge Canary", bundleIdentifier: "com.microsoft.edgemac.Canary"),
    ]

    static var applicationSupportURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
    }

    /// `~/Library/Application Support/Microsoft Edge`.
    static var defaultUserDataURL: URL {
        applicationSupportURL.appendingPathComponent(channels[0].folderName, isDirectory: true)
    }

    /// The stable channel's folder if it has a `Local State`, else the first other channel that does.
    static func locateUserData(in base: URL = applicationSupportURL) -> URL? {
        channels
            .map { base.appendingPathComponent($0.folderName, isDirectory: true) }
            .first(where: isUserDataDirectory)
    }

    static func isUserDataDirectory(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.appendingPathComponent(LocalState.fileName).path)
    }

    /// The channel whose User Data folder this is, matched by folder name (stable if unknown).
    static func channel(for userDataURL: URL) -> Channel {
        channels.first { $0.folderName == userDataURL.lastPathComponent } ?? channels[0]
    }

    // MARK: Running state

    /// Running Edge apps of the channel that owns `userDataURL`.
    static func runningApps(for userDataURL: URL) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: channel(for: userDataURL).bundleIdentifier)
            .filter { !$0.isTerminated }
    }

    /// Whether Edge holds this User Data folder: its app is running, or its
    /// `SingletonLock` points at a live process.
    static func isRunning(userDataURL: URL) -> Bool {
        !runningApps(for: userDataURL).isEmpty || singletonLockPID(userDataURL: userDataURL) != nil
    }

    /// Chromium's `SingletonLock` is a symlink to `hostname-pid`. Returns the pid
    /// when that process is alive (a stale lock after a crash returns nil).
    static func singletonLockPID(userDataURL: URL) -> pid_t? {
        let lock = userDataURL.appendingPathComponent("SingletonLock").path
        guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: lock),
              let dash = target.lastIndex(of: "-"),
              let pid = pid_t(target[target.index(after: dash)...]),
              pid > 0
        else { return nil }
        return kill(pid, 0) == 0 || errno == EPERM ? pid : nil
    }

    /// Asks Edge to quit (like ⌘Q) and waits up to `timeout` seconds for it to exit.
    @discardableResult
    static func quit(userDataURL: URL, timeout: TimeInterval = 15) async -> Bool {
        let apps = runningApps(for: userDataURL)
        for app in apps { app.terminate() }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !isRunning(userDataURL: userDataURL) { return true }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        return !isRunning(userDataURL: userDataURL)
    }
}
