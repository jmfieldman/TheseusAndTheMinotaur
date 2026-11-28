//
//  Level+RandomMechanics.swift
//  Copyright © 2026 Theseus.
//

import LevelModel

public extension Level {
    /// The newer mechanics, for picking which ones a random level gets.
    enum RandomMechanic: CaseIterable, Sendable {
        case pit
        case crumbling
        case ice
        case conveyor
        case teleporter
        case toggle
        case gate
        case groove
        case turnstile
        case rotor
        case movingFloor
    }

    /// A small valid random level with a few of the newer mechanics (each
    /// kept only if the level stays valid), for solver cross-checks.
    static func randomMechanics(seed: UInt64, mechanics: [RandomMechanic]? = nil, count: Int = 3) -> Level {
        var rng = FixtureRandom(seed: seed &* 31 &+ 7)
        let width = 5 + rng.below(2)
        let height = 4 + rng.below(2)
        var level = Level.random(
            width: width,
            height: height,
            density: 0.15 + Double(rng.below(3)) * 0.08,
            seed: seed,
            spikes: rng.below(3),
            plates: rng.chance(0.3) ? 1 : 0,
            medusas: rng.chance(0.3) ? 1 : 0,
        )
        let pool = mechanics ?? RandomMechanic.allCases
        func randomTile() -> Tile {
            Tile(x: rng.below(width), y: rng.below(height))
        }
        func randomInterior() -> Edge? {
            let edges = level.edges.interiorEdges
            return edges.isEmpty ? nil : edges[rng.below(edges.count)]
        }
        for _ in 0 ..< count {
            let kind = pool[rng.below(pool.count)]
            // A few tries per mechanic; keep the first that validates.
            for _ in 0 ..< 12 {
                var trial = level
                switch kind {
                case .pit:
                    trial.features[randomTile()] = .pit

                case .crumbling:
                    for _ in 0 ..< 1 + rng.below(2) {
                        let tile = randomTile()
                        if trial.features[tile].isEmpty {
                            trial.features[tile] = .crumbling
                        }
                    }

                case .ice:
                    let start = randomTile()
                    let direction = Direction.allCases[rng.below(4)]
                    var tile = start
                    for _ in 0 ..< 1 + rng.below(3) where trial.contains(tile) && trial.features[tile].isEmpty {
                        trial.features[tile] = .ice
                        tile = tile.moved(direction)
                    }

                case .conveyor:
                    trial.features.setConveyor(randomTile(), Direction.allCases[rng.below(4)])

                case .teleporter:
                    let a = randomTile()
                    let b = randomTile()
                    if trial.features[a].isEmpty, trial.features[b].isEmpty {
                        trial.features.pairTeleporters(a, b)
                    }

                case .toggle:
                    let group = 0
                    let a = randomTile()
                    trial.features.setTogglePlate(TogglePlate(tile: a, group: group, role: .a), at: a)
                    if rng.chance(0.5) {
                        let b = randomTile()
                        trial.features.setTogglePlate(TogglePlate(tile: b, group: group, role: .b), at: b)
                    }
                    for _ in 0 ..< 1 + rng.below(2) {
                        if let edge = randomInterior() {
                            trial.features.mechanisms.toggleLinks.append(ToggleLink(group: group, edge: edge, wallWhenA: rng.chance(0.5)))
                        }
                    }

                case .gate:
                    if let edge = randomInterior() {
                        trial.edges.setWall(edge, false)
                        trial.features.mechanisms.gates.append(EdgeRecord(edge))
                    }

                case .groove:
                    let direction: Direction = rng.chance(0.5) ? .east : .north
                    let length = 2 + rng.below(2)
                    trial.features.mechanisms.grooves.append(Groove(start: randomTile(), direction: direction, length: length, box: rng.below(length)))

                case .turnstile:
                    let pivot = Junction(x: 1 + rng.below(width - 1), y: 1 + rng.below(height - 1))
                    for arm in pivot.arms {
                        trial.edges.setWall(arm, false)
                    }
                    trial.features.mechanisms.turnstiles.append(Turnstile(pivot: pivot, arms: UInt8(1 + rng.below(15))))

                case .rotor:
                    let pivot = Junction(x: 2 + rng.below(max(1, width - 3)), y: 2 + rng.below(max(1, height - 3)))
                    trial.features.mechanisms.rotors.append(Rotor(pivot: pivot, clockwise: rng.chance(0.5)))

                case .movingFloor:
                    let start = randomTile()
                    let direction = Direction.allCases[rng.below(4)]
                    let path = (0 ..< 2 + rng.below(2)).map { Tile(x: start.x + direction.dx * $0, y: start.y + direction.dy * $0) }
                    for tile in path where trial.contains(tile) {
                        trial.features[tile] = .pit
                        for side in Direction.allCases where path.contains(tile.moved(side)) {
                            trial.edges.setWall(Edge(tile: tile, side: side), false)
                        }
                    }
                    trial.features.mechanisms.movingFloors.append(MovingFloor(path: path, loops: false, start: rng.below(2 * (path.count - 1))))
                }
                if trial.issues.isEmpty {
                    level = trial
                    break
                }
            }
        }
        return level
    }
}
