import AppKit
import SwiftUI

/// The top of the Live Ink tab: a lit screen, its light soft round it, playing `InkDemoScript`. The
/// camera moves in on what the pointer circles and out as it moves on; with Reduce Motion it cuts
/// between the same framings, dissolving. It is only a picture to the real pointer: it takes no
/// clicks and shows no cursor of its own.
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
    /// How long a cut dissolves, with Reduce Motion. A dissolve is not motion, so it keeps its length.
    static let dissolve: Double = 0.35

    @StateObject private var player = InkDemoPlayer(width: InkDemoMasthead.screen.width)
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
        .accessibilityValue("A pointer draws around part of an app and sends a note about it to an agent.")
        .accessibilityAddTraits(.isHeader)
        .onAppear { player.play() }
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
        let width = Self.screen.width, height = Self.screen.height
        let camera = player.camera
        let scale = width / InkDemoDesktop.size.width * camera.zoom
        return Color.black
            .overlay(alignment: .topLeading) {
                InkDemoDesktop(looks: player.looks, front: player.front)
                    .equatable()
                    .scaleEffect(scale, anchor: .topLeading)
                    .offset(x: width / 2 - camera.center.x * scale, y: height / 2 - camera.center.y * scale)
                    .id(player.cut)
                    .transition(.opacity)
            }
            .animation(Anim.spring(Self.dissolve), value: player.cut)
            .overlay(alignment: .topLeading) { SetupInkCanvas(stage: player.stage).allowsHitTesting(false) }
            .overlay {
                LinearGradient(colors: [.white.opacity(0.07), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.55, y: 0.6))
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .topLeading) { pointer }
            .overlay(alignment: .bottomLeading) { keys.padding(8) }
    }

    /// The arrow, at its true size, its tip where the script puts the pointer.
    private var pointer: some View {
        let arrow = NSCursor.arrow
        return Image(nsImage: arrow.image)
            .offset(x: player.pointer.x - arrow.hotSpot.x, y: player.pointer.y - arrow.hotSpot.y)
            .opacity(player.playing ? 1 : 0)
    }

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
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.black.opacity(0.35)))
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }

    private func key(_ glyph: String, down: Bool, light: Color?) -> some View {
        KeyboardKey(width: 22, height: 20, down: down, motion: settings.motionScale, inset: 0, light: light) {
            Text(glyph).font(.system(size: 11, weight: .medium))
        }
    }
}
