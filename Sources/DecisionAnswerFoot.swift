import SwiftUI

/// What came of the answer a card's session has, as far as Vignette knows it.
enum DecisionProgress: Equatable {
    /// The session's turn that the answer started is running.
    case working(agent: String)
    case sentBack(agent: String, picture: URL)
}

/// Under the answer: what came of it, and the way to change it or keep it.
struct DecisionAnswerFoot: View {
    let isChanging: Bool
    let progress: DecisionProgress?
    let onShow: (URL) -> Void
    let onChange: () -> Void
    let onKeep: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let progress {
                line(progress).padding(.top, 8).padding(.horizontal, 2).padding(.bottom, 2)
                    .transition(.opacity)
            }
            QuietLink(words: isChanging ? "Keep my answer" : "Change answer", action: isChanging ? onKeep : onChange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func line(_ progress: DecisionProgress) -> some View {
        HStack(spacing: 8) {
            switch progress {
            case .working(let agent):
                WorkingDot().frame(width: 7, height: 7)
                Text("\(agent) is working on it")
            case .sentBack(let agent, let picture):
                SentBackThumbnail(picture: picture)
                Text("\(agent) sent a picture back")
                Spacer(minLength: 0)
                Button("Show") { onShow(picture) }.buttonStyle(.plain)
                    .foregroundStyle(DecisionOptions.accentWords(dark: dark))
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(.primary.opacity(0.8))
    }
}

private struct QuietLink: View {
    let words: String
    let action: () -> Void
    @State private var pointed = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Text(words).font(.system(size: 12))
                .foregroundStyle(pointed ? .primary : DecisionRailView.quiet(dark: colorScheme == .dark))
                .contentTransition(.opacity)
                .padding(.vertical, 4).padding(.horizontal, 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { pointed = $0 }
    }
}

private struct SentBackThumbnail: View {
    let picture: URL
    @State private var image: NSImage?
    @Environment(\.displayScale) private var scale

    private static let size = CGSize(width: 44, height: 28)
    private static let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)

    var body: some View {
        ZStack {
            Color.primary.opacity(0.08)
            if let image { Image(nsImage: image).resizable().scaledToFill() }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(Self.shape)
        .overlay(Self.shape.strokeBorder(Color.primary.opacity(0.3), lineWidth: 0.5))
        .accessibilityHidden(true)
        .onChange(of: picture, initial: true) {
            let asked = picture
            Thumbnailer.load(at: asked, maxPixel: Int(Self.size.width * scale * 2), space: nil) { loaded in
                if picture == asked { image = loaded }
            }
        }
    }
}

/// A dot that fades out and in while the agent works. Core Animation runs it, so the app draws nothing for it.
private struct WorkingDot: NSViewRepresentable {
    final class Dot: NSView {
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override var wantsUpdateLayer: Bool { true }

        override func updateLayer() {
            layer?.cornerRadius = bounds.height / 2
            layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            layer?.removeAnimation(forKey: "working")
            guard window != nil, Settings.shared.motionScale > 0 else { return }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0.35
            fade.duration = 0.9
            fade.autoreverses = true
            fade.repeatCount = .infinity
            layer?.add(fade, forKey: "working")
        }
    }

    func makeNSView(context: Context) -> Dot { Dot() }
    func updateNSView(_ view: Dot, context: Context) {}
}
