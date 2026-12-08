import Foundation
@testable import ProfileSmith

/// A throwaway Edge User Data folder with a Local State and profile folders.
final class Fixture {
    let root: URL

    init(profiles: [(dir: String, name: String, email: String?)] = [
        ("Default", "Personal", "me@example.com"),
        ("Profile 1", "Work", nil),
    ], order: Bool = true) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ProfileSmithTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        var cache: [String: Any] = [:]
        for p in profiles {
            var entry: [String: Any] = [
                "name": p.name,
                "avatar_icon": "chrome://theme/IDR_PROFILE_AVATAR_26",
                "is_using_default_name": false,
                "active_time": 1_765_000_000.5,
                "edge_unknown_key": ["kept": true],
            ]
            if let email = p.email { entry["user_name"] = email; entry["gaia_name"] = "Me" }
            cache[p.dir] = entry
            try FileManager.default.createDirectory(at: root.appendingPathComponent(p.dir), withIntermediateDirectories: true)
        }
        var profile: [String: Any] = ["info_cache": cache, "last_used": "Default"]
        if order { profile["profiles_order"] = profiles.map(\.dir) }
        let state: [String: Any] = ["profile": profile, "browser": ["enabled_labs_experiments": ["a@1"]]]
        try JSONSerialization.data(withJSONObject: state).write(to: root.appendingPathComponent("Local State"))
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func write(_ relativePath: String, _ content: String) throws {
        let url = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, atomically: true, encoding: .utf8)
    }

    func read(_ relativePath: String) -> String? {
        try? String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }

    func exists(_ relativePath: String) -> Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent(relativePath).path)
    }

    func state() throws -> LocalState { try LocalState(userDataURL: root) }

    func profile(_ dir: String) throws -> EdgeProfile {
        try XCTUnwrapProfile(state().profiles.first { $0.directoryName == dir })
    }

    /// Fills the Default profile with a typical layout.
    func populateDefault() throws {
        try write("Default/Bookmarks", #"{"roots":{}}"#)
        try write("Default/Preferences", #"{"profile":{"name":"Personal"},"other":1}"#)
        try write("Default/History", "history-db")
        try write("Default/Cache/Cache_Data/data_0", String(repeating: "x", count: 4096))
        try write("Default/Code Cache/js/index", "code")
        try write("Default/GPUCache/data_1", "gpu")
        try write("Default/Service Worker/CacheStorage/abc/1", "sw-cache")
        try write("Default/Service Worker/Database/LOG", "sw-db")
        try write("Default/Sessions/Session_1", "tabs")
        try write("Default/Extensions/abc/1.0/manifest.json", "{}")
        try write("Default/Local Storage/leveldb/LOCK", "")
    }
}

struct MissingProfile: Error {}

func XCTUnwrapProfile(_ p: EdgeProfile?) throws -> EdgeProfile {
    guard let p else { throw MissingProfile() }
    return p
}
