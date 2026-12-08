import Foundation

/// One profile listed in `Local State` under `profile.info_cache`.
struct EdgeProfile: Identifiable, Hashable {
    /// Folder name inside the User Data directory: `Default`, `Profile 1`…
    var directoryName: String
    var displayName: String
    var email: String?
    var accountName: String?
    var avatarIcon: String?
    var isUsingDefaultName: Bool
    var lastActive: Date?
    /// Absolute path of the profile folder.
    var path: URL
    /// Whether the folder actually exists on disk.
    var existsOnDisk: Bool

    var id: String { directoryName }

    /// The picture Edge downloaded for the signed-in account, if any.
    var pictureURL: URL? {
        for name in ["Edge Profile Picture.png", "Google Profile Picture.png"] {
            let url = path.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    var initials: String {
        let words = displayName.split(whereSeparator: { $0.isWhitespace })
        let letters = words.prefix(2).compactMap(\.first).map(String.init)
        return letters.isEmpty ? "?" : letters.joined().uppercased()
    }
}

enum LocalStateError: LocalizedError {
    case missing(URL)
    case unreadable(URL, String)
    case malformed(String)
    case profileExists(String)

    var errorDescription: String? {
        switch self {
        case .missing(let url): return "No “Local State” file in \(url.deletingLastPathComponent().path)."
        case .unreadable(let url, let reason): return "Couldn't read \(url.path): \(reason)"
        case .malformed(let reason): return "“Local State” isn't in the expected format: \(reason)"
        case .profileExists(let dir): return "A profile named “\(dir)” is already registered in Local State."
        }
    }
}

/// Reads and edits Edge's `Local State` JSON. Every key ProfileSmith doesn't
/// know about is kept as is.
struct LocalState {
    static let fileName = "Local State"

    let userDataURL: URL
    private(set) var root: [String: Any]

    var fileURL: URL { userDataURL.appendingPathComponent(Self.fileName) }

    init(userDataURL: URL) throws {
        let url = userDataURL.appendingPathComponent(Self.fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { throw LocalStateError.missing(url) }
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            throw LocalStateError.unreadable(url, error.localizedDescription)
        }
        try self.init(userDataURL: userDataURL, data: data)
    }

    init(userDataURL: URL, data: Data) throws {
        self.userDataURL = userDataURL
        let object: Any
        do { object = try JSONSerialization.jsonObject(with: data, options: [.mutableContainers]) } catch {
            throw LocalStateError.malformed(error.localizedDescription)
        }
        guard let dict = object as? [String: Any] else { throw LocalStateError.malformed("top level isn't an object") }
        root = dict
    }

    private var profileSection: [String: Any] { root["profile"] as? [String: Any] ?? [:] }
    var infoCache: [String: [String: Any]] { profileSection["info_cache"] as? [String: [String: Any]] ?? [:] }
    var profilesOrder: [String] { profileSection["profiles_order"] as? [String] ?? [] }

    /// Profiles in Edge's own order (`profiles_order`), then the rest by folder name.
    var profiles: [EdgeProfile] {
        let cache = infoCache
        let order = profilesOrder.filter { cache[$0] != nil }
        let rest = cache.keys.filter { !order.contains($0) }.sorted(by: Self.directoryOrder)
        return (order + rest).map { dir in
            let info = cache[dir] ?? [:]
            let path = userDataURL.appendingPathComponent(dir, isDirectory: true)
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: path.path, isDirectory: &isDir) && isDir.boolValue
            return EdgeProfile(
                directoryName: dir,
                displayName: Self.nonEmpty(info["name"] as? String) ?? dir,
                email: Self.nonEmpty(info["user_name"] as? String),
                accountName: Self.nonEmpty(info["gaia_name"] as? String),
                avatarIcon: Self.nonEmpty(info["avatar_icon"] as? String),
                isUsingDefaultName: info["is_using_default_name"] as? Bool ?? false,
                lastActive: (info["active_time"] as? Double).map { Date(timeIntervalSince1970: $0) },
                path: path,
                existsOnDisk: exists
            )
        }
    }

    /// `Default` first, then `Profile N` numerically, then anything else alphabetically.
    static func directoryOrder(_ a: String, _ b: String) -> Bool {
        func key(_ s: String) -> (Int, Int, String) {
            if s == "Default" { return (0, 0, s) }
            if let n = profileNumber(s) { return (1, n, s) }
            return (2, 0, s)
        }
        return key(a) < key(b)
    }

    /// `Profile 12` → 12.
    static func profileNumber(_ directoryName: String) -> Int? {
        let prefix = "Profile "
        guard directoryName.hasPrefix(prefix) else { return nil }
        return Int(directoryName.dropFirst(prefix.count))
    }

    /// The next free `Profile N` folder, considering both Local State and the disk
    /// (a deleted profile can leave its folder behind).
    func nextProfileDirectoryName(existingFolders: [String]? = nil) -> String {
        let folders = existingFolders ?? (try? FileManager.default.contentsOfDirectory(atPath: userDataURL.path)) ?? []
        let used = Set(infoCache.keys).union(folders)
        let highest = used.compactMap(Self.profileNumber).max() ?? 0
        var n = highest + 1
        while used.contains("Profile \(n)") { n += 1 }
        return "Profile \(n)"
    }

    /// Display names already in use, lowercased, to warn about duplicates.
    var displayNames: Set<String> {
        Set(infoCache.values.compactMap { ($0["name"] as? String)?.lowercased() })
    }

    /// Registers `directoryName` as a new profile, starting from the source
    /// profile's entry (the folder is a copy of it) with a new display name.
    mutating func registerProfile(directoryName: String, displayName: String, copyingFrom source: String?) throws {
        var cache = infoCache
        guard cache[directoryName] == nil else { throw LocalStateError.profileExists(directoryName) }
        var entry = source.flatMap { cache[$0] } ?? [:]
        entry["name"] = displayName
        entry["shortcut_name"] = displayName
        entry["is_using_default_name"] = false
        entry["is_ephemeral"] = false
        entry["active_time"] = Date().timeIntervalSince1970
        if entry["avatar_icon"] == nil { entry["avatar_icon"] = "chrome://theme/IDR_PROFILE_AVATAR_0" }
        cache[directoryName] = entry

        var section = profileSection
        section["info_cache"] = cache
        if var order = section["profiles_order"] as? [String] {
            if !order.contains(directoryName) { order.append(directoryName) }
            section["profiles_order"] = order
        }
        root["profile"] = section
    }

    /// Renames an already registered profile.
    mutating func renameProfile(directoryName: String, to displayName: String) {
        var cache = infoCache
        guard var entry = cache[directoryName] else { return }
        entry["name"] = displayName
        entry["shortcut_name"] = displayName
        entry["is_using_default_name"] = false
        cache[directoryName] = entry
        var section = profileSection
        section["info_cache"] = cache
        root["profile"] = section
    }

    func serialized() throws -> Data {
        try JSONSerialization.data(withJSONObject: root, options: [.withoutEscapingSlashes])
    }

    /// Writes the file atomically.
    func write() throws {
        try serialized().write(to: fileURL, options: .atomic)
    }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s, !s.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return s
    }
}

/// Edits a profile folder's own `Preferences` file.
enum ProfilePreferences {
    /// Sets `profile.name`, which Edge also reads for the profile's display name.
    static func setProfileName(_ name: String, inProfileAt profileURL: URL) throws {
        let url = profileURL.appendingPathComponent("Preferences")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let data = try Data(contentsOf: url)
        guard var root = try JSONSerialization.jsonObject(with: data, options: [.mutableContainers]) as? [String: Any] else { return }
        var profile = root["profile"] as? [String: Any] ?? [:]
        profile["name"] = name
        root["profile"] = profile
        let out = try JSONSerialization.data(withJSONObject: root, options: [.withoutEscapingSlashes])
        try out.write(to: url, options: .atomic)
    }
}
