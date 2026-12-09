import Foundation

public enum GameWindowState: Sendable, Equatable { case opened, noWindow, noGameProcess, unknown }

public enum MissingWindowReport {
    public static func error(_ install: Installation, state: GameWindowState, installations: [Installation]) -> LauncherError {
        let what = state == .noGameProcess
            ? "Minecraft \(install.version) has no game process and no window after 2 minutes."
            : "Minecraft \(install.version) is running but has not opened a window after 2 minutes."
        let quit = "Quit it with the X next to Game running"
        guard install.usesUntestedVersion else {
            return LauncherError("GAME_NO_WINDOW", what, recovery: "\(quit), then press Play again.")
        }
        let untested = "\(install.version) is not tested on Mac yet."
        if let fallback = fallback(for: install, installations: installations) {
            let opened = fallback.windowOpenedAt != nil ? ": it opened a window on this Mac" : ""
            return LauncherError("GAME_NO_WINDOW", what, recovery: "\(untested) \(quit), then select \(fallback.version) under Installed versions\(opened).")
        }
        return LauncherError("GAME_NO_WINDOW", what, recovery: "\(untested) \(quit), then select or install the latest tested version, \(install.game.baseline).")
    }

    static func fallback(for install: Installation, installations: [Installation]) -> Installation? {
        let candidates = VersionAvailability.sorted(installations, game: install.game).filter {
            $0.id != install.id && $0.state == .ready && !$0.failedToOpenWindow
        }
        return candidates.first { $0.windowOpenedAt != nil } ?? candidates.first { !$0.usesUntestedVersion } ?? candidates.first
    }
}
