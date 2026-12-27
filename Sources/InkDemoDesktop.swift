import SwiftUI

/// The small Mac the demo plays on: a wallpaper, the menu bar, and a browser window whose page is the
/// sky (`InkDemoPicture` draws the page over it). Drawn in desktop points and scaled to the screen.
struct InkDemoDesktop: View, Equatable {
    nonisolated static let size = CGSize(width: 1200, height: 776)
    static let menuBarHeight: CGFloat = 36
    static let titleBarHeight: CGFloat = 52
    static let window = CGRect(x: 30, y: 52, width: 1140, height: 712)
    @MainActor static var windowCorner: CGFloat { InkDemoCorners.window }
    static let address = "localhost:3000/whale"

    var body: some View {
        ZStack(alignment: .topLeading) {
            InkDemoWallpaperView()
            BrowserWindow()
                .frame(width: Self.window.width, height: Self.window.height)
                .offset(x: Self.window.minX, y: Self.window.minY)
            MenuBar(appName: "Safari")
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipped()
    }
}

/// The small Mac's wallpaper, its cells scaled up without smoothing, filling whatever frame it is given.
struct InkDemoWallpaperView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let image = InkDemoWallpaper.shown.image(dark: colorScheme == .dark) {
            Image(decorative: image, scale: 1).interpolation(.none).resizable()
        }
    }
}

private struct MenuBar: View {
    let appName: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 22) {
            Image(systemName: "apple.logo").font(.system(size: 17, weight: .medium))
            Text(appName).font(.system(size: 16, weight: .bold))
            ForEach(["File", "Edit", "View", "Window"], id: \.self) { Text($0).font(.system(size: 16)) }
            Spacer()
            Image(systemName: "wifi").font(.system(size: 16, weight: .medium))
            Image(systemName: "battery.75percent").font(.system(size: 17))
            Text("Fri 9:41").font(.system(size: 16, weight: .medium))
        }
        .foregroundStyle(InkDemoWallpaper.shown.isLight(dark: colorScheme == .dark) ? Color.black.opacity(0.85) : .white)
        .padding(.horizontal, 22)
        .frame(width: InkDemoDesktop.size.width, height: InkDemoDesktop.menuBarHeight)
        .background(colorScheme == .dark ? Color.black.opacity(0.32) : Color.white.opacity(0.18))
    }
}

/// The browser's frame: its title bar with the three buttons and the address, its corners and its
/// shadow. Its page is left in the night sky's colour for the picture to cover.
private struct BrowserWindow: View {
    @Environment(\.colorScheme) private var colorScheme
    private var dark: Bool { colorScheme == .dark }

    /// The address field: a capsule, as Safari's is on macOS 26, or today's rounded rectangle.
    private var addressShape: AnyShape {
        InkDemoCorners.shown == .new ? AnyShape(Capsule(style: .continuous)) : AnyShape(RoundedRectangle(cornerRadius: 8))
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 9) {
                    ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18),
                             Color(red: 0.16, green: 0.78, blue: 0.25)], id: \.self) { color in
                        Circle().fill(color).frame(width: 14, height: 14)
                    }
                    Spacer()
                }
                .padding(.leading, 20)
                Text(InkDemoDesktop.address)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .frame(width: 330, height: 30)
                    .background(addressShape.fill(dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)))
            }
            .frame(height: InkDemoDesktop.titleBarHeight)
            .background(Color(white: dark ? 0.17 : 0.96))
            Color(white: Double(InkDemoSky.skyColor) / 255)
        }
        .clipShape(RoundedRectangle(cornerRadius: InkDemoDesktop.windowCorner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: InkDemoDesktop.windowCorner, style: .continuous).strokeBorder(Color.white.opacity(dark ? 0.2 : 0.5), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 36, y: 18)
    }
}
