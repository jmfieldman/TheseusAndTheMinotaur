//
//  AppEnvironment.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// Process-wide facts the managers need, registered into the injection
/// container by the app's scene delegator (and by tests, with a temporary
/// directory). Managers read it in `init`.
public struct AppEnvironment: Sendable {
    /// Where level JSON files are read and written.
    public let levelsDirectory: URL
    /// The game's campaign folders (`Campaigns/<slug>/`), if any.
    public let campaignsDirectory: URL?

    public init(levelsDirectory: URL, campaignsDirectory: URL? = nil) {
        self.levelsDirectory = levelsDirectory
        self.campaignsDirectory = campaignsDirectory
    }

    /// The Info.plist key the editor uses to point at the repo's `Levels/`
    /// folder (set from `$(SRCROOT)` at build time).
    public static let levelsDirectoryInfoKey = "TheseusLevelsDirectory"

    /// The environment for the running app: the build-time levels folder if
    /// the Info.plist names one, otherwise `Documents/Levels`.
    public static func live(bundle: Bundle = .main) -> AppEnvironment {
        if let path = bundle.object(forInfoDictionaryKey: levelsDirectoryInfoKey) as? String, !path.isEmpty, !path.contains("$(") {
            return AppEnvironment(levelsDirectory: URL(fileURLWithPath: path, isDirectory: true))
        }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return AppEnvironment(levelsDirectory: documents.appendingPathComponent("Levels", isDirectory: true))
    }
}
