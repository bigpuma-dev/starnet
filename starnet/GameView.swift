// GameView.swift

import SwiftUI

struct GameView: View {
    @StateObject private var viewModel = GameViewModel()
    @State private var gameAreaSize: CGSize = .zero
    @State private var isPulsating = false

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                // ... (Top Info Bar is unchanged) ...
                HStack {
                    playerInfoView(for: viewModel.playerOne)
                    Spacer()
                    Text(viewModel.message)
                        .font(.headline)
                        .fontWeight(.bold)
                        .padding(.horizontal)
                        .animation(.easeInOut, value: viewModel.message)
                    Spacer()
                    playerInfoView(for: viewModel.playerTwo)
                }
                .padding()
                .background(Color.black.opacity(0.2))

                // Main Game Board
                GeometryReader { geo in
                    Canvas { context, size in
                        let attackable = viewModel.attackableNodes
                        
                        for link in viewModel.links {
                            drawLink(link, in: context)
                        }
                        
                        for node in viewModel.nodes {
                            let attackInfo = attackable.first(where: { $0.node.id == node.id })
                            drawNode(node, isAttackable: attackInfo != nil, cost: attackInfo?.cost, in: context)
                        }
                    }
                    .gesture(DragGesture(minimumDistance: 0).onEnded { value in
                        if let tappedNode = viewModel.nodes.first(where: { node in
                            viewModel.distance(from: node.position, to: value.location) < viewModel.homeNodeRadius
                        }) {
                            viewModel.handleNodeTap(nodeID: tappedNode.id)
                        }
                    })
                    .onAppear {
                        if gameAreaSize == .zero {
                            self.gameAreaSize = geo.size
                            viewModel.setupGame(in: geo.size)
                        }
                        withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                            isPulsating = true
                        }
                    }
                    .onChange(of: geo.size) { newSize in
                        self.gameAreaSize = newSize
                        viewModel.setupGame(in: newSize)
                    }
                }
                
                // --- UPDATED: Bottom Control Bar ---
                HStack {
                    // Left Buttons
                    HStack(spacing: 12) {
                        Button("Fortify") {
                            viewModel.fortifySelectedNode()
                        }
                        .buttonStyle(GameButtonStyle(color: .green))
                        .disabled(viewModel.selectedNodeID == nil)
                        .opacity(viewModel.selectedNodeID == nil ? 0.5 : 1.0)

                        Button("New Game") {
                            viewModel.setupGame(in: gameAreaSize)
                        }
                        .buttonStyle(GameButtonStyle())
                    }

                    Spacer()

                    // Center Button
                    Button("End Turn") {
                        viewModel.nextTurn()
                    }
                    .buttonStyle(GameButtonStyle(color: .cyan, isProminent: true))

                    Spacer()

                    // Right Buttons
                    HStack(spacing: 16) {
                        Button(action: viewModel.toggleMusicMute) {
                            Image(systemName: viewModel.isMusicMuted ? "music.note.slash.fill" : "music.note")
                        }
                        .buttonStyle(GameButtonStyle())

                        Button(action: viewModel.toggleSfxMute) {
                            Image(systemName: viewModel.isSfxMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        }
                        .buttonStyle(GameButtonStyle())
                    }
                }
                .padding()
                .background(Color.black.opacity(0.2))

            }
            .background(Color(red: 0.1, green: 0.1, blue: 0.2))
            .foregroundColor(.white)
            .ignoresSafeArea()
            
            gameOverOverlay()
        }
    }
    
    // ... (playerInfoView and gameOverOverlay are unchanged) ...
    @ViewBuilder
    private func playerInfoView(for player: Player) -> some View {
        VStack(alignment: .leading) {
            Text(player.id == .playerOne ? "Player 1" : "Player 2")
                .font(.title3).fontWeight(.bold).foregroundColor(player.color)
            Text("💰 \(player.currency)")
                .font(.headline)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.black.opacity(0.3))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(player.id == viewModel.currentPlayer ? player.color : Color.clear, lineWidth: 3)
                )
        )
        .animation(.easeInOut, value: viewModel.currentPlayer)
    }

    @ViewBuilder
    private func gameOverOverlay() -> some View {
        if case .gameOver(let winner) = viewModel.gameState {
            let winnerInfo = (winner == .playerOne) ? viewModel.playerOne : viewModel.playerTwo
            
            VStack(spacing: 20) {
                Text("GAME OVER")
                    .font(.system(size: 60, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
                
                Text("\(winnerInfo.id == .playerOne ? "Player 1" : "Player 2") Wins!")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundColor(winnerInfo.color)
                
                Button("Play Again") {
                    viewModel.setupGame(in: gameAreaSize)
                }
                .font(.title2)
                .buttonStyle(.borderedProminent)
                .tint(.green)
            }
            .padding(40)
            .background(.black.opacity(0.85))
            .cornerRadius(20)
            .shadow(color: .black.opacity(0.5), radius: 10, x: 0, y: 10)
            .transition(.scale.animation(.spring(response: 0.5, dampingFraction: 0.6)))
        }
    }


    // MARK: - Canvas Drawing Functions

    private func drawNode(_ node: Node, isAttackable: Bool, cost: Int?, in context: GraphicsContext) {
        let isHomeNode = node.id == viewModel.playerOne.homeNodeID || node.id == viewModel.playerTwo.homeNodeID
        let radius = isHomeNode ? viewModel.homeNodeRadius : viewModel.regularNodeRadius
        
        let rect = CGRect(x: node.position.x - radius, y: node.position.y - radius, width: radius * 2, height: radius * 2)
        let path = Path(ellipseIn: rect)
        
        if isAttackable {
            let pulseRadius = radius + (isPulsating ? 6 : 2)
            let pulseOpacity = isPulsating ? 1.0 : 0.5
            let pulseRect = CGRect(x: node.position.x - pulseRadius, y: node.position.y - pulseRadius, width: pulseRadius * 2, height: pulseRadius * 2)
            context.fill(Path(ellipseIn: pulseRect), with: .color(.yellow.opacity(pulseOpacity)))
        }
        
        let nodeColor: Color = node.owner.map {
            $0 == .playerOne ? viewModel.playerOne.color : viewModel.playerTwo.color
        } ?? .gray
        
        context.fill(path, with: .color(nodeColor))
        
        if node.fortificationLevel > 0 {
            for i in 1...node.fortificationLevel {
                let ringRadius = radius + CGFloat(i * 4)
                let ringRect = CGRect(x: node.position.x - ringRadius, y: node.position.y - ringRadius, width: ringRadius * 2, height: ringRadius * 2)
                context.stroke(Path(ellipseIn: ringRect), with: .color(.white.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
            }
        }
        
        if isHomeNode {
            context.stroke(path, with: .color(.white), lineWidth: 3)
        }
        
        if node.id == viewModel.selectedNodeID {
            let selectionPath = Path(ellipseIn: rect.insetBy(dx: -5, dy: -5))
            context.stroke(selectionPath, with: .color(.yellow), style: StrokeStyle(lineWidth: 3, dash: [5, 3]))
        }
        
        if isAttackable, let costValue = cost {
            let text = Text("💰\(costValue)").font(.caption2).bold().foregroundColor(.white)
            let textPosition = CGPoint(x: node.position.x, y: node.position.y - radius - 12)
            context.draw(text, at: textPosition, anchor: .center)
        }
    }

    private func drawLink(_ link: Link, in context: GraphicsContext) {
        guard let startNode = viewModel.nodes.first(where: { $0.id == link.startNodeID }),
              let endNode = viewModel.nodes.first(where: { $0.id == link.endNodeID }) else {
            return
        }

        var path = Path()
        path.move(to: startNode.position)
        path.addLine(to: endNode.position)

        let linkColor = (link.owner == .playerOne) ? viewModel.playerOne.color : viewModel.playerTwo.color
        context.stroke(path, with: .color(linkColor.opacity(0.8)), lineWidth: 5)
    }
}

// --- NEW: Custom Button Style for the game ---
struct GameButtonStyle: ButtonStyle {
    var color: Color = .gray
    var isProminent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(isProminent ? .bold : .regular))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .foregroundColor(.white)
            .background(
                isProminent ?
                    AnyView(color.opacity(configuration.isPressed ? 0.8 : 1.0)) :
                    AnyView(Color.black.opacity(configuration.isPressed ? 0.6 : 0.4))
            )
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isProminent ? Color.clear : color, lineWidth: 2)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeInOut(duration: 0.15), value: configuration.isPressed)
    }
}


// MARK: - Preview
struct GameView_Previews: PreviewProvider {
    static var previews: some View {
        GameView()
    }
}

