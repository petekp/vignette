import AppKit
import SwiftUI

/// The card beside System Settings that leads a person through giving the whole Accessibility
/// permission. It never takes the keys or brings Vignette forward, follows System Settings' window,
/// and goes when System Settings quits, when the person closes it, or once the permission is whole.
/// Setup closes it as it comes forward, since its own page shows the grant.
@MainActor
final class AccessibilityGuide {
    static let shared = AccessibilityGuide()

    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let host = FirstMouseHost(rootView: AccessibilityGuideCard(step: .add) {})
    private var watch: Task<Void, Never>?
    private var step: AccessibilityGuideStep?

    private init() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = host
    }

    /// Follows `settings`, which has just come up at the permission's list.
    func start(beside settings: NSRunningApplication) {
        guard AccessibilityPermission.current.isOptional else { return }
        watch?.cancel()
        step = nil
        Log.write("[accessibility] guide starts")
        watch = Task { @MainActor [weak self] in
            var looks = 0
            var grant = AccessibilityPermission.grant
            while !Task.isCancelled, !settings.isTerminated, let self {
                if looks % Self.looksPerGrant == 0 { grant = AccessibilityPermission.grant }
                looks += 1
                self.look(at: settings.processIdentifier, grant: grant)
                if grant == .whole {
                    try? await Task.sleep(for: Self.doneStays)
                    break
                }
                try? await Task.sleep(for: Self.lookEvery)
            }
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func stop() {
        watch?.cancel()
        watch = nil
        guard step != nil else { return }
        step = nil
        Log.write("[accessibility] guide ends")
        fade(to: 0)
    }

    private static let lookEvery: Duration = .milliseconds(100)
    /// The grant asks another process, so it is read less often than the windows.
    private static let looksPerGrant = 5
    private static let doneStays: Duration = .seconds(3)

    private func look(at pid: pid_t, grant: AccessibilityPermission.Grant) {
        let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        guard let windows = SystemSettingsWindows(of: pid, in: infos) else { return panel.orderOut(nil) }
        show(AccessibilityGuideStep(grant: grant, sheet: windows.sheet))
        place(beside: windows, in: infos)
    }

    private func show(_ next: AccessibilityGuideStep) {
        guard next != step else { return }
        let isFirst = step == nil
        step = next
        Log.write("[accessibility] guide step=\(next)")
        host.rootView = AccessibilityGuideCard(step: next) { [weak self] in self?.stop() }
        if isFirst {
            panel.alphaValue = 0
            fade(to: 1)
        }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: "\(next.title). \(next.line)", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    /// Another app's window can cover the card as it covers System Settings, so the card is kept just above
    /// that window, and above setup's and Settings', instead of over everything.
    private func place(beside windows: SystemSettingsWindows, in infos: [[String: Any]]) {
        let settings = StateReport.flipped(windows.frame)
        let centre = CGPoint(x: settings.midX, y: settings.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(centre) }) ?? NSScreen.main else { return }
        let frame = Self.frame(of: host.fittingSize, beside: settings, on: screen.visibleFrame)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        let front = Self.front(of: infos, settings: windows.id, card: CGWindowID(clamping: panel.windowNumber))
        if !panel.isVisible || !front.isUnderCard { panel.order(.above, relativeTo: Int(front.window)) }
    }

    /// The front window among System Settings' and Vignette's own titled ones, and whether the card is already over it. A
    /// comment's windows have no title bar: over one of them, the card would cover the comment.
    private static func front(of infos: [[String: Any]], settings: CGWindowID, card: CGWindowID) -> (window: CGWindowID, isUnderCard: Bool) {
        let titled = Set(NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }.map { CGWindowID(clamping: $0.windowNumber) })
        var isUnderCard = false
        for info in infos {
            guard let id = info[kCGWindowNumber as String] as? CGWindowID else { continue }
            if id == card { isUnderCard = true } else if id == settings || titled.contains(id) { return (id, isUnderCard) }
        }
        return (settings, false)
    }

    private static let gap: CGFloat = 14
    /// Lines the card up with the pane below System Settings' title bar.
    private static let fromTop: CGFloat = 52

    /// Right of the window, or left of it where only that side has room. Where neither has, the card
    /// keeps to the screen's edge on the side with more room.
    static func frame(of size: CGSize, beside window: CGRect, on screen: CGRect) -> CGRect {
        let right = window.maxX + gap, left = window.minX - gap - size.width
        let roomRight = screen.maxX - window.maxX, roomLeft = window.minX - screen.minX
        let fitsRight = right + size.width <= screen.maxX, fitsLeft = left >= screen.minX
        let goesRight = fitsRight || (!fitsLeft && roomRight >= roomLeft)
        let x = goesRight ? min(right, screen.maxX - size.width) : max(left, screen.minX)
        let y = min(max(window.maxY - fromTop - size.height, screen.minY), screen.maxY - size.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: size).integral
    }

    private func fade(to alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2 * Settings.shared.fadeScale
            panel.animator().alphaValue = alpha
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.step == nil else { return }
                self.panel.orderOut(nil)
            }
        })
    }

    /// The card's close button takes the first press, as Vignette isn't the app in front.
    private final class FirstMouseHost: NSHostingView<AccessibilityGuideCard> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
