import XCTest
@testable import ProfileSmith

final class LocalStateTests: XCTestCase {
    func testListsProfilesInEdgeOrderWithMetadata() throws {
        let fx = try Fixture()
        let profiles = try fx.state().profiles
        XCTAssertEqual(profiles.map(\.directoryName), ["Default", "Profile 1"])
        XCTAssertEqual(profiles[0].displayName, "Personal")
        XCTAssertEqual(profiles[0].email, "me@example.com")
        XCTAssertEqual(profiles[0].accountName, "Me")
        XCTAssertEqual(profiles[0].initials, "P")
        XCTAssertNil(profiles[1].email)
        XCTAssertEqual(profiles[1].path.lastPathComponent, "Profile 1")
        XCTAssertTrue(profiles[1].existsOnDisk)
    }

    func testOrdersByFolderWhenProfilesOrderIsMissing() throws {
        let fx = try Fixture(profiles: [
            ("Profile 10", "Ten", nil), ("Profile 2", "Two", nil), ("Default", "Main", nil), ("Guest Profile", "G", nil),
        ], order: false)
        XCTAssertEqual(try fx.state().profiles.map(\.directoryName), ["Default", "Profile 2", "Profile 10", "Guest Profile"])
    }

    func testNextProfileDirectorySkipsUsedNamesAndLeftoverFolders() throws {
        let fx = try Fixture(profiles: [("Default", "A", nil), ("Profile 1", "B", nil), ("Profile 3", "C", nil)])
        let state = try fx.state()
        XCTAssertEqual(state.nextProfileDirectoryName(), "Profile 4")
        XCTAssertEqual(state.nextProfileDirectoryName(existingFolders: ["Profile 7"]), "Profile 8")

        let single = try Fixture(profiles: [("Default", "A", nil)])
        XCTAssertEqual(try single.state().nextProfileDirectoryName(), "Profile 1")
    }

    func testRegisterProfileCopiesSourceEntryAndKeepsUnknownKeys() throws {
        let fx = try Fixture()
        var state = try fx.state()
        try state.registerProfile(directoryName: "Profile 2", displayName: "Personal clone", copyingFrom: "Default")
        try state.write()

        let reloaded = try fx.state()
        let entry = try XCTUnwrap(reloaded.infoCache["Profile 2"])
        XCTAssertEqual(entry["name"] as? String, "Personal clone")
        XCTAssertEqual(entry["is_using_default_name"] as? Bool, false)
        XCTAssertEqual(entry["avatar_icon"] as? String, "chrome://theme/IDR_PROFILE_AVATAR_26")
        XCTAssertNotNil(entry["edge_unknown_key"])
        XCTAssertEqual(reloaded.profilesOrder, ["Default", "Profile 1", "Profile 2"])
        // Other sections and the source entry are untouched.
        XCTAssertEqual(reloaded.infoCache["Default"]?["name"] as? String, "Personal")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: reloaded.fileURL)) as? [String: Any])
        XCTAssertNotNil(root["browser"])
        XCTAssertEqual((root["profile"] as? [String: Any])?["last_used"] as? String, "Default")
    }

    func testRegisterRefusesAnExistingProfile() throws {
        var state = try Fixture().state()
        XCTAssertThrowsError(try state.registerProfile(directoryName: "Profile 1", displayName: "X", copyingFrom: "Default"))
    }

    func testRenameProfile() throws {
        var state = try Fixture().state()
        state.renameProfile(directoryName: "Profile 1", to: "Clients")
        XCTAssertEqual(state.profiles.first { $0.directoryName == "Profile 1" }?.displayName, "Clients")
    }

    func testMalformedLocalState() throws {
        XCTAssertThrowsError(try LocalState(userDataURL: URL(fileURLWithPath: "/tmp"), data: Data("[1]".utf8)))
        XCTAssertThrowsError(try LocalState(userDataURL: URL(fileURLWithPath: "/tmp"), data: Data("not json".utf8)))
    }

    func testProfileNumber() {
        XCTAssertEqual(LocalState.profileNumber("Profile 12"), 12)
        XCTAssertNil(LocalState.profileNumber("Default"))
        XCTAssertNil(LocalState.profileNumber("Profile x"))
    }

    func testLocatesUserDataFolder() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        XCTAssertNil(Edge.locateUserData(in: base))
        let beta = base.appendingPathComponent("Microsoft Edge Beta")
        try FileManager.default.createDirectory(at: beta, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: beta.appendingPathComponent("Local State"))
        XCTAssertEqual(Edge.locateUserData(in: base)?.lastPathComponent, "Microsoft Edge Beta")
        XCTAssertEqual(Edge.channel(for: beta).bundleIdentifier, "com.microsoft.edgemac.Beta")
    }

    func testStaleSingletonLockIsIgnored() throws {
        let fx = try Fixture()
        let lock = fx.root.appendingPathComponent("SingletonLock").path
        // A pid that can't exist.
        try FileManager.default.createSymbolicLink(atPath: lock, withDestinationPath: "host-99999999")
        XCTAssertNil(Edge.singletonLockPID(userDataURL: fx.root))
        try FileManager.default.removeItem(atPath: lock)
        // Our own pid is alive.
        try FileManager.default.createSymbolicLink(atPath: lock, withDestinationPath: "host-\(getpid())")
        XCTAssertEqual(Edge.singletonLockPID(userDataURL: fx.root), getpid())
    }
}
