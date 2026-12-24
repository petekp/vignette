import AppKit
import Combine

/// The stage: a picture with a light band and a dark band of pins and a band for the popovers, in the
/// editor's coordinates, y down, one point of the stage to a pixel of the sample drawing.
@MainActor
final class CommentsLabStage: NSView {
    static let size = CGSize(width: 1100, height: 780)
    /// The two bands of pins, then the popovers' band under them.
    static let lightBand = CGRect(x: 0, y: 0, width: size.width, height: 130)
    static let darkBand = CGRect(x: 0, y: 130, width: size.width, height: 130)
    static let popoverBand = CGRect(x: 0, y: 260, width: size.width, height: size.height - 260)

    /// The popovers and hover cards in Dark Mode, and the popovers' band dark under them.
    var dark = false {
        didSet {
            guard dark != oldValue else { return }
            window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            paintPicture()
            redraw()
        }
    }

    private let canvas = CanvasView()
    let picture = CALayer()
    let pins = EditorPins()
    private let cardPicture = CALayer()
    private var cardFaces: [PinLayer] = []
    var labels: [NSTextField] = []
    /// The pins of the two bands, and the pins the popovers open on, with what each popover shows.
    var bandPins: [Pin] = []
    var samples: [Sample] = []
    private var popovers: [PinPopover] = []
    private var hoverCards: [PinHoverCard] = []
    /// The tweaks the popovers were made with: they read them as they are made.
    private var popoversMadeWith: UITweaks.Editor?
    private var settingsChanged: AnyCancellable?
    private var redrawQueued = false
    /// Takes the comment that comes and goes away and brings it back.
    private var loop: Timer?
    private var started = false

    /// A popover's pin and what it shows.
    struct Sample {
        let title: String
        var pin: Pin
        var composer: EditorCore.Composer
        var live = PinLiveComments()
        /// The comment the popover's first row holds its buttons on, as if the pointer were on it.
        var holdsButtons = false
        /// The comment that comes and goes, and whether it is there now.
        var comesAndGoes: Pin.Comment?
    }

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        canvas.frame = bounds
        addSubview(canvas)
        canvas.host.addSublayer(picture)
        canvas.host.addSublayer(cardPicture)
        canvas.host.addSublayer(pins.layer)
        picture.frame = bounds
        pins.host = self
        [widthAnchor.constraint(equalToConstant: Self.size.width), heightAnchor.constraint(equalToConstant: Self.size.height)]
            .forEach { $0.isActive = true }
        makeSamples()
        makeLabels()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        pins.setScale(scale)
        for face in cardFaces { face.setScale(scale) }
        paintPicture()
    }

    /// The window is on screen: the popovers open and the stage follows the tweaks.
    func start() {
        guard !started else { return }
        started = true
        window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        paintPicture()
        settingsChanged = Settings.shared.$data.map(\.ui).removeDuplicates().dropFirst().sink { [weak self] _ in self?.queueRedraw() }
        replay()
    }

    /// The window closed: every popover and card goes.
    func stop() {
        started = false
        settingsChanged = nil
        loop?.invalidate()
        loop = nil
        closePopovers()
        hoverCards.forEach { $0.close() }
        hoverCards = []
    }

    /// Every sample as it started, every popover opened and every hover card grown again.
    func replay() {
        makeSamples()
        hoverCards.forEach { $0.close() }
        hoverCards = []
        popoversMadeWith = nil
        redraw()
        loop?.invalidate()
        loop = Timer.scheduledTimer(withTimeInterval: 2.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.comeOrGo() }
        }
    }

    /// One redraw a turn, however many tweaks changed in it.
    private func queueRedraw() {
        guard !redrawQueued else { return }
        redrawQueued = true
        DispatchQueue.main.async { [weak self] in
            self?.redrawQueued = false
            self?.redraw()
        }
    }

    private func redraw() {
        guard started, window != nil else { return }
        let ui = Settings.shared.data.ui
        showPins(ui)
        showCardPins(ui)
        if popoversMadeWith != ui.editor { makePopovers(ui) }
        showHoverCards(ui)
    }

    // MARK: The pins

    /// The editor's pins over the whole stage: the bands' and the popovers'.
    private func showPins(_ ui: UITweaks) {
        let all = bandPins + samples.map(\.pin)
        let open = Set(samples.map(\.pin.id))
        let selected = Set(bandPins.filter { $0.number == 2 }.map(\.id))
        let drawing = Drawing(key: "comments-lab", pixels: PixelSize(width: Int(Self.size.width), height: Int(Self.size.height)), pointScale: 1,
                              marks: [], pins: all)
        let placement = PinPlacement(drawing, side: ui.pinSize, edge: ui.edgeWidth, apart: open.union(selected), style: ui.pinStyle)
        let areas = all.filter { $0.area != nil }
        let handles = bandPins.first { $0.number == 2 && $0.area != nil }.flatMap { pin -> EditorCore.PinCorners? in
            guard let frame = pin.area else { return nil }
            return EditorCore.PinCorners(pin: pin, corners: [CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY),
                                                             CGPoint(x: frame.maxX, y: frame.maxY), CGPoint(x: frame.minX, y: frame.maxY)])
        }
        let carded = Set(hoverPins.map(\.id))
        pins.show(EditorPins.Shown(placement: placement, outlined: areas, drifting: open, selected: selected.subtracting(carded),
                                   handles: handles, markStyle: ui.markStyle, transform: .identity))
    }

    /// The pins as a card draws them, flat, on a stand-in for a card in each band.
    private func showCardPins(_ ui: UITweaks) {
        let style = ui.markStyle
        let makers: [(PinMaker, Bool, PinMaker?)] = [(.person, false, nil), (.agent("claude"), false, nil), (.person, false, .agent("codex")), (.person, true, nil)]
        let scale = window?.backingScaleFactor ?? 2
        while cardFaces.count < makers.count * 2 {
            let face = PinLayer(scale: scale, body: true)
            canvas.host.addSublayer(face.root)
            cardFaces.append(face)
        }
        for (band, rect) in [Self.lightBand, Self.darkBand].enumerated() {
            for (index, (maker, resolved, answer)) in makers.enumerated() {
                let tip = CGPoint(x: rect.minX + 948 + CGFloat(index) * 40, y: rect.minY + 78)
                let teardrop = PinTeardrop(number: 21 + index, agent: maker.isAgent, tip: tip, orientation: .upRight, side: ui.pinSize, style: style.pin)
                cardFaces[band * makers.count + index].show(teardrop, maker: maker, resolved: resolved, face: PinFace(maker), answeringAgent: answer,
                                                            pointScale: 1, markStyle: style)
            }
        }
    }

    // MARK: The hover cards

    /// The pin in each band that has grown into its card.
    private var hoverPins: [Pin] { bandPins.filter { $0.number == 10 } }

    private func showHoverCards(_ ui: UITweaks) {
        let all = bandPins + samples.map(\.pin)
        let drawing = Drawing(key: "comments-lab", pixels: PixelSize(width: Int(Self.size.width), height: Int(Self.size.height)), pointScale: 1,
                              marks: [], pins: all)
        let placement = PinPlacement(drawing, side: ui.pinSize, edge: ui.edgeWidth, apart: Set(all.map(\.id)), style: ui.pinStyle)
        while hoverCards.count < hoverPins.count { hoverCards.append(PinHoverCard(pin: hoverPins[hoverCards.count].id)) }
        for (card, pin) in zip(hoverCards, hoverPins) {
            guard let drop = placement.drops.first(where: { $0.id == pin.id }) else { continue }
            let teardrop = PinTeardrop(number: drop.number, agent: drop.agent, tip: drop.tip, orientation: drop.orientation, side: placement.side,
                                       style: ui.markStyle.pin)
            let tint = PinGel.Tint.pin(pin.maker, resolved: pin.isResolved, over: drop.square, backdrop: nil, markStyle: ui.markStyle)
            card.show(pin, teardrop: teardrop, tint: tint, in: self)
        }
    }

    // MARK: The popovers

    private func makePopovers(_ ui: UITweaks) {
        closePopovers()
        popoversMadeWith = ui.editor
        let drawing = Drawing(key: "comments-lab", pixels: PixelSize(width: Int(Self.size.width), height: Int(Self.size.height)), pointScale: 1,
                              marks: [], pins: samples.map(\.pin))
        let placement = PinPlacement(drawing, side: ui.pinSize, edge: ui.edgeWidth, apart: Set(samples.map(\.pin.id)), style: ui.pinStyle)
        for (index, sample) in samples.enumerated() {
            let popover = PinPopover(pin: sample.pin, composer: sample.composer, live: sample.live,
                                     send: { [weak self] input in self?.handle(input, in: index) }, zoom: { _ in })
            popover.window.animates = false
            popover.window.panel.level = window?.level ?? .floating
            popover.firstRow?.holdsButtons = sample.holdsButtons
            popovers.append(popover)
            guard let drop = placement.drops.first(where: { $0.id == sample.pin.id }) else { continue }
            popover.open(PinPopoverPlace.Surroundings(screen: screenInStage, frame: bounds, teardrop: drop.square, orientation: drop.orientation,
                                                      pin: drop.tip, area: drop.area), over: self)
        }
    }

    private var screenInStage: CGRect {
        guard let window, let screen = window.screen else { return bounds }
        return convert(window.convertFromScreen(screen.visibleFrame), from: nil)
    }

    private func closePopovers() {
        popovers.forEach {
            $0.window.animates = false
            $0.close()
        }
        popovers = []
    }

    /// What a popover's field and buttons do to its sample: the words typed, a post, a Delete, a
    /// Resolve and a Reopen.
    private func handle(_ input: EditorCore.ComposerInput, in index: Int) {
        guard samples.indices.contains(index), popovers.indices.contains(index) else { return }
        var sample = samples[index]
        let words = sample.composer.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        func postDraft() {
            guard !words.isEmpty else { return }
            sample.pin.comments.append(Pin.Comment(text: words, at: Date()))
            sample.composer.draft = ""
            if sample.pin.number == 0 { sample.pin.number = 31 + index }
        }
        switch input {
        case .changed(let draft, _):
            samples[index].composer.draft = draft
            return
        case .post:
            postDraft()
            sample.pin.resolved = nil
        case .delete(let comment):
            guard sample.pin.comments.indices.contains(comment) else { return }
            sample.pin.comments.remove(at: comment)
        case .resolve:
            postDraft()
            sample.pin.resolved = Pin.Resolution(at: Date())
        case .reopen:
            postDraft()
            sample.pin.resolved = nil
        default:
            return
        }
        sample.composer.takesKeys = true
        samples[index] = sample
        popovers[index].update(sample.pin, composer: sample.composer, live: sample.live)
        showPins(Settings.shared.data.ui)
    }

    /// The last popover's reply goes, or comes back, as a comment deleted or posted does.
    private func comeOrGo() {
        guard let index = samples.firstIndex(where: { $0.comesAndGoes != nil }), popovers.indices.contains(index),
              let comment = samples[index].comesAndGoes else { return }
        var sample = samples[index]
        if let at = sample.pin.comments.firstIndex(where: { $0.id == comment.id }) {
            sample.pin.comments.remove(at: at)
        } else {
            sample.pin.comments.append(comment)
        }
        samples[index] = sample
        popovers[index].update(sample.pin, composer: sample.composer, live: sample.live)
    }
}
