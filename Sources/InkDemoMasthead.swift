import AppKit
import SwiftUI

/// The top of the Live Ink tab: the top of a MacBook's lid, its screen lit and casting its light round
/// it, playing `InkDemoScript`. The camera moves in on what the pointer circles and out as it moves on;
/// with Reduce Motion it cuts between the same framings, dissolving.
struct InkDemoMasthead: View {
    static let size = CGSize(width: 440, height: 286)
    static let lid = CGRect(x: 8, y: 10, width: 424, height: 300)
    static let bezel: CGFloat = 10
    static var screen: CGRect {
        let width = lid.width - 2 * bezel
        return CGRect(x: lid.minX + bezel, y: lid.minY + bezel, width: width,
                      height: width * InkDemoDesktop.size.height / InkDemoDesktop.size.width)
    }
    /// How long a cut dissolves, with Reduce Motion. A dissolve is not motion, so it keeps its length.
    static let dissolve: Double = 0.35

    @StateObject private var player = InkDemoPlayer(width: InkDemoMasthead.screen.width)
    @ObservedObject private var settings = Settings.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            glow
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(white: 0.04))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color(white: 0.55).opacity(0.7), lineWidth: 1.2))
                .frame(width: Self.lid.width, height: Self.lid.height)
                .offset(x: Self.lid.minX, y: Self.lid.minY)
            screen
                .frame(width: Self.screen.width, height: Self.screen.height)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .offset(x: Self.screen.minX, y: Self.screen.minY)
            UnevenRoundedRectangle(bottomLeadingRadius: 6, bottomTrailingRadius: 6, style: .continuous)
                .fill(Color(white: 0.04))
                .frame(width: 54, height: 11)
                .offset(x: Self.screen.midX - 27, y: Self.screen.minY)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipped()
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
        LinearGradient(colors: [Color(red: 0.35, green: 0.3, blue: 0.95), Color(red: 0.75, green: 0.4, blue: 0.7),
                                Color(red: 1, green: 0.6, blue: 0.45)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .frame(width: Self.lid.width - 20, height: Self.lid.height - 40)
            .blur(radius: 28)
            .opacity(colorScheme == .dark ? 0.55 : 0.3)
            .offset(x: Self.lid.minX + 10, y: Self.lid.minY + 10)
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
