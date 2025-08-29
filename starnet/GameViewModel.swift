// GameViewModel.swift

import SwiftUI
import AVFoundation

@MainActor
class GameViewModel: NSObject, ObservableObject, AVAudioPlayerDelegate {
    // --- Game State Properties ---
    @Published var nodes: [Node] = []
    @Published var links: [Link] = []
    @Published var playerOne: Player
    @Published var playerTwo: Player
    @Published var currentPlayer: PlayerID = .playerOne
    @Published var message: String = "Player 1's Turn"
    @Published var gameState: GameState = .playing
    
    // --- UI Interaction State ---
    @Published var selectedNodeID: UUID? = nil
    
    // --- Game Constants ---
    let nodeCount = 100
    let homeNodeRadius: CGFloat = 10.0
    let regularNodeRadius: CGFloat = 8.0
    let maxLinkDistance: CGFloat = 90.0
    let neutralCaptureCost: Int = 3
    let opponentCaptureCost: Int = 7
    let friendlyLinkCost: Int = 3
    let baseFortificationCost: Int = 5
    let fortificationBonusCost: Int = 3
    
    // --- Audio Properties ---
    @Published var isMusicMuted: Bool = false
    @Published var isSfxMuted: Bool = false
    let musicDuckingVolume: Float = 0.2
    
    private var musicPlayer: AVAudioPlayer?
    private var sfxPlayer: AVAudioPlayer?
    private var sfxCache: [String: AVAudioPlayer] = [:]

    enum GameState {
        case playing
        case gameOver(winner: PlayerID)
    }
    
    var attackableNodes: [(node: Node, cost: Int)] {
        guard let startNodeID = selectedNodeID,
              let startNode = nodes.first(where: { $0.id == startNodeID }) else {
            return []
        }

        var results: [(node: Node, cost: Int)] = []

        for targetNode in nodes {
            if startNode.id == targetNode.id { continue }

            let linkExists = links.contains { link in
                (link.startNodeID == startNode.id && link.endNodeID == targetNode.id) ||
                (link.startNodeID == targetNode.id && link.endNodeID == startNode.id)
            }

            if !linkExists {
                if distance(from: startNode.position, to: targetNode.position) <= maxLinkDistance {
                    let cost = calculateCost(for: targetNode, from: startNode)
                    results.append((node: targetNode, cost: cost))
                }
            }
        }
        return results
    }

    override init() {
        self.playerOne = Player(id: .playerOne, color: .cyan, homeNodeID: UUID())
        self.playerTwo = Player(id: .playerTwo, color: .orange, homeNodeID: UUID())
        super.init()
        preloadSounds()
        updateGameMessage()
    }
    
    func setupGame(in size: CGSize) {
        gameState = .playing
        nodes = []
        links = []
        selectedNodeID = nil
        currentPlayer = .playerOne
        playerOne.currency = 5
        playerTwo.currency = 5

        generateNodes(in: size)

        guard nodes.count >= 2 else { return }

        nodes.sort { $0.position.x < $1.position.x }
        
        let player1HomeIndex = 0
        let player2HomeIndex = nodes.count - 1
        
        nodes[player1HomeIndex].owner = .playerOne
        nodes[player2HomeIndex].owner = .playerTwo
        playerOne.homeNodeID = nodes[player1HomeIndex].id
        playerTwo.homeNodeID = nodes[player2HomeIndex].id
        
        updateCurrencyForCurrentPlayer()
        
        updateGameMessage()
        playBackgroundMusic()
    }
    
    private func generateNodes(in size: CGSize) {
        var generatedNodes: [Node] = []
        let safeArea = CGRect(x: homeNodeRadius * 2, y: homeNodeRadius * 2,
                              width: size.width - homeNodeRadius * 4,
                              height: size.height - homeNodeRadius * 4)

        while generatedNodes.count < nodeCount {
            let randomPoint = CGPoint(
                x: CGFloat.random(in: safeArea.minX...safeArea.maxX),
                y: CGFloat.random(in: safeArea.minY...safeArea.maxY)
            )
            
            var isTooClose = false
            for node in generatedNodes {
                if distance(from: node.position, to: randomPoint) < homeNodeRadius * 3.5 {
                    isTooClose = true
                    break
                }
            }

            if !isTooClose {
                generatedNodes.append(Node(position: randomPoint))
            }
        }
        self.nodes = generatedNodes
    }


    // MARK: - User Interaction Logic

    func handleNodeTap(nodeID: UUID) {
        guard case .playing = gameState else { return }

        if selectedNodeID == nil {
            guard let tappedNode = nodes.first(where: { $0.id == nodeID }), tappedNode.owner == currentPlayer else { return }
            selectedNodeID = nodeID
            playSound(effect: "select.wav")
        } else {
            guard let startNodeID = selectedNodeID else { return }
            
            if startNodeID == nodeID {
                selectedNodeID = nil
                return
            }
            
            createLink(from: startNodeID, to: nodeID)
            selectedNodeID = nil
        }
        updateGameMessage()
    }
    
    func fortifySelectedNode() {
        guard case .playing = gameState else { return }
        guard let selectedNodeID = selectedNodeID else { return }
        
        var player: Player
        if currentPlayer == .playerOne {
            player = playerOne
        } else {
            player = playerTwo
        }
        
        guard let nodeIndex = nodes.firstIndex(where: { $0.id == selectedNodeID }) else { return }
        let nodeToFortify = nodes[nodeIndex]
        
        guard nodeToFortify.fortificationLevel < 2 else {
            message = "Node is already max fortified!"
            playSound(effect: "error.wav")
            return
        }
        
        let costToFortify = baseFortificationCost * (nodeToFortify.fortificationLevel + 1)
        
        guard player.currency >= costToFortify else {
            message = "Not enough to fortify! (\(costToFortify) needed)"
            playSound(effect: "error.wav")
            return
        }
        
        player.currency -= costToFortify
        nodes[nodeIndex].fortificationLevel += 1
        
        if currentPlayer == .playerOne {
            playerOne = player
        } else {
            playerTwo = player
        }
        
        playSound(effect: "fortify.wav")
        updateGameMessage()
    }
    
    private func createLink(from startNodeID: UUID, to endNodeID: UUID) {
        // --- BUG FIX: Check if a link already exists ---
        let linkExists = links.contains { link in
            (link.startNodeID == startNodeID && link.endNodeID == endNodeID) ||
            (link.startNodeID == endNodeID && link.endNodeID == startNodeID)
        }
        guard !linkExists else {
            // If the link exists, do nothing.
            return
        }

        guard let endIndex = nodes.firstIndex(where: { $0.id == endNodeID }) else { return }
        let targetNode = nodes[endIndex]
        
        guard let startNode = nodes.first(where: { $0.id == startNodeID }) else { return }
        guard startNode.owner == currentPlayer else { return }
        
        let linkDistance = distance(from: startNode.position, to: targetNode.position)
        guard linkDistance <= maxLinkDistance else {
            message = "Target node is too far away!"
            playSound(effect: "error.wav")
            return
        }

        var player = (currentPlayer == .playerOne) ? playerOne : playerTwo
        
        let cost = calculateCost(for: targetNode, from: startNode)
        
        guard player.currency >= cost else {
            message = "Not enough currency! (\(cost) needed)"
            playSound(effect: "error.wav")
            return
        }
        
        player.currency -= cost
        
        let newLink = Link(startNodeID: startNodeID, endNodeID: endNodeID, owner: currentPlayer)
        links.append(newLink)
        
        let previousOwner = targetNode.owner
        nodes[endIndex].owner = currentPlayer
        
        let opponent = (currentPlayer == .playerOne) ? playerTwo : playerOne
        if endNodeID == opponent.homeNodeID {
            for i in 0..<nodes.count {
                if nodes[i].owner == opponent.id {
                    nodes[i].owner = currentPlayer
                }
            }
            for i in 0..<links.count {
                if links[i].owner == opponent.id {
                    links[i].owner = currentPlayer
                }
            }
            gameState = .gameOver(winner: currentPlayer)
            message = "Player \(currentPlayer == .playerOne ? 1 : 2) WINS!"
            playSound(effect: "victory.wav")
            return
        }
        
        if currentPlayer == .playerOne {
            playerOne = player
        } else {
            playerTwo = player
        }
        
        if previousOwner == nil {
            playSound(effect: "place.wav")
        } else if previousOwner == opponent.id {
            playSound(effect: "capture_opponent.wav")
        } else {
            playSound(effect: "place.wav")
        }
        
        if let previousOwner = previousOwner, previousOwner != currentPlayer {
            checkForDisconnectedCaptures(by: currentPlayer, directCaptureNodeID: endNodeID)
        }
    }
    
    func nextTurn() {
        guard case .playing = gameState else { return }
        currentPlayer = (currentPlayer == .playerOne) ? .playerTwo : .playerOne
        selectedNodeID = nil
        updateCurrencyForCurrentPlayer()
        updateGameMessage()
    }
    
    private func updateCurrencyForCurrentPlayer() {
        if currentPlayer == .playerOne {
            let nodesOwned = nodes.filter { $0.owner == .playerOne }.count
            playerOne.currency += nodesOwned
        } else {
            let nodesOwned = nodes.filter { $0.owner == .playerTwo }.count
            playerTwo.currency += nodesOwned
        }
    }
    
    // MARK: - Pathfinding and Capture Logic
    
    private func calculateCost(for targetNode: Node, from startNode: Node) -> Int {
        let pathLength = findShortestPathLength(from: (currentPlayer == .playerOne ? playerOne.homeNodeID : playerTwo.homeNodeID), to: startNode.id, for: currentPlayer) ?? 0

        let opponent = (currentPlayer == .playerOne) ? playerTwo : playerOne
        let baseCost: Int

        if targetNode.owner == nil {
            baseCost = neutralCaptureCost
        } else if targetNode.owner == opponent.id {
            baseCost = opponentCaptureCost + (targetNode.fortificationLevel * fortificationBonusCost)
        } else {
            baseCost = friendlyLinkCost
        }

        return baseCost + pathLength
    }
    
    private func checkForDisconnectedCaptures(by capturingPlayer: PlayerID, directCaptureNodeID: UUID?) {
        guard let directCaptureID = directCaptureNodeID else { return }

        let opponent = (capturingPlayer == .playerOne) ? playerTwo : playerOne

        let orphanedNodeIDs = nodes
            .filter { $0.owner == opponent.id }
            .filter { findShortestPathLength(from: opponent.homeNodeID, to: $0.id, for: opponent.id) == nil }
            .map { $0.id }
        let orphanedSet = Set(orphanedNodeIDs)
        
        let allCapturedNodesSet = orphanedSet.union([directCaptureID])

        for nodeID in orphanedSet {
            if let index = nodes.firstIndex(where: { $0.id == nodeID }) {
                nodes[index].owner = capturingPlayer
            }
        }

        for i in (0..<links.count).reversed() {
            let link = links[i]
            if link.owner == opponent.id {
                let startIsCaptured = allCapturedNodesSet.contains(link.startNodeID)
                let endIsCaptured = allCapturedNodesSet.contains(link.endNodeID)

                if startIsCaptured && endIsCaptured {
                    links[i].owner = capturingPlayer
                }
                else if startIsCaptured || endIsCaptured {
                    links.remove(at: i)
                }
            }
        }
        
        if !orphanedNodeIDs.isEmpty {
            playSound(effect: "capture.wav")
            message = "Captured \(orphanedNodeIDs.count) nodes!"
        }
    }
    
    private func findShortestPathLength(from startNodeID: UUID, to endNodeID: UUID, for player: PlayerID) -> Int? {
        if startNodeID == endNodeID { return 0 }

        var queue: [(nodeID: UUID, length: Int)] = [(startNodeID, 0)]
        var visited: Set<UUID> = [startNodeID]
        var head = 0
        
        let nodeOwners = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0.owner) })

        while head < queue.count {
            let (currentNodeID, currentLength) = queue[head]
            head += 1

            let playerLinks = links.filter { $0.owner == player }
            for link in playerLinks {
                let neighborID: UUID?
                if link.startNodeID == currentNodeID {
                    neighborID = link.endNodeID
                } else if link.endNodeID == currentNodeID {
                    neighborID = link.startNodeID
                } else {
                    neighborID = nil
                }

                if let neighborID = neighborID {
                    if neighborID == endNodeID {
                        return currentLength + 1
                    }
                    
                    if !visited.contains(neighborID) && nodeOwners[neighborID] == player {
                        visited.insert(neighborID)
                        queue.append((neighborID, currentLength + 1))
                    }
                }
            }
        }
        return nil
    }

    func updateGameMessage() {
        let name = (currentPlayer == .playerOne) ? "Player 1" : "Player 2"
        let currency = (currentPlayer == .playerOne) ? playerOne.currency : playerTwo.currency
        message = "\(name)'s Turn | 💰 \(currency)"
    }
    
    func distance(from p1: CGPoint, to p2: CGPoint) -> CGFloat {
        return sqrt(pow(p2.x - p1.x, 2) + pow(p2.y - p1.y, 2))
    }
    
    private func distanceSq(from p1: CGPoint, to p2: CGPoint) -> CGFloat {
        return (p2.x - p1.x) * (p2.x - p1.x) + (p2.y - p1.y) * (p2.y - p1.y)
    }
    
    // MARK: - Audio
    
    func toggleMusicMute() {
        isMusicMuted.toggle()
        musicPlayer?.setVolume(isMusicMuted ? 0 : 1, fadeDuration: 0.2)
    }
    
    func toggleSfxMute() {
        isSfxMuted.toggle()
    }
    
    private func preloadSounds() {
        let soundFiles = ["select.wav", "place.wav", "capture.wav", "error.wav", "victory.wav", "capture_opponent.wav", "fortify.wav"]
        
        for file in soundFiles {
            guard let url = Bundle.main.url(forResource: file, withExtension: nil) else {
                print("Could not find sound file in bundle: \(file)")
                continue
            }
            do {
                let player = try AVAudioPlayer(contentsOf: url)
                player.prepareToPlay()
                sfxCache[file] = player
            } catch {
                print("Could not load and prepare sound file \(file): \(error)")
            }
        }
    }

    private func playBackgroundMusic() {
        guard let url = Bundle.main.url(forResource: "background.mp3", withExtension: nil) else {
            print("Background music file not found.")
            return
        }
        do {
            #if os(iOS)
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            #endif
            musicPlayer = try AVAudioPlayer(contentsOf: url)
            musicPlayer?.numberOfLoops = -1
            musicPlayer?.volume = isMusicMuted ? 0 : 1
            musicPlayer?.play()
        } catch {
            print("Error playing background music: \(error.localizedDescription)")
        }
    }
    
    private func playSound(effect: String) {
        guard sfxPlayer?.isPlaying != true else { return }
        guard !isSfxMuted else { return }
        
        guard let playerToPlay = sfxCache[effect] else {
            print("Sound effect \(effect) not found in cache.")
            return
        }
        
        musicPlayer?.setVolume(musicDuckingVolume, fadeDuration: 0.2)
        
        sfxPlayer = playerToPlay
        sfxPlayer?.delegate = self
        sfxPlayer?.play()
    }
    
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            self.musicPlayer?.setVolume(self.isMusicMuted ? 0 : 1, fadeDuration: 0.5)
        }
    }
}

