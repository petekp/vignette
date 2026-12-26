import AppKit
import SwiftUI

/// The update the General tab offers. The updater writes it, and the masthead shows it.
@MainActor
final class UpdateOffer: ObservableObject {
    @Published var version: String?
    /// False while Sparkle can't start or bring forward an update, as during a background download.
    @Published var canInstall = true
    var install: () -> Void = {}
}

/// The top of the General tab: the menu bar icon's mark, and across from it the version, or the
/// button that opens the update window while an update is ready.
@MainActor
struct SettingsMasthead: View {
    @ObservedObject var offer: UpdateOffer
    var version = BuildInfo.current.version

    private static let markSize = CGSize(width: 49, height: 26)
    private static let mark: NSImage? = {
        // The class's bundle rather than the main one, so a test bundle that carries the file draws it too.
        let image = Bundle(for: UpdateOffer.self).url(forResource: "favicon", withExtension: "svg")
            .flatMap(NSImage.init(contentsOf:))
        image?.isTemplate = true
        image?.size = markSize
        return image
    }()

    var body: some View {
        HStack {
            if let mark = SettingsMasthead.mark {
                Image(nsImage: mark)
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .accessibilityLabel("\(Identity.name), version \(version)")
                    // A section header's contents read as headings, which this is not.
                    .accessibilityRemoveTraits(.isHeader)
            }
            Spacer()
            ZStack(alignment: .trailing) {
                if let update = offer.version {
                    Button("Update to \(update)") { offer.install() }
                        .buttonStyle(UpdateButtonStyle())
                        .disabled(!offer.canInstall)
                        .transition(.opacity)
                } else {
                    Text(version)
                        .font(.system(size: 11)).monospacedDigit()
                        .foregroundStyle(.secondary)
                        // The mark's label says the version.
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .animation(fade, value: offer.version)
        }
        .frame(height: SettingsMasthead.markSize.height)
        // The grouped form's own room under a header is 2 pt more than the masthead's 18.
        .padding(.bottom, -2)
    }

    private var fade: Animation? {
        let scale = Settings.shared.motionScale
        return scale > 0 ? Anim.spring(0.2 * scale) : nil
    }
}

/// A soft blue capsule that is lighter under the pointer and darker while pressed, which the
/// system's small bordered button does not do. Disabled, it is dimmed and does not respond.
struct UpdateButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Capsule(configuration: configuration)
    }

    private struct Capsule: View {
        let configuration: ButtonStyle.Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .medium)).monospacedDigit()
                .foregroundStyle(UpdateButtonStyle.text)
                .padding(.horizontal, 11)
                .frame(height: 22)
                .background(fill, in: SwiftUI.Capsule())
                .contentShape(SwiftUI.Capsule())
                .contentShape(.focusEffect, SwiftUI.Capsule())
                .opacity(isEnabled ? 1 : UpdateButtonStyle.disabledOpacity)
                .onHover { hovering = $0 }
        }

        private var fill: Color {
            guard isEnabled else { return UpdateButtonStyle.restFill }
            if configuration.isPressed { return UpdateButtonStyle.pressedFill }
            return hovering ? UpdateButtonStyle.hoverFill : UpdateButtonStyle.restFill
        }
    }

    static let disabledOpacity = 0.45
    static let text = color(light: 0x0047A8, dark: 0xCFE4FF)
    static let restFill = color(light: 0xCFDFF5, dark: 0x1F4470)
    static let hoverFill = color(light: 0xDCE8F8, dark: 0x28568D)
    static let pressedFill = color(light: 0xBDD3F2, dark: 0x1A3A60)

    private static func color(light: Int, dark: Int) -> Color {
        func srgb(_ hex: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        return Color(nsColor: NSColor(name: nil) { appearance in
            srgb(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        })
    }
}
