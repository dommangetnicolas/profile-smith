import AppKit
import Foundation
import SwiftUI

enum TargetMode: String, CaseIterable, Identifiable {
    case newProfile = "New profile"
    case existingProfile = "Existing profile"
    var id: String { rawValue }
}

/// A flag the background copy reads to stop early.
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isCancelled: Bool { lock.withLock { value } }
    func cancel() { lock.withLock { value = true } }
}

@MainActor
final class AppStore: ObservableObject {
    // Where Edge's data lives.
    @Published var userDataURL: URL?
    @Published var loadError: String?
    @Published var profiles: [EdgeProfile] = []
    @Published var edgeRunning = false
    @Published var quittingEdge = false

    // Step 1: source.
    @Published var sourceID: String? { didSet { if oldValue != sourceID { sourceChanged() } } }

    // Step 2: target.
    @Published var targetMode: TargetMode = .newProfile { didSet { invalidatePlan() } }
    @Published var newProfileName = "" { didSet { invalidatePlan() } }
    @Published var existingTargetID: String? { didSet { invalidatePlan() } }
    @Published var renameExisting = false { didSet { invalidatePlan() } }
    @Published var existingRename = "" { didSet { invalidatePlan() } }

    // Step 3: options.
    @Published var options = CloneOptions() { didSet { invalidatePlan() } }
    @Published var dryRun = false

    // Step 4: preview and clone.
    @Published var plan: ClonePlan?
    @Published var planError: String?
    @Published var isPlanning = false
    @Published var isCloning = false
    @Published var progress: CloneProgress?
    @Published var log: [LogEntry] = []
    @Published var lastResult: CloneResult?

    private var cancelFlag: CancelFlag?
    private var observers: [NSObjectProtocol] = []
    private var pollTimer: Timer?

    private static let userDataDefaultsKey = "userDataPath"

    init() {
        if let saved = UserDefaults.standard.string(forKey: Self.userDataDefaultsKey),
           Edge.isUserDataDirectory(URL(fileURLWithPath: saved)) {
            userDataURL = URL(fileURLWithPath: saved, isDirectory: true)
        } else {
            userDataURL = Edge.locateUserData()
        }
        reload()
        watchEdge()
    }

    // MARK: Loading

    var localState: LocalState? {
        guard let userDataURL else { return nil }
        return try? LocalState(userDataURL: userDataURL)
    }

    var source: EdgeProfile? { profiles.first { $0.id == sourceID } }
    var existingTarget: EdgeProfile? { profiles.first { $0.id == existingTargetID } }

    /// Profiles that can receive the copy.
    var targetCandidates: [EdgeProfile] { profiles.filter { $0.id != sourceID } }

    /// Folder a new profile would get.
    var nextDirectoryName: String? { localState?.nextProfileDirectoryName() }

    func reload() {
        refreshEdgeState()
        guard let userDataURL else {
            profiles = []
            loadError = "Edge’s data folder wasn’t found. Choose it."
            return
        }
        do {
            let state = try LocalState(userDataURL: userDataURL)
            profiles = state.profiles
            loadError = profiles.isEmpty ? "No profiles found." : nil
        } catch {
            profiles = []
            loadError = error.localizedDescription
        }
        if let id = sourceID, !profiles.contains(where: { $0.id == id }) { sourceID = nil }
        if sourceID == nil { sourceID = profiles.first?.id }
        if let id = existingTargetID, !targetCandidates.contains(where: { $0.id == id }) { existingTargetID = nil }
        invalidatePlan()
    }

    func chooseUserDataFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose Microsoft Edge’s User Data folder"
        panel.message = "The folder that contains “Local State”."
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = userDataURL ?? Edge.applicationSupportURL
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard Edge.isUserDataDirectory(url) else {
            loadError = "Not an Edge data folder (no “Local State”)."
            return
        }
        userDataURL = url
        UserDefaults.standard.set(url.path, forKey: Self.userDataDefaultsKey)
        sourceID = nil
        reload()
    }

    func resetUserDataFolder() {
        UserDefaults.standard.removeObject(forKey: Self.userDataDefaultsKey)
        userDataURL = Edge.locateUserData()
        sourceID = nil
        reload()
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func sourceChanged() {
        if let source {
            newProfileName = "\(source.displayName) (copy)"
        }
        if existingTargetID == sourceID { existingTargetID = nil }
        invalidatePlan()
    }

    // MARK: Edge process

    private func watchEdge() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshEdgeState() }
            })
        }
        // Also catches a SingletonLock left by a helper process.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshEdgeState() }
        }
    }

    func refreshEdgeState() {
        guard let userDataURL else { edgeRunning = false; return }
        let running = Edge.isRunning(userDataURL: userDataURL)
        if running != edgeRunning { edgeRunning = running }
    }

    func quitEdge() {
        guard let userDataURL, !quittingEdge else { return }
        quittingEdge = true
        append(.info, "Quitting Edge…")
        Task {
            let quit = await Edge.quit(userDataURL: userDataURL)
            quittingEdge = false
            refreshEdgeState()
            if quit {
                append(.success, "Edge has quit.")
                reload()
            } else {
                append(.warning, "Edge is still running. Quit it yourself.")
            }
        }
    }

    // MARK: Plan

    var cloneTarget: CloneTarget? {
        switch targetMode {
        case .newProfile:
            guard let dir = nextDirectoryName else { return nil }
            return .newProfile(directoryName: dir, displayName: newProfileName)
        case .existingProfile:
            guard let id = existingTargetID else { return nil }
            let rename = renameExisting ? existingRename : nil
            return .existingProfile(directoryName: id, rename: rename)
        }
    }

    /// Why Preview can't run yet, if anything.
    var previewBlocker: String? {
        if userDataURL == nil || profiles.isEmpty { return "Choose Edge’s data folder." }
        if source == nil { return "Pick a source profile." }
        switch targetMode {
        case .newProfile:
            if newProfileName.trimmingCharacters(in: .whitespaces).isEmpty { return "Name the new profile." }
        case .existingProfile:
            if existingTarget == nil { return "Pick a target." }
            if renameExisting, existingRename.trimmingCharacters(in: .whitespaces).isEmpty { return "Type a name." }
        }
        return nil
    }

    func invalidatePlan() {
        guard !isCloning else { return }
        plan = nil
        planError = nil
    }

    func makePlan() {
        guard previewBlocker == nil, let userDataURL, let source, let target = cloneTarget, !isPlanning else { return }
        guard let state = localState else { planError = "Couldn't read Local State."; return }
        isPlanning = true
        planError = nil
        plan = nil
        let options = options
        Task.detached(priority: .userInitiated) {
            let result = Result {
                try ProfileCloner.plan(userDataURL: userDataURL, localState: state, source: source, target: target, options: options)
            }
            await MainActor.run {
                self.isPlanning = false
                switch result {
                case .success(let plan): self.plan = plan
                case .failure(let error): self.planError = error.localizedDescription
                }
            }
        }
    }

    // MARK: Clone

    var cloneBlocker: String? {
        if plan == nil { return "Preview first." }
        if edgeRunning && !dryRun { return "Quit Edge first." }
        return nil
    }

    func runClone() {
        guard let plan, cloneBlocker == nil, !isCloning else { return }
        let dryRun = dryRun
        let flag = CancelFlag()
        cancelFlag = flag
        isCloning = true
        lastResult = nil
        progress = CloneProgress(copiedBytes: 0, totalBytes: plan.totalBytes, currentPath: "")
        append(.info, dryRun ? "Dry run…" : "Cloning…")

        Task.detached(priority: .userInitiated) {
            let outcome = Result {
                try ProfileCloner.execute(
                    plan,
                    dryRun: dryRun,
                    edgeIsRunning: { Edge.isRunning(userDataURL: plan.userDataURL) },
                    isCancelled: { flag.isCancelled },
                    log: { level, message in
                        Task { @MainActor in self.append(level, message) }
                    },
                    progress: { p in
                        Task { @MainActor in self.progress = p }
                    }
                )
            }
            await MainActor.run { self.finish(outcome, dryRun: dryRun) }
        }
    }

    func cancelClone() {
        cancelFlag?.cancel()
        append(.warning, "Cancelling…")
    }

    private func finish(_ outcome: Result<CloneResult, Error>, dryRun: Bool) {
        isCloning = false
        cancelFlag = nil
        switch outcome {
        case .success(let result):
            lastResult = result
            if dryRun {
                append(.success, "Dry run done: \(result.copiedFiles) files, \(Format.bytes(result.copiedBytes)).")
            } else {
                if !result.skipped.isEmpty {
                    append(.warning, "\(result.skipped.count) locked file(s) skipped.")
                }
                append(.success, "Done: “\(result.plan.displayName)” is ready.")
                reload()
            }
        case .failure(let error):
            append(.error, error.localizedDescription)
            reload()
        }
    }

    func append(_ level: LogLevel, _ message: String) {
        log.append(LogEntry(level: level, message: message))
    }

    func clearLog() { log.removeAll() }

    var logText: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return log.map { "\(f.string(from: $0.date))  \($0.message)" }.joined(separator: "\n")
    }
}
