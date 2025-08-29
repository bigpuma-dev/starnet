// Models.swift

import SwiftUI

/// Represents the two players in the game.
enum PlayerID {
    case playerOne
    case playerTwo
}

/// Represents a single node on the game board.
struct Node: Identifiable, Hashable {
    let id: UUID = UUID()
    var position: CGPoint
    var owner: PlayerID? = nil
    var fortificationLevel: Int = 0 // 0 = not fortified
}

/// Represents a link between two nodes.
struct Link: Identifiable, Hashable {
    let id: UUID = UUID()
    var startNodeID: UUID
    var endNodeID: UUID
    var owner: PlayerID
}

/// Represents a player's state.
struct Player {
    var id: PlayerID
    var color: Color
    var homeNodeID: UUID
    var currency: Int = 5 // Starting currency
}
