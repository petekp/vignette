import SwiftUI

/// The parts' places inside their window's content, under the title bar, from `InkDemoDesktop.frame(of:)`.
@MainActor
private func placed(_ part: InkDemoScript.Part) -> CGRect {
    let window = InkDemoDesktop.window(part.app)
    return InkDemoDesktop.frame(of: part).offsetBy(dx: -window.minX, dy: -window.minY - InkDemoDesktop.titleBarHeight)
}

private extension View {
    /// Puts the view in `rect` of the content, its contents at the top left.
    func at(_ rect: CGRect) -> some View {
        frame(width: rect.width, height: rect.height, alignment: .topLeading).offset(x: rect.minX, y: rect.minY)
    }
}

private let accent = Color(red: 0.1, green: 0.42, blue: 0.96)
@MainActor
private var lookMotion: Animation { Anim.spring(0.5 * Settings.shared.motionScale, bounce: 0.15) }

/// The browser's page: a note-taking app's landing page, as a developer sees it on their own machine.
struct InkDemoWebPage: View {
    let looks: InkDemoScript.Looks

    static let headlines = ["Notes that keep up with everything you do", "Notes that keep up",
                            "Write it once. Find it fast.", "Every idea, in one place"]

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 26) {
                Label("Fieldnote", systemImage: "diamond.fill").font(.system(size: 18, weight: .bold)).labelStyle(.titleAndIcon)
                Spacer()
                ForEach(["Product", "Pricing", "Docs", "Sign in"], id: \.self) { Text($0).font(.system(size: 16)).foregroundStyle(.secondary) }
            }
            .at(CGRect(x: 48, y: 26, width: 604, height: 30))
            Text(Self.headlines[looks[.headline]])
                .font(.system(size: 44, weight: .bold))
                .lineLimit(2)
                .contentTransition(.opacity)
                .at(placed(.headline))
            Text("Capture, link and find every idea, from any device, without sorting a thing.")
                .font(.system(size: 19))
                .foregroundStyle(.secondary)
                .at(CGRect(x: 48, y: 216, width: 540, height: 56))
            StartButton(look: looks[.button]).at(placed(.button))
            HStack(spacing: 18) {
                Plan(name: "Free", price: "$0", detail: "For one person")
                Plan(name: "Plus", price: "$8", detail: "Unlimited notes")
                Plan(name: "Team", price: "$14", detail: "Shared spaces")
            }
            .at(CGRect(x: 48, y: 372, width: 604, height: 128))
        }
        .foregroundStyle(Color(white: 0.1))
        .animation(lookMotion, value: looks)
    }
}

private struct StartButton: View {
    let look: Int

    var body: some View {
        let words = look == 2 ? "Start free →" : "Start free"
        Text(words)
            .font(.system(size: 18, weight: look == 0 ? .semibold : .bold))
            .foregroundStyle(look == 1 ? .white : look == 2 ? Color(white: 0.15) : accent)
            .padding(.horizontal, look == 0 ? 0 : 24)
            .frame(height: 50)
            .background {
                switch look {
                case 1: RoundedRectangle(cornerRadius: 12, style: .continuous).fill(accent)
                case 2: Capsule().fill(Color(white: 0.88))
                case 3: RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(accent, lineWidth: 2)
                default: Color.clear
                }
            }
            .fixedSize()
    }
}

private struct Plan: View {
    let name: String
    let price: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.system(size: 16)).foregroundStyle(.secondary)
            Text(price).font(.system(size: 26, weight: .bold))
            Text(detail).font(.system(size: 15)).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.black.opacity(0.1), lineWidth: 1.5))
    }
}

/// The native app: the same product's dashboard, in dark.
struct InkDemoDashboard: View {
    let looks: InkDemoScript.Looks

    var body: some View {
        ZStack(alignment: .topLeading) {
            Tile { Figure(look: looks[.figure]) }.at(placed(.figure))
            Tile {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Active").font(.system(size: 15)).foregroundStyle(.secondary)
                    Text("8.2k").font(.system(size: 26, weight: .semibold))
                }
            }
            .at(CGRect(x: 232, y: 24, width: 196, height: 104))
            Tile {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Weekly signups").font(.system(size: 15)).foregroundStyle(.secondary)
                    Chart(look: looks[.chart]).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .at(placed(.chart))
        }
        .foregroundStyle(.white)
        .animation(lookMotion, value: looks)
    }
}

private struct Tile<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.07)))
    }
}

private let green = Color(red: 0.2, green: 0.82, blue: 0.45)

private struct Figure: View {
    let look: Int

    var body: some View {
        switch look {
        case 1:
            VStack(alignment: .leading, spacing: 2) {
                Text("1,284").font(.system(size: 46, weight: .bold))
                Text("signups this week").font(.system(size: 14)).foregroundStyle(.secondary)
            }
        case 2:
            VStack(alignment: .leading, spacing: 6) {
                Text("Signups this week").font(.system(size: 15)).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("1,284").font(.system(size: 30, weight: .semibold))
                    Label("12%", systemImage: "arrow.up.right").font(.system(size: 16, weight: .semibold)).foregroundStyle(green)
                }
            }
        case 3:
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.12), lineWidth: 8)
                    Circle().trim(from: 0, to: 0.64).stroke(accent, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
                }
                .frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 2) {
                    Text("1,284").font(.system(size: 26, weight: .semibold))
                    Text("of 2,000").font(.system(size: 14)).foregroundStyle(.secondary)
                }
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                Text("Signups this week").font(.system(size: 15)).foregroundStyle(.secondary)
                Text("1,284").font(.system(size: 26, weight: .semibold))
            }
        }
    }
}

/// The week's signups as bars, a line, an area or dots.
private struct Chart: View {
    let look: Int

    static let values: [CGFloat] = [0.34, 0.5, 0.44, 0.66, 0.58, 0.82, 0.74, 0.96]

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let points = Self.values.indices.map { index in
                CGPoint(x: size.width * (CGFloat(index) + 0.5) / CGFloat(Self.values.count), y: size.height * (1 - Self.values[index]))
            }
            ZStack {
                ForEach(1..<4) { row in
                    Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1).position(x: size.width / 2, y: size.height * CGFloat(row) / 4)
                }
                switch look {
                case 1, 2:
                    if look == 2 {
                        area(points, size).fill(LinearGradient(colors: [accent.opacity(0.55), accent.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                    }
                    line(points).stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                case 3:
                    ForEach(points.indices, id: \.self) { index in
                        Circle().fill(accent).frame(width: 16, height: 16).position(points[index])
                    }
                default:
                    ForEach(points.indices, id: \.self) { index in
                        let width = size.width / CGFloat(Self.values.count) * 0.6
                        RoundedRectangle(cornerRadius: 4, style: .continuous).fill(accent)
                            .frame(width: width, height: size.height - points[index].y)
                            .position(x: points[index].x, y: (size.height + points[index].y) / 2)
                    }
                }
            }
            .transition(.opacity)
        }
    }

    private func line(_ points: [CGPoint]) -> Path {
        Path { path in path.addLines(points) }
    }

    private func area(_ points: [CGPoint], _ size: CGSize) -> Path {
        Path { path in
            guard let first = points.first, let last = points.last else { return }
            path.move(to: CGPoint(x: first.x, y: size.height))
            path.addLines(points)
            path.addLine(to: CGPoint(x: last.x, y: size.height))
            path.closeSubpath()
        }
    }
}
