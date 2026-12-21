import SwiftUI

/// The simulated Mac the masthead's camera looks at: a wallpaper, the menu bar, a browser showing a web
/// page in light, and a native app's dashboard in dark. It is drawn at about three times the size it shows at when
/// the camera is out, so its words stay sharp when the camera is in. Each part a scene circles has a
/// fixed frame here, which the script reads (`frame(of:)`).
struct InkDemoDesktop: View, Equatable {
    nonisolated static let size = CGSize(width: 1200, height: 776)
    static let menuBarHeight: CGFloat = 36
    static let titleBarHeight: CGFloat = 52

    let looks: InkDemoScript.Looks
    /// The app in front, whose window is over the other's and whose name the menu bar shows.
    let front: InkDemoScript.App

    static func window(_ app: InkDemoScript.App) -> CGRect {
        switch app {
        case .browser: CGRect(x: 44, y: 78, width: 700, height: 600)
        case .stats: CGRect(x: 708, y: 148, width: 452, height: 520)
        }
    }

    /// Where `part` is drawn, in desktop points: inside its window, under the title bar.
    static func frame(of part: InkDemoScript.Part) -> CGRect {
        let window = window(part.app)
        let top = window.minY + titleBarHeight
        return switch part {
        case .headline: CGRect(x: window.minX + 48, y: top + 92, width: 560, height: 112)
        case .button: CGRect(x: window.minX + 48, y: top + 286, width: 170, height: 50)
        case .figure: CGRect(x: window.minX + 24, y: top + 24, width: 196, height: 104)
        case .chart: CGRect(x: window.minX + 24, y: top + 152, width: 404, height: 268)
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Wallpaper()
            ForEach(stacking, id: \.self) { app in
                AppWindow(app: app, isFront: app == front, looks: looks)
                    .frame(width: Self.window(app).width, height: Self.window(app).height)
                    .offset(x: Self.window(app).minX, y: Self.window(app).minY)
            }
            MenuBar(appName: front == .browser ? "Safari" : "Fieldnote Stats")
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .light)
        .animation(Anim.spring(0.45 * Settings.shared.motionScale), value: front)
    }

    /// Back to front.
    private var stacking: [InkDemoScript.App] { front == .browser ? [.stats, .browser] : [.browser, .stats] }
}

private struct Wallpaper: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.2, green: 0.16, blue: 0.48), Color(red: 0.55, green: 0.3, blue: 0.62),
                                    Color(red: 0.95, green: 0.55, blue: 0.42)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(red: 1, green: 0.72, blue: 0.5).opacity(0.55), .clear],
                           center: UnitPoint(x: 0.85, y: 0.95), startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Color(red: 0.35, green: 0.4, blue: 1).opacity(0.5), .clear],
                           center: UnitPoint(x: 0.1, y: 0.05), startRadius: 0, endRadius: 600)
        }
    }
}

private struct MenuBar: View {
    let appName: String

    var body: some View {
        HStack(spacing: 22) {
            Image(systemName: "apple.logo").font(.system(size: 17, weight: .medium))
            Text(appName).font(.system(size: 16, weight: .bold)).contentTransition(.opacity)
            ForEach(["File", "Edit", "View", "Window"], id: \.self) { Text($0).font(.system(size: 16)) }
            Spacer()
            Image(systemName: "wifi").font(.system(size: 16, weight: .medium))
            Image(systemName: "battery.75percent").font(.system(size: 17))
            Text("Fri 9:41").font(.system(size: 16, weight: .medium))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
        .frame(width: InkDemoDesktop.size.width, height: InkDemoDesktop.menuBarHeight)
        .background(.white.opacity(0.18))
    }
}

/// A window's frame: its title bar with the three buttons, its corners and its shadow. The window not
/// in front has its buttons grey, as a Mac's do.
private struct AppWindow: View {
    let app: InkDemoScript.App
    let isFront: Bool
    let looks: InkDemoScript.Looks

    private var dark: Bool { app == .stats }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 9) {
                    ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18),
                             Color(red: 0.16, green: 0.78, blue: 0.25)], id: \.self) { color in
                        Circle().fill(isFront ? color : Color.gray.opacity(0.45)).frame(width: 14, height: 14)
                    }
                    Spacer()
                }
                .padding(.leading, 20)
                if app == .browser {
                    Text("localhost:3000")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .frame(width: 330, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.06)))
                } else {
                    Text("Fieldnote Stats").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                }
            }
            .frame(height: InkDemoDesktop.titleBarHeight)
            .background(dark ? Color(white: 0.17) : Color(white: 0.96))
            Group {
                if app == .browser { InkDemoWebPage(looks: looks) } else { InkDemoDashboard(looks: looks) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(dark ? Color(white: 0.11) : .white)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(dark ? 0.12 : 0.5), lineWidth: 1))
        .shadow(color: .black.opacity(isFront ? 0.4 : 0.22), radius: isFront ? 36 : 18, y: isFront ? 18 : 8)
        .environment(\.colorScheme, dark ? .dark : .light)
    }
}
