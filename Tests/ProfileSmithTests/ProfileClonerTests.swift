import XCTest
@testable import ProfileSmith

final class ProfileClonerTests: XCTestCase {
    private func plan(_ fx: Fixture, _ target: CloneTarget, options: CloneOptions = CloneOptions()) throws -> ClonePlan {
        try ProfileCloner.plan(userDataURL: fx.root, localState: fx.state(), source: fx.profile("Default"), target: target, options: options)
    }

    @discardableResult
    private func run(_ plan: ClonePlan, dryRun: Bool = false, edgeRunning: Bool = false) throws -> CloneResult {
        try ProfileCloner.execute(plan, dryRun: dryRun, edgeIsRunning: { edgeRunning }, log: { _, _ in }, progress: { _ in })
    }

    func testExclusionMatching() {
        let o = CloneOptions(excludeCaches: true, excludeSessions: true, excludeHistory: false)
        XCTAssertTrue(o.isExcluded("Cache"))
        XCTAssertTrue(o.isExcluded("Cache/Cache_Data/x"))
        XCTAssertTrue(o.isExcluded("Service Worker/CacheStorage/a"))
        XCTAssertFalse(o.isExcluded("Service Worker/Database/LOG"))
        XCTAssertFalse(o.isExcluded("CacheExtra"))
        XCTAssertTrue(o.isExcluded("Sessions/Session_1"))
        XCTAssertFalse(o.isExcluded("History"))
        XCTAssertTrue(o.isExcluded("SingletonLock"))
    }

    func testPlanMeasuresWithoutWriting() throws {
        let fx = try Fixture()
        try fx.populateDefault()
        let before = try Data(contentsOf: fx.root.appendingPathComponent("Local State"))
        let p = try plan(fx, .newProfile(directoryName: "Profile 2", displayName: "Clone"))

        XCTAssertEqual(p.fileCount, 7) // Bookmarks, Preferences, History, SW Database LOG, Sessions, manifest, LOCK
        XCTAssertGreaterThan(p.excludedBytes, 4096)
        XCTAssertEqual(p.excludedFound.first?.path, "Cache")
        XCTAssertTrue(p.registersNewProfile)
        XCTAssertNil(p.targetBackupURL)
        XCTAssertTrue(p.warnings.contains { $0.contains("me@example.com") })
        XCTAssertFalse(fx.exists("Profile 2"))
        XCTAssertEqual(try Data(contentsOf: fx.root.appendingPathComponent("Local State")), before)
    }

    func testPlanRejectsBadTargets() throws {
        let fx = try Fixture()
        XCTAssertThrowsError(try plan(fx, .existingProfile(directoryName: "Default", rename: nil)))
        XCTAssertThrowsError(try plan(fx, .newProfile(directoryName: "Profile 1", displayName: "X")))
        XCTAssertThrowsError(try plan(fx, .newProfile(directoryName: "Profile 2", displayName: "  ")))
        XCTAssertThrowsError(try plan(fx, .newProfile(directoryName: "../Escape", displayName: "X")))
        XCTAssertThrowsError(try plan(fx, .existingProfile(directoryName: "Profile 9", rename: nil)))
    }

    func testCloneIntoNewProfile() throws {
        let fx = try Fixture()
        try fx.populateDefault()
        let p = try plan(fx, .newProfile(directoryName: "Profile 2", displayName: "Personal (copy)"))
        let result = try run(p)

        XCTAssertEqual(result.copiedFiles, 7)
        XCTAssertTrue(result.skipped.isEmpty)
        XCTAssertEqual(fx.read("Profile 2/Bookmarks"), #"{"roots":{}}"#)
        XCTAssertTrue(fx.exists("Profile 2/Extensions/abc/1.0/manifest.json"))
        XCTAssertTrue(fx.exists("Profile 2/Service Worker/Database/LOG"))
        XCTAssertFalse(fx.exists("Profile 2/Cache"))
        XCTAssertFalse(fx.exists("Profile 2/Code Cache"))
        XCTAssertFalse(fx.exists("Profile 2/Service Worker/CacheStorage"))

        // Name set in Preferences, other keys kept.
        let prefs = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fx.root.appendingPathComponent("Profile 2/Preferences"))) as? [String: Any])
        XCTAssertEqual((prefs["profile"] as? [String: Any])?["name"] as? String, "Personal (copy)")
        XCTAssertEqual(prefs["other"] as? Int, 1)

        // Registered, with a Local State backup.
        let state = try fx.state()
        XCTAssertEqual(state.infoCache["Profile 2"]?["name"] as? String, "Personal (copy)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: p.localStateBackupURL.path))

        // Source untouched.
        XCTAssertEqual(fx.read("Default/Preferences"), #"{"profile":{"name":"Personal"},"other":1}"#)
        XCTAssertTrue(fx.exists("Default/Cache/Cache_Data/data_0"))
    }

    func testDryRunWritesNothing() throws {
        let fx = try Fixture()
        try fx.populateDefault()
        let before = try Data(contentsOf: fx.root.appendingPathComponent("Local State"))
        let p = try plan(fx, .newProfile(directoryName: "Profile 2", displayName: "Clone"))
        let result = try run(p, dryRun: true, edgeRunning: true)

        XCTAssertEqual(result.copiedFiles, 7)
        XCTAssertFalse(fx.exists("Profile 2"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: p.localStateBackupURL.path))
        XCTAssertEqual(try Data(contentsOf: fx.root.appendingPathComponent("Local State")), before)
    }

    func testRefusesWhileEdgeIsRunning() throws {
        let fx = try Fixture()
        try fx.populateDefault()
        let p = try plan(fx, .newProfile(directoryName: "Profile 2", displayName: "Clone"))
        XCTAssertThrowsError(try run(p, edgeRunning: true)) { error in
            guard case CloneError.edgeRunning = error else { return XCTFail("\(error)") }
        }
        XCTAssertFalse(fx.exists("Profile 2"))
    }

    func testEdgeOpenedMidCopyRollsBack() throws {
        let fx = try Fixture()
        try fx.populateDefault()
        try fx.write("Profile 1/Bookmarks", "work-bookmarks")
        let p = try plan(fx, .existingProfile(directoryName: "Profile 1", rename: "Renamed"))
        var calls = 0
        XCTAssertThrowsError(try ProfileCloner.execute(
            p, dryRun: false,
            edgeIsRunning: { calls += 1; return calls > 1 }, // closed at start, open before saving
            log: { _, _ in }, progress: { _ in }
        ))
        // Original contents restored, backup folder gone, name unchanged.
        XCTAssertEqual(fx.read("Profile 1/Bookmarks"), "work-bookmarks")
        XCTAssertFalse(fx.exists("Profile 1/Extensions"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(p.targetBackupURL).path))
        XCTAssertEqual(try fx.state().infoCache["Profile 1"]?["name"] as? String, "Work")
    }

    func testCloneIntoExistingProfileBacksUpItsContents() throws {
        let fx = try Fixture()
        try fx.populateDefault()
        try fx.write("Profile 1/Bookmarks", "work-bookmarks")
        let p = try plan(fx, .existingProfile(directoryName: "Profile 1", rename: "Personal 2"))
        let backup = try XCTUnwrap(p.targetBackupURL)
        XCTAssertTrue(p.warnings.contains { $0.contains(backup.lastPathComponent) })

        try run(p)
        XCTAssertEqual(fx.read("Profile 1/Bookmarks"), #"{"roots":{}}"#)
        XCTAssertEqual(try String(contentsOf: backup.appendingPathComponent("Bookmarks"), encoding: .utf8), "work-bookmarks")
        XCTAssertEqual(try fx.state().infoCache["Profile 1"]?["name"] as? String, "Personal 2")
    }

    func testCloneIntoEmptyExistingProfileWithoutRenameKeepsLocalState() throws {
        let fx = try Fixture()
        try fx.populateDefault()
        let before = try Data(contentsOf: fx.root.appendingPathComponent("Local State"))
        let p = try plan(fx, .existingProfile(directoryName: "Profile 1", rename: nil))
        XCTAssertNil(p.targetBackupURL)
        XCTAssertFalse(p.changesLocalState)
        try run(p)
        XCTAssertTrue(fx.exists("Profile 1/Bookmarks"))
        XCTAssertEqual(try Data(contentsOf: fx.root.appendingPathComponent("Local State")), before)
    }

    func testCancelRollsBackNewProfile() throws {
        let fx = try Fixture()
        try fx.populateDefault()
        let p = try plan(fx, .newProfile(directoryName: "Profile 2", displayName: "Clone"))
        XCTAssertThrowsError(try ProfileCloner.execute(
            p, dryRun: false, edgeIsRunning: { false }, isCancelled: { true }, log: { _, _ in }, progress: { _ in }
        ))
        XCTAssertFalse(fx.exists("Profile 2"))
        XCTAssertNil(try fx.state().infoCache["Profile 2"])
    }

    func testUnreadableFileIsSkippedAndLogged() throws {
        let fx = try Fixture()
        try fx.populateDefault()
        let locked = fx.root.appendingPathComponent("Default/Locked")
        try "secret".write(to: locked, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked.path) }

        let p = try plan(fx, .newProfile(directoryName: "Profile 2", displayName: "Clone"))
        var warnings: [String] = []
        let result = try ProfileCloner.execute(
            p, dryRun: false, edgeIsRunning: { false },
            log: { level, message in if level == .warning { warnings.append(message) } }, progress: { _ in }
        )
        XCTAssertEqual(result.skipped.map(\.path), ["Locked"])
        XCTAssertTrue(warnings.contains { $0.contains("Locked") })
        XCTAssertTrue(fx.exists("Profile 2/Bookmarks"))
        XCTAssertNotNil(try fx.state().infoCache["Profile 2"])
    }
}
