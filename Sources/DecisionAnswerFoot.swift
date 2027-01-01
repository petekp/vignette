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
            ChangeLink(isChanging: isChanging, action: isChanging ? onKeep : onChange)
                .padding(.top, progress == nil ? 6 : 0)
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
                    .foregroundStyle(DecisionRailView.accentWords(dark: dark))
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(.primary.opacity(0.8))
    }
}

private struct ChangeLink: View {
    let isChanging: Bool
    let action: () -> Void
    @State private var pointed = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .leading) {
                words("Change answer", show: !isChanging)
                words("Keep my answer", show: isChanging)
            }
            .padding(.vertical, 4).padding(.horizontal, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isChanging ? "Keep my answer" : "Change answer")
        .onHover { pointed = $0 }
    }

    private func words(_ text: String, show: Bool) -> some View {
        FadingWords(text: text, colour: pointed ? .primary : DecisionRailView.quiet(dark: colorScheme == .dark), show: show)
    }
}

/// The words that go are gone before the others come in, both while the list folds. The window server fades them.
private struct FadingWords: NSViewRepresentable {
    let text: String
    let colour: Color
    let show: Bool

    struct Words: View {
        let text: String
        let colour: Color

        var body: some View { Text(text).font(.system(size: 12)).foregroundStyle(colour).fixedSize() }
    }

    final class Host: NSHostingView<Words> {
        var show = true

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Host {
        let view = Host(rootView: Words(text: text, colour: colour))
        view.wantsLayer = true
        view.show = show
        view.layer?.opacity = show ? 1 : 0
        return view
    }

    func updateNSView(_ view: Host, context: Context) {
        view.rootView = Words(text: text, colour: colour)
        guard view.show != show, let layer = view.layer else { return }
        view.show = show
        let fold = Settings.shared.motionUI.relayoutDuration
        RailFade.play(layer, "opacity", from: show ? 0 : 1, to: show ? 1 : 0, duration: fold * (show ? 0.7 : 0.4), delay: show ? fold * 0.3 : 0) {
            layer.opacity = Float($0)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Host, context: Context) -> CGSize? { nsView.fittingSize }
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
