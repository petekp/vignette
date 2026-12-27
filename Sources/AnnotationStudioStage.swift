import AppKit
import QuartzCore

/// The Annotation Studio's stage: a sample page with one live comment on it, at real size, drawn as it is at a given
/// moment of its life (`AnnotationStudioLife`). It shows what `show` gives it and keeps no time of its own, so the
/// comment can be slowed, held and played again.
@MainActor
final class AnnotationStudioStage: NSView {
    /// What the studio's controls choose.
    struct Scene: Equatable {
        var finish = CommentFinish.foldBack
        var hasArea = true
        var isDark = false
        /// Reduce Motion, whatever the Mac's own setting.
        var isStill = false
    }

    static let size = CGSize(width: 620, height: 420)
    private static let area = CGRect(x: 70, y: 176, width: 230, height: 136)
    private static let point = CGPoint(x: 250, y: 92)

    /// Everything on the stage, y down.
    let surface = CALayer()
    private let page = CALayer()
    /// Holds what Core Animation runs, on a clock that stands at the moment shown.
    private let clocked = CALayer()
    private lazy var comment = LivePinLayer(scale: 2, host: self, blooms: false, page: { [weak self] in self?.brightness })
    private var commentID = UUID()
    private let marks = LiveMarksLayer(scale: 2)
    private var brightness: LivePacket.Luminance?
    private var paintedDark: Bool?
    private var veil: LiveVeilDrawing?
    private var greenCheck: GreenCheck?
    private var note: LiveNotePopover?
    private var noteWords: String?
    private var notePin: LivePin?
    /// Where the comment field hangs, which the veil's opening keeps clear.
    private var fieldFrame: CGRect?
    private var lastTime: Double?

    /// Live ink's own finish, under way, and what it was started with.
    private struct GreenCheck {
        let record: LiveMarksLayer.Drawn
        let pin: LivePin
        let markStyle: MarkStyle
    }

    /// Any time but 0, which Core Animation takes to mean now.
    private static let clockStart: CFTimeInterval = 1000
    private static let veilCloses: (from: CGFloat, over: Double) = (90, 0.45)

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        wantsLayer = true
        for layer in [surface, page, clocked] {
            layer.anchorPoint = .zero
            layer.bounds = bounds
        }
        surface.masksToBounds = true
        clocked.speed = 0
        clocked.timeOffset = Self.clockStart
        surface.sublayers = [page, clocked, comment.root]
        layer?.addSublayer(surface)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { Self.size }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        comment.setScale(window?.backingScaleFactor ?? 2)
    }

    static func isStill(_ scene: Scene) -> Bool { scene.isStill || Settings.shared.motionScale == 0 }

    static func life(of scene: Scene) -> AnnotationStudioLife {
        let still = isStill(scene), motion = Settings.shared.motionUI
        let finish = scene.finish.length(bloom: Settings.shared.data.ui.pinBloomDuration, still: still)
        return AnnotationStudioLife(drag: scene.hasArea ? AnnotationStudioLife.areaDrag : 0, bloom: still ? 0 : motion.pinBloomDuration,
                                    finish: finish * pace(still: still))
    }

    /// What a finish's own times are multiplied by.
    private static func pace(still: Bool) -> Double { still ? 1 : Settings.shared.motionScale }

    // MARK: Showing a moment

    /// Draws `scene` as it is `time` seconds into its life. With `jumped`, the moment does not follow the last one shown.
    func show(_ scene: Scene, at time: Double, jumped: Bool) {
        let life = Self.life(of: scene), ui = Settings.shared.data.ui, markStyle = ui.markStyle
        let starts = jumped || lastTime.map { time < $0 } ?? true
        let playsOn = lastTime.map { time > $0 } ?? false
        lastTime = time
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clocked.timeOffset = Self.clockStart + time
        let repainted = paint(dark: scene.isDark)
        let pin = Self.pin(of: scene, dragged: life.dragged(at: time), markStyle: markStyle)
        let fieldOpened = showNote(life.typed(at: time), on: pin, sent: !starts, markStyle: markStyle)
        showVeil(round: pin, at: time, of: life, starts: starts, fieldOpened: fieldOpened, still: Self.isStill(scene), ui: ui)
        // A new pin's edge owes nothing to the last one's.
        if starts { commentID = UUID() }
        comment.show(pin, id: commentID, in: look(of: scene, pin: pin, at: time, of: life, ui: ui), markStyle: markStyle)
        if repainted { comment.readScreen() }
        let willFold = scene.finish == .foldBack && !Self.isStill(scene) && time >= life.start(of: .done)
        if willFold, playsOn { comment.readyToFold() }
        let turnsGreen = scene.finish == .greenCheck && !Self.isStill(scene) && time >= life.start(of: .done)
        showGreenCheck(turnsGreen ? pin : nil, from: life.start(of: .done), starts: starts, markStyle: markStyle, textStyle: ui.textStyle)
        CATransaction.commit()
    }

    /// Takes the comment field away, as the window closes.
    func close() {
        note?.fadeAway()
        note = nil
        noteWords = nil
        lastTime = nil
    }

    private static func pin(of scene: Scene, dragged: CGFloat, markStyle: MarkStyle) -> LivePin {
        let room = CGRect(origin: .zero, size: size)
        guard scene.hasArea else { return LivePin(number: 1, at: .point(point), on: room, markStyle: markStyle) }
        let start = area.origin
        let end = CGPoint(x: start.x + max(area.width * dragged, 1), y: start.y + max(area.height * dragged, 1))
        let frame = CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y)
        return LivePin(number: 1, at: .area(frame, tip: Pin.Corner(from: start, to: end)), on: room, markStyle: markStyle)
    }

    private func look(of scene: Scene, pin: LivePin, at time: Double, of life: AnnotationStudioLife, ui: UITweaks) -> CommentPinLook {
        let still = Self.isStill(scene), done = life.start(of: .done), thinking = life.start(of: .thinking)
        func light(at time: Double) -> CommentPinLook.Light {
            LivePinLight.thinking(at: time - thinking, on: pin.teardrop(ui.markStyle.pin), style: ui.markStyle.pin, still: still)
        }
        guard time < done else {
            let start = CommentFinish.Start(light: light(at: done), bloom: ui.pinBloomDuration)
            return scene.finish.look(at: (time - done) / Self.pace(still: still), from: start, still: still)
        }
        var look = CommentPinLook()
        if life.bloom > 0 { look.size = ui.pinBloomFrom + (1 - ui.pinBloomFrom) * CommentFinish.sprung(time, over: life.bloom) }
        if time >= thinking {
            var running = light(at: time)
            running.brightness *= CommentFinish.faded(time - thinking, over: LiveMarksLayer.thinkingFade)
            look.light = running
        }
        return look
    }

    // MARK: The veil

    private func showVeil(round pin: LivePin, at time: Double, of life: AnnotationStudioLife, starts: Bool, fieldOpened: Bool, still: Bool, ui: UITweaks) {
        var opening = LiveVeilOpening(area: pin.area, tip: pin.tip, square: pin.square(ui.markStyle.pin))
        if let fieldFrame, time >= life.fieldOpens { opening = opening.taking(in: fieldFrame) }
        let needsNew = starts || veil?.opening.shape != opening.shape
        if needsNew {
            veil?.root.removeFromSuperlayer()
            let new = LiveVeilDrawing(opening, over: Self.size)
            clocked.addSublayer(new.root)
            veil = new
            let closesIn = time < Self.veilCloses.over / 2 && !still
            if closesIn { new.closeIn(from: Self.veilCloses.from, duration: Self.veilCloses.over * Settings.shared.motionScale) }
        } else if fieldOpened, !still {
            veil?.ease(to: opening, duration: Self.veilCloses.over * Settings.shared.motionScale)
        } else {
            veil?.move(to: opening)
        }
        let isDarkPage = (brightness?.mean(in: bounds) ?? 1) <= LivePacket.Luminance.dark
        let comes = Self.reached(time, over: ui.liveInkVeilFade), lifts = Self.reached(time - life.start(of: .typed), over: ui.liveInkVeilLift)
        veil?.fade(to: (isDarkPage ? ui.liveInkVeilDark : ui.liveInkVeilLight) * comes * (1 - lifts), duration: 0)
    }

    private static func reached(_ time: Double, over duration: Double) -> CGFloat {
        let paced = duration * Settings.shared.fadeScale
        return paced > 0 ? CommentFinish.faded(time, over: paced) : (time >= 0 ? 1 : 0)
    }

    // MARK: The comment field

    /// Shows the comment field with `words` in it, or lets it go: sent, or taken away when `sent` is false. Says
    /// whether it has just opened. The field is a popover, so it needs the window on screen.
    private func showNote(_ words: String?, on pin: LivePin, sent: Bool, markStyle: MarkStyle) -> Bool {
        guard let words else {
            if let note {
                if sent { note.send() }
                note.fadeAway(after: sent ? Self.sentShows : 0)
            }
            note = nil
            noteWords = nil
            return false
        }
        if let note, notePin != pin {
            note.fadeAway()
            self.note = nil
            noteWords = nil
        }
        let opens = note == nil
        if opens { openNote(on: pin, markStyle: markStyle) }
        if let note, words != noteWords {
            noteWords = words
            note.put(words)
        }
        return opens && note != nil
    }

    /// How long the field shows its own thinking light once it is sent.
    private static let sentShows: Double = 0.35

    private func openNote(on pin: LivePin, markStyle: MarkStyle) {
        guard let window, window.isVisible, let screen = window.screen else { return }
        let stage = StateReport.flipped(window.convertToScreen(convert(bounds, to: nil)))
        let mark = LiveWindows.translated(Mark(pin, markStyle: markStyle), by: CGVector(dx: stage.minX, dy: stage.minY))
        let scene = LiveAnswerLayout.Scene(room: StateReport.flipped(screen.visibleFrame), ink: [mark], text: [])
        guard let place = LiveAnswerLayout.fieldHang(LiveNotePopover.placementSize, for: mark, style: markStyle.pin, scene: scene) else { return }
        let new = LiveNotePopover(at: place, target: .session(Self.session))
        new.hanging.ignoresPointer = true
        note = new
        notePin = pin
        let onStage = place.offsetBy(dx: -stage.minX, dy: -stage.minY)
        fieldFrame = onStage.body
        FocusReturn.shared.sessionStarting()
        new.hang(from: self, at: onStage.at, place: onStage, takingKeys: false)
        new.reveal()
    }

    private static let session = AgentDestination(id: "annotation-studio", name: "Garden site", address: .claudeSession("annotation-studio"), lastUsed: Date())

    // MARK: The green check

    /// Runs live ink's own finish on the comment from `start`, or puts the comment back with no `pin`.
    private func showGreenCheck(_ pin: LivePin?, from start: Double, starts: Bool, markStyle: MarkStyle, textStyle: TextStyle) {
        let goesOn = greenCheck.map { !starts && $0.pin == pin && $0.markStyle == markStyle } ?? (pin == nil)
        guard !goesOn else { return }
        if let greenCheck {
            surface.addSublayer(comment.root)
            greenCheck.record.holder.removeFromSuperlayer()
            self.greenCheck = nil
        }
        guard let pin else { return }
        var record = LiveMarksLayer.Drawn()
        record.mark = Mark(pin, markStyle: markStyle)
        record.pin = comment
        for layer in [record.holder, record.previewed] { layer.anchorPoint = .zero }
        record.previewed.addSublayer(comment.root)
        record.holder.addSublayer(record.previewed)
        clocked.addSublayer(record.holder)
        let shownAt = clocked.timeOffset
        clocked.timeOffset = Self.clockStart + start
        marks.finish(record, .done, check: true, markStyle: markStyle, textStyle: textStyle)
        clocked.timeOffset = shownAt
        greenCheck = GreenCheck(record: record, pin: pin, markStyle: markStyle)
    }

    // MARK: The page

    /// Paints the page, and says whether it changed.
    private func paint(dark: Bool) -> Bool {
        guard paintedDark != dark, let picture = AnnotationStudioPage.picture(dark: dark, size: Self.size, picture: Self.area) else { return false }
        paintedDark = dark
        page.contents = picture
        brightness = LivePacket.Luminance(picture, frame: CGRect(origin: .zero, size: Self.size))
        return true
    }
}

/// The page under the comment: a heading, a paragraph and a picture.
private enum AnnotationStudioPage {
    static func picture(dark: Bool, size: CGSize, picture: CGRect) -> CGImage? {
        let scale: CGFloat = 2
        guard let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: size.height * scale)
        context.scaleBy(x: scale, y: -scale)
        let ink: CGFloat = dark ? 0.92 : 0.13, line: CGFloat = dark ? 0.32 : 0.84
        context.setFillColor(CGColor(gray: dark ? 0.11 : 0.985, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        let heading = NSFont.systemFont(ofSize: 30, weight: .bold)
        ("The winter garden" as NSString).draw(at: CGPoint(x: 70, y: 62), withAttributes: [.font: heading, .foregroundColor: NSColor(white: ink, alpha: 1)])
        NSGraphicsContext.restoreGraphicsState()
        context.setFillColor(CGColor(gray: line, alpha: 1))
        func rule(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat) {
            context.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: 8), cornerWidth: 4, cornerHeight: 4, transform: nil))
        }
        for (index, width) in [480, 440, 300].enumerated() { rule(70, 116 + CGFloat(index) * 17, CGFloat(width)) }
        for (index, width) in [210, 190, 214, 170, 200, 120].enumerated() { rule(340, 184 + CGFloat(index) * 20, CGFloat(width)) }
        for (index, width) in [480, 460, 220].enumerated() { rule(70, 346 + CGFloat(index) * 17, CGFloat(width)) }
        context.fillPath()
        context.addPath(CGPath(roundedRect: picture.insetBy(dx: 8, dy: 8), cornerWidth: 6, cornerHeight: 6, transform: nil))
        context.clip()
        let sky: [CGColor] = dark
            ? [CGColor(srgbRed: 0.1, green: 0.16, blue: 0.26, alpha: 1), CGColor(srgbRed: 0.2, green: 0.3, blue: 0.28, alpha: 1)]
            : [CGColor(srgbRed: 0.78, green: 0.87, blue: 0.95, alpha: 1), CGColor(srgbRed: 0.6, green: 0.73, blue: 0.6, alpha: 1)]
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: sky as CFArray, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: picture.minY), end: CGPoint(x: 0, y: picture.maxY), options: [])
        }
        return context.makeImage()
    }
}
