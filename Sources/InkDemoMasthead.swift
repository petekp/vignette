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
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("Live Ink")
        .accessibilityValue("A pointer pins three comments on a night sky in a browser, and the sky answers each: "
            + "the stars gather into a whale, the star Mira brightens, and a galaxy opens in a window.")
        .accessibilityAddTraits(.isHeader)
        .onAppear {
            player.agent = agent
            player.play()
        }
        .onChange(of: agent) { player.agent = agent }
        .onDisappear { player.stop() }
        .onChange(of: settings.motionScale) { player.refreshPlaying() }
        .onChange(of: settings.reduceMotion) { player.refreshPlaying() }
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
            .overlay(alignment: .bottomLeading) {
                let window = InkDemoDesktop.window, height = InkDemoDesktop.size.height
                keys.padding(.leading, (window.minX * scale + Self.keysInset).rounded())
                    .padding(.bottom, ((height - window.maxY) * scale + Self.keysInset).rounded())
            }
    }

    /// The keys' gap from the browser window's left and bottom edges.
    private static let keysInset: CGFloat = 8

    /// The chord's keys and Return, each going down as the hand presses it.
    private var keys: some View {
        let pair = settings.data.liveInkChordChoice.keys
        let ink = (SRGB(hex: settings.data.ui.inkGelLight) ?? SRGB(hex: UITweaks().inkGelLight)).map { Color(cgColor: $0.cgColor) }
        return HStack(spacing: 4) {
            ForEach(pair, id: \.glyph) { cap in
                key(cap.glyph, down: player.chordDown, light: ink)
            }
            key("↩", down: player.returnDown, light: ink)
        }
        .padding(4)
        // The sky's own colour, so no star shows through a key and reads as part of its symbol.
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(white: Double(InkDemoSky.skyColor) / 255)))
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }

    private func key(_ glyph: String, down: Bool, light: Color?) -> some View {
        KeyboardKey(width: 22, height: 20, down: down, motion: settings.motionScale, inset: 0, light: light) {
            Text(glyph).font(.system(size: 11, weight: .medium))
        }
    }
}
