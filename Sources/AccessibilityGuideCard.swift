import SwiftUI

/// The card's contents: the step, a small drawing of what System Settings shows with the button to
/// press circled, and what to do.
struct AccessibilityGuideCard: View {
    static let width: CGFloat = 300
    let step: AccessibilityGuideStep
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            picture.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(step.title).font(.system(size: 15, weight: .semibold))
                Text(step.line).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .background { GlassShadeFill(shape) }
        .background(.regularMaterial, in: shape)
        .overlay { shape.strokeBorder(.primary.opacity(0.12)) }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 20, style: .continuous) }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 22, height: 22)
            if let number = step.number {
                Text("Step \(number) of 3").font(.system(size: 12)).foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    ForEach(1...3, id: \.self) { place in
                        Capsule().fill(place <= number ? Color.accentColor : Color.primary.opacity(0.18)).frame(width: 22, height: 4)
                    }
                }
                .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 20, height: 20).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Close")
        }
    }

    @ViewBuilder private var picture: some View {
        switch step {
        case .add:
            frame {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 18) {
                        Text("+").circled()
                        Text("−").opacity(0.4)
                    }
                    .font(.system(size: 16))
                    HStack(spacing: 6) {
                        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 16, height: 16)
                        Text(Identity.name)
                    }
                }
            }
        case .override:
            frame {
                HStack {
                    Text("Override System Protections").key().circled()
                    Spacer(minLength: 8)
                    Text("Choose Apps").key(blue: true)
                }
                .font(.system(size: 9))
            }
        case .warnings:
            frame {
                HStack {
                    Capsule().fill(.primary.opacity(0.18)).frame(width: 130, height: 6)
                    Spacer()
                    Text("OK").key().circled()
                }
            }
        case .leaveList:
            frame {
                HStack {
                    Spacer()
                    Text("Done").key(blue: true).circled()
                }
            }
        case .remove:
            frame {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 16, height: 16)
                        Text(Identity.name)
                        Spacer()
                    }
                    .padding(6).background(Color.accentColor.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                    HStack(spacing: 18) {
                        Text("+")
                        Text("−").circled()
                    }
                    .font(.system(size: 16)).padding(.leading, 6)
                }
            }
        case .done:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 34)).foregroundStyle(Color.installed)
                .frame(maxWidth: .infinity)
        }
    }

    private func frame(@ViewBuilder _ content: () -> some View) -> some View {
        content().font(.system(size: 11)).padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private extension View {
    /// The ring round the button to press.
    func circled() -> some View {
        overlay { Ellipse().stroke(Color.accentColor, lineWidth: 2.5).padding(.horizontal, -9).padding(.vertical, -6) }
            .padding(.horizontal, 5)
    }

    func key(blue: Bool = false) -> some View {
        padding(.horizontal, 7).padding(.vertical, 4)
            .background(blue ? Color.accentColor : Color.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
            .foregroundStyle(blue ? Color.white : Color.primary)
    }
}
