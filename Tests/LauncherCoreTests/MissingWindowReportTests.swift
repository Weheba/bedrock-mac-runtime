import XCTest
@testable import LauncherCore

final class MissingWindowReportTests: XCTestCase {
    func bedrock(_ version: String, opened: Date? = nil, missing: Date? = nil, state: InstallState = .ready) -> Installation {
        var install = Installation(game: .bedrock, version: version, path: URL(fileURLWithPath: "/fixture/\(version)"), bottle: "MinecraftMac-bedrock-\(version)", managed: true, state: state)
        install.experimental = version != GameDefinition.bedrock.baseline
        install.windowOpenedAt = opened; install.windowMissingAt = missing
        return install
    }

    func testUntestedVersionStillRunningPointsAtTheNewestVersionThatOpenedAWindow() {
        let broken = bedrock("1.26.7003.0")
        let working = bedrock("1.26.6501.0", opened: Date())
        let error = MissingWindowReport.error(broken, state: .noWindow, installations: [bedrock("1.26.5203.0"), working, broken])
        XCTAssertEqual(error.code, "GAME_NO_WINDOW")
        XCTAssertEqual(error.message, "Minecraft 1.26.7003.0 is running but has not opened a window after 2 minutes.")
        XCTAssertEqual(error.recovery, "1.26.7003.0 is not tested on Mac yet. Quit it with the X next to Game running, then select 1.26.6501.0 under Installed versions: it opened a window on this Mac.")
    }

    func testFallbackSkipsVersionsThatFailedAndPrefersOnesThatOpened() {
        let now = Date()
        let broken = bedrock("1.26.7003.0")
        let failed = bedrock("1.26.6501.0", opened: now.addingTimeInterval(-60), missing: now)
        let unseen = bedrock("1.26.6005.0")
        let opened = bedrock("1.26.5203.0", opened: now)
        XCTAssertEqual(MissingWindowReport.fallback(for: broken, installations: [broken, failed, unseen, opened])?.id, opened.id)
        XCTAssertEqual(MissingWindowReport.fallback(for: broken, installations: [broken, failed, unseen])?.id, unseen.id)
        XCTAssertNil(MissingWindowReport.fallback(for: broken, installations: [broken, failed, bedrock("1.26.6005.0", state: .failed)]))
        let tested = bedrock(GameDefinition.bedrock.baseline)
        XCTAssertEqual(MissingWindowReport.fallback(for: broken, installations: [bedrock("1.26.7100.0"), broken, tested])?.id, tested.id)
    }

    func testUntestedVersionWithoutAnyOtherVersionSuggestsTheTestedRelease() {
        let broken = bedrock("1.26.7003.0")
        let error = MissingWindowReport.error(broken, state: .noGameProcess, installations: [broken])
        XCTAssertEqual(error.message, "Minecraft 1.26.7003.0 has no game process and no window after 2 minutes.")
        XCTAssertEqual(error.recovery, "1.26.7003.0 is not tested on Mac yet. Quit it with the X next to Game running, then select or install the latest tested version, 1.26.5203.0.")
    }

    func testTestedVersionAsksForAnotherTry() {
        let tested = bedrock(GameDefinition.bedrock.baseline)
        XCTAssertEqual(MissingWindowReport.error(tested, state: .noWindow, installations: [tested]).recovery, "Quit it with the X next to Game running, then press Play again.")
        var missed = tested; missed.windowMissingAt = Date()
        XCTAssertFalse(missed.failedToOpenWindow)
    }

    func testWindowOutcomeIsKeptAndALaterWindowClearsTheFailure() async throws {
        let temporary = FileManager.default.temporaryDirectory.path
        let root = URL(fileURLWithPath: temporary.hasPrefix("/var/") ? "/private" + temporary : temporary).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let install = bedrock("1.26.7003.0")
        var database = LibraryDatabase(); database.installations = [install]
        try FileSafety.write(database, to: root.appendingPathComponent("library.json"))
        let store = try LibraryStore(root: root, runtimeTests: false, isGameRunning: { true })
        try await store.recordWindowDuringPlay(install.id, opened: false)
        var saved = await store.snapshot().installations[0]
        XCTAssertTrue(saved.failedToOpenWindow)
        try await Task.sleep(for: .milliseconds(10))
        try await store.recordWindowDuringPlay(install.id, opened: true)
        saved = await store.snapshot().installations[0]
        XCTAssertFalse(saved.failedToOpenWindow)
        XCTAssertNotNil(saved.windowMissingAt)
        let onDisk = try JSONDecoder().decode(LibraryDatabase.self, from: Data(contentsOf: root.appendingPathComponent("library.json")))
        XCTAssertNotNil(onDisk.installations[0].windowOpenedAt)
        XCTAssertFalse(onDisk.installations[0].failedToOpenWindow)
    }

    func testInstallationsSavedBeforeWindowTrackingStillDecode() throws {
        let install = bedrock("1.26.6501.0", opened: Date(), missing: Date())
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(install)) as! [String: Any]
        XCTAssertNotNil(object.removeValue(forKey: "windowOpenedAt")); XCTAssertNotNil(object.removeValue(forKey: "windowMissingAt"))
        let decoded = try JSONDecoder().decode(Installation.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(decoded.windowOpenedAt); XCTAssertFalse(decoded.failedToOpenWindow)
    }
}
