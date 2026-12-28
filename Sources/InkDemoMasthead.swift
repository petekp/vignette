import AppKit
import SwiftUI

/// Live ink's demo, at the top of the Live Ink tab and on setup's live ink page: a small Mac's screen,
/// its light soft round it, playing `InkDemoScript`. It is only a picture to the real pointer: it takes
/// no clicks, keys or focus and never changes the cursor.
struct InkDemoMasthead: View {
    /// Round the screen, the room its light spreads into, so nothing cuts the light off.
    static let glowRoom: CGFloat = 32
    static let glowBlur: CGFloat = 16
    @MainActor static var cornerRadius: CGFloat { InkDemoCorners.screen }
    static var screen: CGRect {
        let width: CGFloat = 376
        return CGRect(x: glowRoom, y: glowRoom, width: width, height: (width * InkDemoDesktop.size.height / InkDemoDesktop.size.width).rounded())
    }
    static var size: CGSize { CGSize(width: screen.width + 2 * glowRoom, height: screen.height + 2 * glowRoom) }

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
            player.play()
        } stop: {
            player.stop()
        }
        .onChange(of: settings.motionScale) { player.refreshPlaying() }
        .onChange(of: settings.reduceMotion) { player.refreshPlaying() }
        .onChange(of: settings.data.liveInkChordChoice) { player.placeKeys() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { note in
            guard let window = note.object as? NSWindow, window === player.stage.window else { return }
            player.refreshPlaying()
        }
    }

    /// The screen's light on what is round it: the wallpaper itself, spread and soft.
    private var glow: some View {
        InkDemoGlow(dark: colorScheme == .dark)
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

/// The screen's light: its wallpaper, in the screen's shape, blurred, so the light takes the wallpaper's colours.
struct InkDemoGlow: View {
    let dark: Bool

    var body: some View {
        InkDemoWallpaperView()
            .frame(width: InkDemoMasthead.screen.width, height: InkDemoMasthead.screen.height)
            .clipShape(RoundedRectangle(cornerRadius: InkDemoMasthead.cornerRadius, style: .continuous))
            .blur(radius: InkDemoMasthead.glowBlur)
            .opacity(dark ? 0.7 : 0.45)
    }
}
