//
//  LevelValidation.swift
//  Copyright © 2026 Theseus.
//

/// A reason a level can't be played as authored.
public enum LevelIssue: Hashable, Sendable, CustomStringConvertible {
    case sizeOutOfRange(width: Int, height: Int)
    case unsupportedFormatVersion(Int)
    case entranceOutOfBounds
    case entranceNotOnBoundary
    case exitOutOfBounds
    case exitNotOnBoundary
    case entranceIsExit
    case minotaurOutOfBounds
    case minotaurOnEntrance
    case minotaurOnExit
    case featureOnEntrance
    case featureOnExit
    case featureGridMismatch
    case tooManyPlates(Int)
    case medusaWithoutWall(MedusaFace)
    case medusaOnDoor(MedusaFace)
    case medusaOnPlateLink(MedusaFace)
    case mechanism(MechanismIssue)

    public var description: String {
        switch self {
        case let .sizeOutOfRange(width, height):
            "Board size \(width)×\(height) is outside \(Level.minSide)–\(Level.maxSide)"
        case let .unsupportedFormatVersion(version):
            "Unsupported level format version \(version)"
        case .entranceOutOfBounds: "The entrance tile is outside the board"
        case .entranceNotOnBoundary: "The entrance door isn't on the boundary side of its tile"
        case .exitOutOfBounds: "The exit tile is outside the board"
        case .exitNotOnBoundary: "The exit door isn't on the boundary side of its tile"
        case .entranceIsExit: "The entrance and exit are the same tile"
        case .minotaurOutOfBounds: "The Minotaur starts outside the board"
        case .minotaurOnEntrance: "The Minotaur starts on Theseus's entrance tile"
        case .minotaurOnExit: "The Minotaur starts on the exit tile"
        case .featureOnEntrance: "The entrance tile can't hold spikes or other features"
        case .featureOnExit: "The exit tile can't hold spikes or other features"
        case .featureGridMismatch: "The feature grid doesn't match the board size"
        case let .tooManyPlates(count): "\(count) weight plates; at most \(Level.maxPlates) are allowed"
        case let .medusaWithoutWall(face): "The Medusa face at \(face.tile) has no wall on its \(face.side.name) side"
        case let .medusaOnDoor(face): "The Medusa face at \(face.tile) hangs on a door"
        case let .medusaOnPlateLink(face): "The Medusa face at \(face.tile) hangs on a plate's door or gate"
        case let .mechanism(issue): issue.description
        }
    }
}

public extension Level {
    /// The most weight plates a level may have (the rules engine indexes
    /// them in a byte table).
    static let maxPlates = 32

    /// Every rule the level breaks; empty when the level is playable.
    var issues: [LevelIssue] {
        var issues: [LevelIssue] = []
        if formatVersion > Self.currentFormatVersion {
            issues.append(.unsupportedFormatVersion(formatVersion))
        }
        let sizeRange = Self.minSide ... Self.maxSide
        if !sizeRange.contains(width) || !sizeRange.contains(height) {
            issues.append(.sizeOutOfRange(width: width, height: height))
        }
        if !contains(entrance.tile) {
            issues.append(.entranceOutOfBounds)
        } else if contains(entrance.tile.moved(entrance.side)) {
            issues.append(.entranceNotOnBoundary)
        }
        if !contains(exit.tile) {
            issues.append(.exitOutOfBounds)
        } else if contains(exit.tile.moved(exit.side)) {
            issues.append(.exitNotOnBoundary)
        }
        if entrance.tile == exit.tile {
            issues.append(.entranceIsExit)
        }
        if !contains(minotaurStart) {
            issues.append(.minotaurOutOfBounds)
        }
        if minotaurStart == entrance.tile {
            issues.append(.minotaurOnEntrance)
        }
        if minotaurStart == exit.tile {
            issues.append(.minotaurOnExit)
        }
        if features.width != width || features.height != height {
            issues.append(.featureGridMismatch)
        } else {
            if !features[entrance.tile].isEmpty {
                issues.append(.featureOnEntrance)
            }
            if !features[exit.tile].isEmpty {
                issues.append(.featureOnExit)
            }
            let plates = features.plates.count
            if plates > Self.maxPlates {
                issues.append(.tooManyPlates(plates))
            }
            for face in features.medusas {
                if Door(tile: face.tile, side: face.side) == entrance || Door(tile: face.tile, side: face.side) == exit {
                    issues.append(.medusaOnDoor(face))
                } else if !edges.hasWall(at: face.tile, side: face.side) {
                    issues.append(.medusaWithoutWall(face))
                } else if features.plate(linking: face.edge) != nil {
                    issues.append(.medusaOnPlateLink(face))
                }
            }
            issues += mechanismIssues.map(LevelIssue.mechanism)
        }
        return issues
    }

    var isValid: Bool {
        issues.isEmpty
    }
}
