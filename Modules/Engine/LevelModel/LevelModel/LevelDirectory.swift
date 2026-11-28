//
//  LevelDirectory.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// A folder of level files (the repo's `Levels/`), organised into optional
/// subfolders such as biomes. A level's id is unique across the whole tree;
/// its folder is only where the file lives. Each level's `.voxels` board sits
/// next to its JSON. Used by the level library, the voxel export and the
/// `theseus-level` command-line tool, so they all agree on the layout.
public struct LevelDirectory: Sendable {
    /// One level file found by ``scan()``.
    public struct File: Hashable, Sendable {
        /// The file name without extension (normally the level's id).
        public let name: String
        /// The subfolder, `/`-separated, relative to the root; `""` at the top.
        public let folder: String
        public let url: URL
    }

    /// Everything under the root: level files (sorted by folder, then name)
    /// and every subfolder, including empty ones (sorted).
    public struct Listing: Sendable {
        public var files: [File]
        public var folders: [String]
    }

    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// Subfolders nest at most this deep.
    public static let maxDepth = 4

    /// Walks the tree. Hidden files and folders are skipped.
    public func scan() -> Listing {
        var listing = Listing(files: [], folders: [])
        walk(root, folder: "", depth: 0, into: &listing)
        listing.files.sort(by: Self.precedes)
        listing.folders.sort { $0.localizedStandardCompare($1) == .orderedAscending }
        return listing
    }

    /// The folder's URL (the root for `""`).
    public func url(ofFolder folder: String) -> URL {
        folder.isEmpty ? root : root.appendingPathComponent(folder, isDirectory: true)
    }

    /// Where the level `id` lives (or would be saved) in `folder`.
    public func levelURL(id: String, folder: String) -> URL {
        url(ofFolder: folder).appendingPathComponent(id).appendingPathExtension(LevelCoding.fileExtension)
    }

    /// Folder paths: `/`-separated names of letters, digits, spaces, dashes
    /// and underscores, not starting with a dot or space, at most
    /// ``maxDepth`` deep. `""` is the top level.
    public static func isValidFolder(_ folder: String) -> Bool {
        if folder.isEmpty {
            return true
        }
        let parts = folder.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count <= maxDepth else {
            return false
        }

        return parts.allSatisfy { part in
            guard let first = part.first, first != ".", first != " ", part.count <= 64 else {
                return false
            }

            return part.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == " " }
        }
    }

    private func walk(_ directory: URL, folder: String, depth: Int, into listing: inout Listing) {
        let keys: [URLResourceKey] = [.isDirectoryKey]
        guard let children = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
            return
        }

        for child in children {
            let isDirectory = (try? child.resourceValues(forKeys: Set(keys)).isDirectory) ?? false
            if isDirectory {
                let name = child.lastPathComponent
                let path = folder.isEmpty ? name : folder + "/" + name
                guard depth + 1 <= Self.maxDepth, Self.isValidFolder(path) else {
                    continue
                }

                listing.folders.append(path)
                walk(child, folder: path, depth: depth + 1, into: &listing)
            } else if child.pathExtension == LevelCoding.fileExtension {
                listing.files.append(File(name: child.deletingPathExtension().lastPathComponent, folder: folder, url: child))
            }
        }
    }

    /// Top-level files first, then each folder in order; by name within one.
    private static func precedes(_ lhs: File, _ rhs: File) -> Bool {
        if lhs.folder != rhs.folder {
            if lhs.folder.isEmpty || rhs.folder.isEmpty {
                return lhs.folder.isEmpty
            }
            return lhs.folder.localizedStandardCompare(rhs.folder) == .orderedAscending
        }
        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }
}
