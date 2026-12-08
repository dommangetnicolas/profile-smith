import Foundation

/// What to leave out of the copy. Paths are relative to the profile folder.
struct CloneOptions: Equatable {
    var excludeCaches = true
    var excludeSessions = false
    var excludeHistory = false

    /// Rebuilt by Edge on demand: safe to drop, and usually most of the size.
    static let cacheEntries = [
        "Cache", "Code Cache", "GPUCache", "DawnCache", "DawnGraphiteCache", "DawnWebGPUCache",
        "GrShaderCache", "GraphiteDawnCache", "ShaderCache", "Media Cache", "Application Cache",
        "Service Worker/CacheStorage", "Service Worker/ScriptCache",
    ]
    /// Open tabs and windows: without them the clone starts on a new tab.
    static let sessionEntries = [
        "Sessions", "Current Session", "Current Tabs", "Last Session", "Last Tabs",
    ]
    /// Browsing history and what's derived from it.
    static let historyEntries = [
        "History", "History-journal", "Visited Links", "Top Sites", "Top Sites-journal",
        "Network Action Predictor", "Network Action Predictor-journal", "Shortcuts", "Shortcuts-journal",
    ]
    /// Never copied: per-process lock and socket files.
    static let alwaysSkipped = ["SingletonLock", "SingletonCookie", "SingletonSocket", "RunningChromeVersion"]

    var excludedEntries: [String] {
        var list = Self.alwaysSkipped
        if excludeCaches { list += Self.cacheEntries }
        if excludeSessions { list += Self.sessionEntries }
        if excludeHistory { list += Self.historyEntries }
        return list
    }

    /// Whether `relativePath` is an excluded entry or inside one.
    func isExcluded(_ relativePath: String) -> Bool {
        excludedEntries.contains { relativePath == $0 || relativePath.hasPrefix($0 + "/") }
    }
}

/// Where the copy goes.
enum CloneTarget: Equatable {
    /// A new `Profile N` folder, registered in Local State under `displayName`.
    case newProfile(directoryName: String, displayName: String)
    /// A profile Edge already knows about. Its current contents are moved to a
    /// backup folder first. `rename` changes its display name too.
    case existingProfile(directoryName: String, rename: String?)

    var directoryName: String {
        switch self {
        case .newProfile(let dir, _), .existingProfile(let dir, _): return dir
        }
    }
}

enum CloneError: LocalizedError {
    case sameFolder
    case sourceMissing(URL)
    case targetIsNotAProfileFolder(URL)
    case targetAlreadyExists(URL)
    case edgeRunning
    case emptyName
    case cancelled
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .sameFolder: return "Source and target are the same."
        case .sourceMissing(let url): return "Source folder missing: \(url.lastPathComponent)"
        case .targetIsNotAProfileFolder(let url): return "\(url.lastPathComponent) isn’t a valid profile folder."
        case .targetAlreadyExists(let url): return "\(url.lastPathComponent) already exists."
        case .edgeRunning: return "Edge is running. Quit it first."
        case .emptyName: return "Name the profile."
        case .cancelled: return "Cancelled. Nothing changed."
        case .failed(let reason): return reason
        }
    }
}

/// Everything that will happen, computed without writing anything.
struct ClonePlan {
    var userDataURL: URL
    var source: EdgeProfile
    var target: CloneTarget
    var options: CloneOptions
    var targetURL: URL
    /// Display name the target ends up with.
    var displayName: String

    var fileCount = 0
    var directoryCount = 0
    var totalBytes: Int64 = 0
    var excludedBytes: Int64 = 0
    /// Top-level excluded entries that exist in the source, with their size.
    var excludedFound: [(path: String, bytes: Int64)] = []

    /// When the target folder has contents, where they're moved to first.
    var targetBackupURL: URL?
    var targetExistingBytes: Int64 = 0
    /// Where Local State is copied before it's edited.
    var localStateBackupURL: URL
    var warnings: [String] = []

    var registersNewProfile: Bool {
        if case .newProfile = target { return true }
        return false
    }

    var changesLocalState: Bool {
        switch target {
        case .newProfile: return true
        case .existingProfile(_, let rename): return rename != nil
        }
    }
}

struct CloneProgress {
    var copiedBytes: Int64
    var totalBytes: Int64
    var currentPath: String

    var fraction: Double { totalBytes > 0 ? min(1, Double(copiedBytes) / Double(totalBytes)) : 0 }
}

struct CloneResult {
    var plan: ClonePlan
    var dryRun: Bool
    var copiedFiles = 0
    var copiedBytes: Int64 = 0
    /// Files that couldn't be copied (usually locked), with the reason.
    var skipped: [(path: String, reason: String)] = []
}

enum LogLevel { case info, success, warning, error }

struct LogEntry: Identifiable {
    let id = UUID()
    var date = Date()
    var level: LogLevel
    var message: String
}

enum ProfileCloner {
    static func timestamp(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
    }

    // MARK: Plan

    /// Checks the request and measures what will be copied. Writes nothing.
    static func plan(
        userDataURL: URL,
        localState: LocalState,
        source: EdgeProfile,
        target: CloneTarget,
        options: CloneOptions,
        now: Date = Date(),
        isCancelled: () -> Bool = { false }
    ) throws -> ClonePlan {
        let fm = FileManager.default
        let sourceURL = userDataURL.appendingPathComponent(source.directoryName, isDirectory: true)
        let targetURL = userDataURL.appendingPathComponent(target.directoryName, isDirectory: true)

        guard source.directoryName != target.directoryName else { throw CloneError.sameFolder }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: sourceURL.path, isDirectory: &isDir), isDir.boolValue else {
            throw CloneError.sourceMissing(sourceURL)
        }
        // Only a plain folder name directly inside User Data.
        let dir = target.directoryName
        guard !dir.isEmpty, !dir.contains("/"), dir != ".", dir != "..", !dir.hasPrefix(".") else {
            throw CloneError.targetIsNotAProfileFolder(targetURL)
        }

        let stamp = timestamp(now)
        var displayName: String
        switch target {
        case .newProfile(_, let name):
            displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !displayName.isEmpty else { throw CloneError.emptyName }
            guard !fm.fileExists(atPath: targetURL.path) else { throw CloneError.targetAlreadyExists(targetURL) }
            guard localState.infoCache[dir] == nil else { throw LocalStateError.profileExists(dir) }
        case .existingProfile(_, let rename):
            guard localState.infoCache[dir] != nil else { throw CloneError.targetIsNotAProfileFolder(targetURL) }
            let current = localState.profiles.first { $0.directoryName == dir }?.displayName ?? dir
            displayName = rename?.trimmingCharacters(in: .whitespacesAndNewlines) ?? current
            if displayName.isEmpty { throw CloneError.emptyName }
        }

        var plan = ClonePlan(
            userDataURL: userDataURL,
            source: source,
            target: target,
            options: options,
            targetURL: targetURL,
            displayName: displayName,
            localStateBackupURL: userDataURL.appendingPathComponent("\(LocalState.fileName).profilesmith-backup-\(stamp)")
        )

        // Measure the source.
        var excludedTop: [String: Int64] = [:]
        try walk(sourceURL, isCancelled: isCancelled) { rel, type, size in
            if let entry = options.excludedEntries.first(where: { rel == $0 || rel.hasPrefix($0 + "/") }) {
                excludedTop[entry, default: 0] += size
                plan.excludedBytes += size
                return
            }
            switch type {
            case .typeDirectory: plan.directoryCount += 1
            default:
                plan.fileCount += 1
                plan.totalBytes += size
            }
        }
        plan.excludedFound = excludedTop
            .filter { !CloneOptions.alwaysSkipped.contains($0.key) }
            .map { (path: $0.key, bytes: $0.value) }
            .sorted { $0.bytes > $1.bytes }

        // Existing contents of the target are moved aside, never deleted.
        if fm.fileExists(atPath: targetURL.path) {
            let contents = (try? fm.contentsOfDirectory(atPath: targetURL.path)) ?? []
            if !contents.isEmpty {
                plan.targetBackupURL = userDataURL.appendingPathComponent("\(dir).profilesmith-backup-\(stamp)", isDirectory: true)
                try walk(targetURL, isCancelled: isCancelled) { _, _, size in plan.targetExistingBytes += size }
            }
        }

        // Warnings worth reading before the copy.
        if localState.displayNames.contains(displayName.lowercased()), plan.registersNewProfile {
            plan.warnings.append("Another profile is already called “\(displayName)”.")
        }
        if let email = source.email {
            plan.warnings.append("Signed in as \(email): turn Sync off in the clone to keep them apart.")
        }
        if case .existingProfile = target, let backup = plan.targetBackupURL {
            plan.warnings.append("“\(dir)” isn’t empty: backed up to \(backup.lastPathComponent).")
        }
        return plan
    }

    /// Calls `visit` with each entry's path relative to `root`, its type and its size on disk.
    static func walk(
        _ root: URL,
        isCancelled: () -> Bool = { false },
        _ visit: (String, FileAttributeType, Int64) throws -> Void
    ) throws {
        guard let e = FileManager.default.enumerator(atPath: root.path) else { return }
        while let rel = e.nextObject() as? String {
            if isCancelled() { throw CloneError.cancelled }
            let attrs = e.fileAttributes ?? [:]
            let type = attrs[.type] as? FileAttributeType ?? .typeUnknown
            let size = type == .typeRegular ? (attrs[.size] as? NSNumber)?.int64Value ?? 0 : 0
            try visit(rel, type, size)
        }
    }

    // MARK: Execute

    /// Runs the plan. With `dryRun`, logs every step and writes nothing.
    /// `edgeIsRunning` is checked right before the first write and before Local State is saved.
    static func execute(
        _ plan: ClonePlan,
        dryRun: Bool,
        edgeIsRunning: () -> Bool,
        isCancelled: () -> Bool = { false },
        log: (LogLevel, String) -> Void,
        progress: (CloneProgress) -> Void
    ) throws -> CloneResult {
        let fm = FileManager.default
        var result = CloneResult(plan: plan, dryRun: dryRun)
        let sourceURL = plan.userDataURL.appendingPathComponent(plan.source.directoryName, isDirectory: true)
        let targetURL = plan.targetURL
        let prefix = dryRun ? "[dry run] " : ""

        if !dryRun, edgeIsRunning() { throw CloneError.edgeRunning }

        // Reload Local State now, in case it changed since the plan was made.
        var localState = try LocalState(userDataURL: plan.userDataURL)
        if plan.registersNewProfile, localState.infoCache[plan.target.directoryName] != nil {
            throw LocalStateError.profileExists(plan.target.directoryName)
        }

        // 1. Back up Local State.
        if plan.changesLocalState {
            log(.info, "\(prefix)Backed up Local State")
            if !dryRun {
                try fm.copyItem(at: localState.fileURL, to: plan.localStateBackupURL)
            }
        }

        // 2. Move the target's current contents aside.
        var movedTargetAside = false
        if let backup = plan.targetBackupURL {
            log(.info, "\(prefix)Backed up \(plan.target.directoryName) → \(backup.lastPathComponent)")
            if !dryRun {
                try fm.moveItem(at: targetURL, to: backup)
                movedTargetAside = true
            }
        }

        // An existing empty target folder is reused as is.
        let targetPreexists = !movedTargetAside && fm.fileExists(atPath: targetURL.path)

        // Undo steps 2-3 if the copy can't finish.
        func rollback(_ reason: String) {
            guard !dryRun else { return }
            log(.warning, "Rolling back: \(reason)")
            if targetPreexists {
                // It was empty: empty it again.
                for item in (try? fm.contentsOfDirectory(atPath: targetURL.path)) ?? [] {
                    try? fm.removeItem(at: targetURL.appendingPathComponent(item))
                }
            } else {
                try? fm.removeItem(at: targetURL)
            }
            if movedTargetAside, let backup = plan.targetBackupURL {
                do {
                    try fm.moveItem(at: backup, to: targetURL)
                    log(.info, "Restored \(plan.target.directoryName) from its backup.")
                } catch {
                    log(.error, "Couldn't restore \(plan.target.directoryName): \(error.localizedDescription). Its contents are in \(backup.path).")
                }
            }
        }

        // 3. Copy.
        log(.info, "\(prefix)Copying \(plan.source.directoryName) → \(plan.target.directoryName)")
        do {
            if !dryRun, !targetPreexists {
                try fm.createDirectory(at: targetURL, withIntermediateDirectories: false)
            }
            guard let e = fm.enumerator(atPath: sourceURL.path) else {
                throw CloneError.failed("Couldn't read \(sourceURL.path)")
            }
            var lastReport = Date.distantPast
            while let rel = e.nextObject() as? String {
                if isCancelled() { throw CloneError.cancelled }
                let attrs = e.fileAttributes ?? [:]
                let type = attrs[.type] as? FileAttributeType ?? .typeUnknown
                if plan.options.isExcluded(rel) {
                    if type == .typeDirectory { e.skipDescendants() }
                    continue
                }
                let from = sourceURL.appendingPathComponent(rel)
                let to = targetURL.appendingPathComponent(rel)
                let size = type == .typeRegular ? (attrs[.size] as? NSNumber)?.int64Value ?? 0 : 0
                switch type {
                case .typeDirectory:
                    if !dryRun {
                        do { try fm.createDirectory(at: to, withIntermediateDirectories: true) } catch {
                            result.skipped.append((rel, error.localizedDescription))
                            log(.warning, "Skipped folder \(rel): \(error.localizedDescription)")
                            e.skipDescendants()
                        }
                    }
                case .typeSocket, .typeCharacterSpecial, .typeBlockSpecial:
                    continue
                default:
                    if !dryRun {
                        do {
                            try fm.copyItem(at: from, to: to)
                        } catch {
                            result.skipped.append((rel, error.localizedDescription))
                            log(.warning, "Skipped \(rel): \(Format.reason(error))")
                            continue
                        }
                    }
                    result.copiedFiles += 1
                    result.copiedBytes += size
                }
                if Date().timeIntervalSince(lastReport) > 0.05 {
                    lastReport = Date()
                    progress(CloneProgress(copiedBytes: result.copiedBytes, totalBytes: plan.totalBytes, currentPath: rel))
                }
            }
            progress(CloneProgress(copiedBytes: result.copiedBytes, totalBytes: plan.totalBytes, currentPath: ""))
        } catch {
            rollback(error.localizedDescription)
            throw error
        }

        // 4. Name the copy in its own Preferences.
        log(.info, "\(prefix)Named it “\(plan.displayName)”")
        if !dryRun {
            do { try ProfilePreferences.setProfileName(plan.displayName, inProfileAt: targetURL) } catch {
                log(.warning, "Couldn’t update Preferences: \(error.localizedDescription)")
            }
        }

        // 5. Register or rename in Local State.
        switch plan.target {
        case .newProfile(let dir, _):
            log(.info, "\(prefix)Registered \(dir)")
            try localState.registerProfile(directoryName: dir, displayName: plan.displayName, copyingFrom: plan.source.directoryName)
        case .existingProfile(let dir, let rename):
            if rename != nil {
                log(.info, "\(prefix)Renamed \(dir)")
                localState.renameProfile(directoryName: dir, to: plan.displayName)
            }
        }
        if plan.changesLocalState, !dryRun {
            if edgeIsRunning() {
                rollback("Edge was opened during the copy")
                throw CloneError.edgeRunning
            }
            do { try localState.write() } catch {
                rollback("couldn't save Local State")
                throw CloneError.failed("Couldn't save Local State: \(error.localizedDescription)")
            }
        }

        return result
    }
}

enum Format {
    static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }

    /// The most specific reason in a Cocoa error, e.g. "Operation not permitted".
    static func reason(_ error: Error) -> String {
        let ns = error as NSError
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            return underlying.localizedDescription
        }
        return ns.localizedDescription
    }
}
