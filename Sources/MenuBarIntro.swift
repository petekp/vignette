import AppKit
import SwiftUI

/// The first run's introduction to the menu bar icon, played when setup closes. The setup window
/// flies into the icon and becomes a highlight behind it, a light crosses the highlight, the icon
/// pops, and a popover under it says what the icon is.
@MainActor
final class MenuBarIntro {
    static let popoverSeconds: TimeInterval = 5

    /// What the popover under the icon says after its title.
    enum Note {
        case shortcut(HotKeySpec)
        case text(String)
        /// A lead line and the things it introduces, one per line.
        case list(String, [String])
    }

    /// The menu bar's highlight behind a status item, which the glow copies: the item's whole
    /// frame, with corners measured at about 5 pt on macOS 15.
    static let highlightRadius: CGFloat = 5

    /// The part of the button around the icon, without the number beside it.
    var iconArea: (NSStatusBarButton) -> NSRect = { $0.bounds }
    private var flight: NSPanel?
    private var popover: NSPopover?
    private var monitors: [Any] = []
    private var timeout: Timer?
    private var shortcutFired: NSObjectProtocol?
    /// From a shortcut press that closed the popover until that press's own handling has run.
    private var pressClosedPopover = false
    private var finished: (() -> Void)?
    /// From `play` until the popover has gone.
    var isPlaying: Bool { finished != nil }

    /// Whether a person can see `button`. macOS still gives a status item a window when the bar
    /// has no room for it, under the notch or past the end of a crowded bar, and nothing is drawn.
    static func canSee(_ button: NSStatusBarButton) -> Bool {
        guard let window = button.window, window.isVisible, window.occlusionState.contains(.visible),
              let screen = window.screen, screen.frame.contains(window.frame) else { return false }
        // On a Mac with a notch, the bar's two usable parts are either side of it.
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return true }
        return [left, right].contains { $0.intersection(window.frame).width >= window.frame.width - 1 }
    }

    /// Covers `window` with a picture of itself and, once the picture is on screen, calls `close`
    /// and flies the picture into `button` over `duration`. `finished` runs when the popover has
    /// gone. With `duration` 0, or a window that cannot be drawn into a picture, the window just
    /// closes and the popover opens.
    func play(from window: NSWindow, into button: NSStatusBarButton, note: Note, duration: Double,
              close: @escaping () -> Void, finished: @escaping () -> Void) {
        if popover != nil || finished != nil { dismiss() }
        flight?.orderOut(nil)
        flight = nil
        self.finished = finished
        guard duration > 0 else {
            DispatchQueue.main.async {
                close()
                self.showPopover(note, on: button)
            }
            return
        }
        Self.picture(of: window) { [weak self] picture in
            guard let self else { return }
            guard let picture, let iconWindow = button.window, let screen = iconWindow.screen else {
                close()
                return self.showPopover(note, on: button)
            }
            self.fly(picture, of: window, into: button, iconWindow: iconWindow, screen: screen, note: note,
                     duration: duration, close: close)
        }
    }

    private func fly(_ picture: NSImage, of window: NSWindow, into button: NSStatusBarButton, iconWindow: NSWindow,
                     screen: NSScreen, note: Note, duration: Double, close: @escaping () -> Void) {
        let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        // Closing setup hands the focus back to the app before Vignette, and a panel that hid then
        // would take the picture with it.
        panel.hidesOnDeactivate = false
        // Above the menu bar, which the flight ends in.
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let host = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        host.wantsLayer = true
        panel.contentView = host

        let start = window.frame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        let icon = iconArea(button)
        let end = iconWindow.convertToScreen(button.convert(icon, to: nil)).offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        let layer = Self.cardLayer(picture, frame: start, scale: window.backingScaleFactor, appearance: window.effectiveAppearance)
        let strength = Settings.shared.motionUI.introFunnel
        let clock = FunnelClock()
        let flat = strength > 0 ? Self.flattened(layer, scale: window.backingScaleFactor, space: screen.colorSpace?.cgColorSpace) : nil
        if let flat {
            // SwiftUI's y runs down from the panel's top edge.
            let down = { (rect: NSRect) in NSRect(x: rect.minX, y: screen.frame.height - rect.maxY, width: rect.width, height: rect.height) }
            let view = NSHostingView(rootView: FunnelFlight(image: flat.image,
                                                            card: down(start.insetBy(dx: -flat.margin, dy: -flat.margin)),
                                                            icon: down(end), cardRadius: Self.windowCornerRadius + flat.margin,
                                                            progress: { clock.begin.map { min(1, max(0, (CACurrentMediaTime() - $0) / duration)) } ?? 0 }))
            view.frame = host.bounds
            host.addSubview(view)
        } else {
            host.layer?.addSublayer(layer)
        }
        panel.orderFrontRegardless()
        flight = panel

        // The window closes once its picture has been drawn over it: closed first, the window
        // server takes it down at once and the frames before the picture shows are empty. While
        // both are up, only the picture casts a shadow: the two together drew one twice as dark
        // for three frames.
        CATransaction.flush()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { window.hasShadow = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            close()
            let path = FlightPath(from: start, to: end, duration: duration, curve: FlightCurve(ui: Settings.shared.motionUI))
            let begin = CACurrentMediaTime()
            let motion = Settings.shared.motionScale
            let arrived: () -> Void = {
                self?.flight?.orderOut(nil)
                self?.flight = nil
                // The popover opens once the pop is under way, so the eye reaches the icon first.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12 * motion) { self?.showPopover(note, on: button) }
            }
            if flat != nil {
                clock.begin = begin
                // The last row is gone as it arrives. The panel goes three frames later, so a frame
                // drawn late still draws nothing rather than ending the pour a frame early.
                DispatchQueue.main.asyncAfter(deadline: .now() + path.arrival) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12 * motion) { self?.showPopover(note, on: button) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + path.arrival + 0.05) {
                    self?.flight?.orderOut(nil)
                    self?.flight = nil
                }
            } else {
                self?.fly(layer, along: path, from: begin, arrived: arrived)
            }
            // In the pour the glow comes up as the first row reaches the icon, already the icon's
            // width, since that is the width the pour's mouth has narrowed to.
            let firstRow = path.arrival * (1 - 0.6 * strength)
            Self.glow(behind: button, from: flat != nil ? end.width : path.width(at: path.handover),
                      at: begin + (flat != nil ? firstRow : path.handover), arrival: begin + path.arrival, motion: motion)
            Self.pop(button, about: icon, at: begin + path.arrival, motion: motion)
        }
    }

    private func closePopover() {
        timeout?.invalidate()
        timeout = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        shortcutFired.map(NotificationCenter.default.removeObserver)
        shortcutFired = nil
        popover?.close()
        popover = nil
    }

    /// Says `title` and `text` in the popover under `button`, without the flight, and it goes as
    /// the intro's does. Nothing while the intro plays, which names what is missing itself, or for a
    /// press that just closed a popover.
    func say(_ title: String, _ text: String, on button: NSStatusBarButton) {
        guard !isPlaying, !pressClosedPopover else { return }
        showPopover(.text(text), titled: title, on: button)
    }

    private func closedByPress() {
        pressClosedPopover = true
        DispatchQueue.main.async { [weak self] in self?.pressClosedPopover = false }
        dismiss()
    }

    func dismiss() {
        closePopover()
        let done = finished
        finished = nil
        done?()
    }

    // MARK: The popover

    private func showPopover(_ note: Note, titled title: String = "\(Identity.name) is in your menu bar",
                             on button: NSStatusBarButton) {
        closePopover()
        let popover = NSPopover()
        // Closed here rather than by AppKit: setup hands the focus back to the person's app as it
        // closes, and a transient popover in an app that is not active would not stay.
        popover.behavior = .applicationDefined
        popover.animates = Settings.shared.motionScale > 0
        popover.contentViewController = NSHostingController(rootView: MenuBarIntroNote(title: title, note: note))
        popover.show(relativeTo: iconArea(button), of: button, preferredEdge: .minY)
        if let content = popover.contentViewController?.view { GlassShadeView.shade(popoverOf: content)?.lightCover = GlassShade.lightCover }
        self.popover = popover
        let close: () -> Void = { [weak self] in MainActor.assumeIsolated { self?.dismiss() } }
        // A click on the icon opens its menu, which the popover would cover.
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        monitors = [NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak button] event in
            if event.window != nil, event.window === button?.window { close() }
            return event
        }].compactMap { $0 }
        // The shortcut doing what the popover describes is the person having read it.
        shortcutFired = NotificationCenter.default.addObserver(forName: .hotKeyFired, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.closedByPress() }
        }
        timeout = Timer.scheduledTimer(withTimeInterval: Self.popoverSeconds, repeats: false) { _ in close() }
    }
}
