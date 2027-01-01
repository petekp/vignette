import AppKit
import ScreenCaptureKit

extension LivePacket {
    /// The windows `idsOver` finds in `content`, but those the window list says cannot be seen.
    @MainActor
    static func windows(over window: SCWindow, in content: SCShareableContent) -> [SCWindow] {
        let own = ProcessInfo.processInfo.processIdentifier
        let ids = idsOver(Listed(window), among: content.windows.map(Listed.init), screens: content.displays.map(\.frame), own: own)
        let seen = Set(listed(WindowList.describe(ids), own: own).map(\.id))
        return content.windows.filter { seen.contains($0.windowID) }
    }

    /// Each of `windows` captured alone, with its frame. One that has closed since is left out.
    @MainActor
    static func captures(of windows: [SCWindow], scale: CGFloat) async -> [(image: CGImage, frame: CGRect)] {
        var captures: [(image: CGImage, frame: CGRect)] = []
        for window in windows {
            let filter = SCContentFilter(desktopIndependentWindow: window)
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration(window.frame, scale: scale))
            else { continue }
            captures.append((image, window.frame))
        }
        return captures
    }

    /// The window `id` as it is now, alone, so none of Vignette's overlays are in it, with its frame in
    /// global top-left points.
    static func capture(window id: CGWindowID) async throws -> (image: CGImage, frame: CGRect) {
        let content = try await shareableContent()
        guard let window = content.windows.first(where: { $0.windowID == id }) else {
            throw Failure(reason: "Vignette couldn't find the window.", detail: "no window \(id)")
        }
        let frame = window.frame
        let configuration = configuration(frame, scale: scale(at: CGPoint(x: frame.midX, y: frame.midY)))
        do {
            return (try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window),
                                                               configuration: configuration), frame)
        } catch {
            throw captureFailed(error)
        }
    }

    static func shareableContent() async throws -> SCShareableContent {
        guard CGPreflightScreenCaptureAccess() else {
            throw Failure(reason: "Live ink needs Screen Recording permission to see the screen.", detail: "screen-recording")
        }
        do {
            return try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        } catch {
            throw Failure(reason: "Vignette couldn't see the screen.", detail: "shareable content: \(error.localizedDescription)")
        }
    }

    /// The backing scale of the screen holding `point`, in global top-left points.
    static func scale(at point: CGPoint) -> CGFloat {
        StateReport.screen(at: point)?.backingScaleFactor ?? 2
    }

    /// A capture of `frame`'s size at `scale` pixels a point, without the cursor or a window's shadow.
    /// `source` is the part of a display to capture, in points from the display's top-left.
    static func configuration(_ frame: CGRect, scale: CGFloat, source: CGRect? = nil) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        if let source { configuration.sourceRect = source }
        configuration.width = max(1, Int((frame.width * scale).rounded()))
        configuration.height = max(1, Int((frame.height * scale).rounded()))
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        return configuration
    }

    static func captureFailed(_ error: Error) -> Failure {
        Failure(reason: "Vignette couldn't capture the window.", detail: "capture: \(error.localizedDescription)")
    }

    /// `window` alone, with `ink`, the person's marks on it, drawn in.
    @MainActor
    static func alone(_ window: SCWindow, ink: [Mark], plan: Plan.Alone, style: TextStyle, markStyle: MarkStyle) async throws -> Alone {
        let frame = window.frame
        let capture: CGImage
        do {
            capture = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window),
                                                                 configuration: configuration(frame, scale: scale(at: CGPoint(x: frame.midX, y: frame.midY))))
        } catch {
            throw captureFailed(error)
        }
        let picture = try await Task.detached(priority: .userInitiated) {
            try Alone.picture(of: ink, on: capture, frame: frame, style: style, markStyle: markStyle)
        }.value
        return Alone(window: plan.window, app: window.owningApplication?.applicationName, title: window.title, picture: picture,
                     ink: plan.ink, covered: plan.covered, outside: plan.outside, capture: capture, frame: frame, drawn: Set(ink.map(\.id)))
    }
}
