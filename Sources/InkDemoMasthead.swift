import AppKit
import SwiftUI

/// Live ink's demo, at the top of the Live Ink tab and on setup's live ink page: a small Mac's screen,
/// its light soft round it, playing `InkDemoScript`. It is only a picture to the real pointer: it takes
/// no clicks, keys or focus and never changes the cursor.
struct InkDemoMasthead: View {
    /// Round the screen, the room its light spreads into, so nothing cuts the light off.
    static let glowRoom: CGFloat = 32
    static let glowBlur: CGFloat = 16
    static let cornerRadius: CGFloat = 12
    static var screen: CGRect {
        let width: CGFloat = 376
        return CGRect(x: glowRoom, y: glowRoom, width: width, height: (width * InkDemoDesktop.size.height / InkDemoDesktop.size.width).rounded())
    }
    static var size: CGSize { CGSize(width: screen.width + 2 * glowRoom, height: screen.height + 2 * glowRoom) }

    /// The agent the comments go to: Codex on a Mac where only Codex can answer.
    var agent = AgentClient.claude
    @StateObject private var player = InkDemoPlayer(screenWidth: InkDemoMasthead.screen.width)
    @ObservedObject private var settings = Settings.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            glow
            screen
                .frame(width: Self.screen.width, height: Self.screen.height)
                .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
                .offset(x: Self.screen.minX, y: Self.screen.minY)
            InkDemoKeysCanvas(view: player.keysView)
                .frame(width: Self.screen.width, height: Self.glowRoom)
                .offset(x: Self.screen.minX, y: Self.screen.maxY)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("Live Ink")
        .accessibilityValue("A pointer pins three comments on a rough sketch of a whale in a browser, and the drawing answers each: "
            + "stars fill the sketch in, its small tail grows into full flukes, and rows of waves roll out along the bottom.")
        .accessibilityAddTraits(.isHeader)
        .whileShown {
            player.agent = agent
            player.play()
        } stop: {
            player.stop()
        }
        .onChange(of: agent) { player.agent = agent }
        .onChange(of: settings.motionScale) { player.refreshPlaying() }
        .onChange(of: settings.reduceMotion) { player.refreshPlaying() }
        .onChange(of: settings.data.liveInkChordChoice) { player.placeKeys() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { note in
            guard let window = note.object as? NSWindow, window === player.stage.window else { return }
            player.refreshPlaying()
        }
    }

    /// The screen's light on what is round it: the wallpaper's colours, spread and soft.
    private var glow: some View {
        RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
            .fill(LinearGradient(colors: [Color(red: 0.35, green: 0.3, blue: 0.95), Color(red: 0.75, green: 0.4, blue: 0.7),
                                          Color(red: 1, green: 0.6, blue: 0.45)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: Self.screen.width, height: Self.screen.height)
            .blur(radius: Self.glowBlur)
            .opacity(colorScheme == .dark ? 0.7 : 0.45)
            .offset(x: Self.screen.minX, y: Self.screen.minY)
    }

    private var screen: some View {
        let scale = Self.screen.width / InkDemoDesktop.size.width
        return InkDemoDesktop()
            .equatable()
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: Self.screen.width, height: Self.screen.height, alignment: .topLeading)
            .overlay(alignment: .topLeading) { SetupInkCanvas(stage: player.stage).allowsHitTesting(false) }
    }
}
