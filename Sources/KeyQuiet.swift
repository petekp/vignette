import CoreGraphics
import Foundation

/// Tells a double tap from two capitals typed fast, where macOS reports no key presses to Vignette: from macOS 27.3
/// without the whole Accessibility permission. macOS still tells any app how long ago a key was last pressed, and how
/// many presses there have been, so a double tap counts only when no key was pressed for `seconds` before its first
/// tap, nor between the taps.
///
/// macOS 27.3 updates both answers twice a second, and dates a press up to half a second early. `seconds` is that delay
/// and that error together, and 50 ms for an update that comes late.
struct KeyQuiet {
    static let seconds: TimeInterval = 1.05

    private var pressesAtFirstTap: UInt32 = 0

    static var presses: UInt32 {
        CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown)
    }

    static var secondsSincePress: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown)
    }

    /// Whether a tap that came `sincePress` after the last key press may be a double tap's first.
    mutating func begins(sincePress: TimeInterval, presses: UInt32) -> Bool {
        pressesAtFirstTap = presses
        return sincePress >= Self.seconds
    }

    func continues(presses: UInt32) -> Bool { presses == pressesAtFirstTap }
}
