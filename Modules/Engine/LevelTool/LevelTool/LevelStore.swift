//
//  LevelStore.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel

/// The level folder the tool works on, with the same layout the editor uses
/// (`LevelDirectory`): ids unique across subfolders, `.voxels` boards beside
/// their levels.
struct LevelStore {
    /// A level file and where it lives.
    struct Located {
        var level: Level
        var url: URL
        /// The subfolder within the store; `""` at the top (or outside it).
        var folder: String
    }

    let root: URL
    let currentDirectory: URL

    var directory: LevelDirectory {
        LevelDirectory(root: root)
    }

    /// `--levels`, else `$THESEUS_LEVELS`, else the `Levels/` folder of the
    /// nearest enclosing repo checkout (a folder holding `Levels/` and
    /// `Modules/`), else `./Levels`.
    static func root(option: String?, environment: [String: String], currentDirectory: URL) -> URL {
        if let option {
            return URL(fileURLWithPath: option, relativeTo: currentDirectory).standardizedFileURL
        }
        if let path = environment["THESEUS_LEVELS"], !path.isEmpty {
            return URL(fileURLWithPath: path, relativeTo: currentDirectory).standardizedFileURL
        }
        var folder = currentDirectory.standardizedFileURL
        for _ in 0 ..< 12 {
            let levels = folder.appendingPathComponent("Levels", isDirectory: true)
            if isDirectory(levels), isDirectory(folder.appendingPathComponent("Modules", isDirectory: true)) {
                return levels
            }
            let parent = folder.deletingLastPathComponent()
            if parent.path == folder.path {
                break
            }
            folder = parent
        }
        return currentDirectory.appendingPathComponent("Levels", isDirectory: true).standardizedFileURL
    }

    /// Finds a level by id (anywhere in the store) or by file path.
    func locate(_ reference: String) throws(ToolError) -> Located {
        let url: URL
        if reference.hasSuffix(".\(LevelCoding.fileExtension)") || reference.contains("/") {
            url = URL(fileURLWithPath: reference, relativeTo: currentDirectory).standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw .failure("No level file at \(reference)")
            }
        } else {
            let matches = directory.scan().files.filter { $0.name == reference }
            guard let match = matches.first else {
                throw .failure("No level “\(reference)” in \(root.path)")
            }

            guard matches.count == 1 else {
                throw .failure("“\(reference)” is in more than one folder: \(matches.map { $0.folder.isEmpty ? "(top level)" : $0.folder }.joined(separator: ", "))")
            }

            url = match.url
        }
        return try Located(level: read(url), url: url, folder: folder(of: url))
    }

    /// Every level in the store (or in `folder` and its subfolders).
    func all(in folder: String? = nil) throws(ToolError) -> [Located] {
        var levels: [Located] = []
        for file in directory.scan().files {
            if let folder, !folder.isEmpty, file.folder != folder, !file.folder.hasPrefix(folder + "/") {
                continue
            }
            try levels.append(Located(level: read(file.url), url: file.url, folder: file.folder))
        }
        return levels
    }

    func ids() -> Set<String> {
        Set(directory.scan().files.map(\.name))
    }

    /// The first unused id `prefix-01`, `prefix-02`, ….
    func nextID(prefix: String, taken: Set<String>) -> String {
        var number = 1
        while true {
            let id = prefix + "-" + (number < 10 ? "0" : "") + String(number)
            if !taken.contains(id) {
                return id
            }
            number += 1
        }
    }

    func read(_ url: URL) throws(ToolError) -> Level {
        do {
            return try LevelCoding.decode(Data(contentsOf: url))
        } catch {
            throw .failure("Couldn't read \(url.path): \(error)")
        }
    }

    func write(_ level: Level, to url: URL) throws(ToolError) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try LevelCoding.encode(level).write(to: url, options: .atomic)
        } catch {
            throw .failure("Couldn't write \(url.path): \(error)")
        }
    }

    /// Where a new level `id` goes in `folder`; fails if the id is taken.
    func newURL(id: String, folder: String) throws(ToolError) -> URL {
        guard Self.isValidID(id) else {
            throw .usage("“\(id)” isn't a valid level id. Use lowercase letters, digits and dashes.")
        }

        guard LevelDirectory.isValidFolder(folder) else {
            throw .usage("“\(folder)” isn't a valid folder. Use letters, digits, spaces, dashes and underscores, / between levels.")
        }

        guard !ids().contains(id) else {
            throw .failure("A level “\(id)” already exists")
        }

        return directory.levelURL(id: id, folder: folder)
    }

    /// Moves a level file and its voxel board to another folder.
    func move(_ located: Located, to folder: String) throws(ToolError) -> URL {
        guard LevelDirectory.isValidFolder(folder) else {
            throw .usage("“\(folder)” isn't a valid folder")
        }

        let target = directory.levelURL(id: located.url.deletingPathExtension().lastPathComponent, folder: folder)
        guard target.standardizedFileURL != located.url.standardizedFileURL else {
            return target
        }

        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: located.url, to: target)
            let voxels = located.url.deletingPathExtension().appendingPathExtension("voxels")
            if FileManager.default.fileExists(atPath: voxels.path) {
                let movedVoxels = target.deletingPathExtension().appendingPathExtension("voxels")
                try? FileManager.default.removeItem(at: movedVoxels)
                try FileManager.default.moveItem(at: voxels, to: movedVoxels)
            }
        } catch {
            throw .failure("Couldn't move \(located.url.path): \(error)")
        }
        return target
    }

    /// Ids are file names: lowercase letters, digits and dashes (as the
    /// editor's library requires).
    static func isValidID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.allSatisfy { ($0.isLetter && $0.isLowercase) || $0.isNumber || $0 == "-" }
    }

    private func folder(of url: URL) -> String {
        let rootPath = root.standardizedFileURL.path + "/"
        let parent = url.deletingLastPathComponent().standardizedFileURL.path + "/"
        guard parent.hasPrefix(rootPath) else {
            return ""
        }

        return String(parent.dropFirst(rootPath.count).dropLast())
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
