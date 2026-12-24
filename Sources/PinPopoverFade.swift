import AppKit

/// Fades in the pin popover, on `Tween`'s spring.
@MainActor
enum PopoverFade {
    private static var running: [ObjectIdentifier: (view: NSView, tween: Tween)] = [:]

    /// Fades `view` to `alpha` over `duration`, or sets it at once when that is 0 or the view is not on
    /// screen, then calls `then`. A fade already running turns toward the new alpha, unless `start`
    /// says where this one starts.
    static func alpha(_ view: NSView, from start: CGFloat? = nil, to alpha: CGFloat, over duration: Double, then: (() -> Void)? = nil) {
        let key = ObjectIdentifier(view)
        var current = running[key].flatMap { $0.view === view ? $0.tween : nil }
        if let start {
            current?.stop()
            current = nil
            running[key] = nil
            view.alphaValue = start
        }
        guard duration > 0, view.window != nil else {
            current?.stop()
            running[key] = nil
            view.alphaValue = alpha
            then?()
            return
        }
        let tween = current ?? Tween(initial: view.alphaValue) { [weak view] in view?.alphaValue = $0 }
        running[key] = (view, tween)
        tween.animate(to: alpha, duration: duration) {
            if running[key]?.tween === tween { running[key] = nil }
            then?()
        }
    }

    /// Changes a label with `change`. A copy of the label as it was fades out over it, and the label
    /// fades in under the copy when its words changed, or shows at once when only their colour did.
    static func change(_ label: NSTextField, over duration: Double, _ change: () -> Void) {
        let before = label.attributedStringValue
        let color = label.textColor
        change()
        guard duration > 0, label.window != nil, !label.isHidden, let superview = label.superview else { return }
        let after = label.attributedStringValue
        guard before != after else { return }
        if before.length > 0 { fadeOut(copy(of: before, color: color, like: label), at: label.frame, in: superview, above: label, over: duration) }
        if before.string != after.string, after.length > 0 { alpha(label, from: 0, to: 1, over: duration) }
    }

    /// `words` where `label` shows its own, fading out over `duration`: what a field's placeholder said.
    static func fadeOut(_ words: NSAttributedString, like label: NSTextField, over duration: Double) {
        guard duration > 0, label.window != nil, let superview = label.superview, words.length > 0 else { return }
        fadeOut(copy(of: words, color: nil, like: label), at: label.frame, in: superview, above: label, over: duration)
    }

    /// A copy of `image` where it is, fading out over `duration`: a symbol that goes.
    static func fadeOut(_ image: NSImageView, over duration: Double) {
        guard duration > 0, image.window != nil, !image.isHidden, let picture = image.image, let superview = image.superview else { return }
        let copy = NSImageView(image: picture)
        copy.imageScaling = image.imageScaling
        copy.contentTintColor = image.contentTintColor
        fadeOut(copy, at: image.frame, in: superview, above: image, over: duration)
    }

    /// Changes a button's image with `change`, the old image fading out over the new one.
    static func change(_ button: NSButton, over duration: Double, _ change: () -> Void) {
        let before = button.image
        change()
        guard duration > 0, button.window != nil, button.alphaValue > 0, let before, before != button.image,
              let superview = button.superview else { return }
        let image = NSImageView(image: before)
        image.imageScaling = button.imageScaling
        image.contentTintColor = button.contentTintColor
        fadeOut(image, at: button.frame, in: superview, above: button, over: duration)
    }

    private static func copy(of words: NSAttributedString, color: NSColor?, like label: NSTextField) -> NSTextField {
        let copy = label.cell?.wraps == true ? NSTextField(wrappingLabelWithString: "") : NSTextField(labelWithString: "")
        copy.font = label.font
        if let color { copy.textColor = color }
        copy.lineBreakMode = label.lineBreakMode
        copy.maximumNumberOfLines = label.maximumNumberOfLines
        copy.attributedStringValue = words
        return copy
    }

    private static func fadeOut(_ ghost: NSView, at frame: CGRect, in superview: NSView, above view: NSView, over duration: Double) {
        ghost.translatesAutoresizingMaskIntoConstraints = true
        ghost.frame = frame
        ghost.setAccessibilityElement(false)
        superview.addSubview(ghost, positioned: .above, relativeTo: view)
        alpha(ghost, to: 0, over: duration) { ghost.removeFromSuperview() }
    }
}
