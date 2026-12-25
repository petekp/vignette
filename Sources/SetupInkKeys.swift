import CoreGraphics

/// The page's ⌃ and ⌥ caps, side by side.
enum SetupInkKeys {
    static let size: CGFloat = 24
    static let padding: CGFloat = 5

    static func width(height: CGFloat) -> CGFloat { height * 1.12 }
    static func spacing(height: CGFloat) -> CGFloat { height * 0.16 }
}
