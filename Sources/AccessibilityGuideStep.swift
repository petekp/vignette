import CoreGraphics
import Foundation

/// A step of giving the whole Accessibility permission in System Settings, where macOS can also give
/// it for some apps alone (`AccessibilityPermission.isOptional`).
enum AccessibilityGuideStep: Hashable {
    case add, override, warnings
    /// The list Choose Apps opens can't give the whole permission.
    case leaveList
    /// macOS can't widen a permission given for some apps, so Vignette is taken off the list first.
    case remove
    case done

    /// What System Settings shows over its window: the question with Override System Protections and Choose Apps, the
    /// list Choose Apps opens, or the warnings.
    enum Sheet { case none, asks, listsApps, warns }

    init(grant: AccessibilityPermission.Grant, sheet: Sheet) {
        self = switch (grant, sheet) {
        case (.whole, _): .done
        case (.someApps, .listsApps), (.none, .listsApps): .leaveList
        case (.someApps, _): .remove
        case (.none, .none): .add
        case (.none, .asks): .override
        case (.none, .warns): .warnings
        }
    }

    /// Its place among the three steps of giving the permission.
    var number: Int? {
        switch self {
        case .add: 1
        case .override: 2
        case .warnings: 3
        case .leaveList, .remove, .done: nil
        }
    }

    var title: String {
        switch self {
        case .add: "Press + under the list, then pick \(Identity.name)"
        case .override: "Press Override System Protections"
        case .warnings: "Read each warning and press OK, then Allow"
        case .leaveList: "Press Done"
        case .remove: "Select \(Identity.name) in the list and press −"
        case .done: "That's everything"
        }
    }

    var line: String {
        switch self {
        case .add: "You can stop at any step. \(AccessibilityExtras.worksWithout)"
        case .override: "It's on the left. The blue button, Choose Apps, doesn't give enough."
        case .warnings: "Scroll down for the rest. They say what any app with this permission can do. macOS asks for your password last, and \(Identity.name) never sees it."
        case .leaveList: "This list is for picking some apps, and \(Identity.name) needs all of them. After this you can start again."
        case .remove: "\(AccessibilityExtras.onlySomeApps) After this you can add \(Identity.name) again."
        case .done: "\(Identity.name) has the whole permission."
        }
    }
}

/// System Settings' windows, as the window list gives them without Screen Recording.
struct SystemSettingsWindows: Equatable {
    static let bundleID = "com.apple.systempreferences"
    /// In global top-left points.
    let frame: CGRect
    let id: CGWindowID
    let sheet: AccessibilityGuideStep.Sheet

    /// nil while it has no window on the screen.
    init?(of pid: pid_t, in infos: [[String: Any]]) {
        let windows = infos.compactMap { info -> (id: CGWindowID, frame: CGRect)? in
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid, info[kCGWindowLayer as String] as? Int == 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID, let frame = WindowList.bounds(info),
                  frame.width > 60, frame.height > 60 else { return nil }
            return (id, frame)
        }
        guard let main = windows.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { return nil }
        frame = main.frame
        id = main.id
        let sheets = windows.filter { $0.id != main.id && main.frame.intersects($0.frame) }.map { Self.sheet(of: $0.frame.size) }
        sheet = sheets.first { $0 != .none } ?? .none
    }

    /// Only a sheet's size tells which it is: its title takes Screen Recording to read. On macOS 27.3 the question is
    /// 540 by 338 points and grows to 590 high for the warnings, and the list of apps is 460 wide. The window that asks
    /// for the password, 260 wide, comes over each of them and changes no step.
    private static func sheet(of size: CGSize) -> AccessibilityGuideStep.Sheet {
        if size.width < 360 { return .none }
        if size.width < 500 { return .listsApps }
        return size.height < 460 ? .asks : .warns
    }
}
