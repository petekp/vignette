import SwiftUI

// MARK: The page

/// Setup's live ink page: the demo, what live ink is, and which agent it asks.
struct LiveInkPage: View {
    /// Says which agent to ask, or why Claude cannot answer when neither can (`askLine`).
    @ObservedObject var responders: ResponderStatus
    @ObservedObject private var settings = Settings.shared
    @StateObject private var held = HeldModifiers()

    var body: some View {
        VStack(spacing: 0) {
            InkDemoMasthead(agent: responders.namedAgent)
            VStack(spacing: 10) {
                HStack(spacing: 0) {
                    Text("Hold ")
                    keys
                    Text(" and click anything on your screen.")
                }
                .font(.system(size: 15))
                Text(responders.askLine)
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 340)
                    .contentTransition(.opacity)
            }
            .animation(Anim.spring(0.5 * settings.motionScale), value: responders.askLine)
            .padding(.top, -InkDemoMasthead.glowRoom / 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { held.start() }
        .onDisappear { held.stop() }
    }

    /// The chord's keys, lit while the person holds them.
    private var keys: some View {
        let size = SetupInkKeys.size
        let pair = settings.data.liveInkChordChoice.keys
        return HStack(spacing: SetupInkKeys.spacing(height: size)) {
            ForEach(pair, id: \.glyph) { cap in
                key(cap.glyph, down: held.flags.contains(cap.flag), size: size)
            }
        }
        .padding(.horizontal, SetupInkKeys.padding)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pair.map(\.name).joined(separator: " and "))
    }

    /// A key, lit in the ink's colour while it is held.
    private func key(_ glyph: String, down: Bool, size: CGFloat) -> some View {
        let ink = (SRGB(hex: settings.data.ui.inkGelLight) ?? SRGB(hex: UITweaks().inkGelLight)!).cgColor
        return KeyboardKey(width: SetupInkKeys.width(height: size), height: size, down: down, motion: settings.motionScale, inset: 0, light: Color(cgColor: ink)) {
            Text(glyph).font(.system(size: size * 0.5, weight: .medium))
        }
    }
}
