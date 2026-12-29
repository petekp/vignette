import AppKit
import IOSurface
import QuartzCore

/// A drawing's marks as Core Animation layers, in image px: how the editor, a card and a flight draw
/// them. The owner sets the layer's transform from px to where the image is shown, and says what each
/// text is drawn for.
///
/// A rectangle, an ellipse or an arrow is a shape layer holding the renderer's own paths
/// (`Mark.shape`). Core Animation draws it sharp at any scale with nothing redrawn, and a change to it
/// is a new path, however large the mark.
///
/// A text is a bitmap the renderer draws on a serial queue. Until a new bitmap arrives the old one
/// stays, scaled, and a text that only moved slides it; a text new here may show another picture's
/// bitmap of it meanwhile (`adopt`). A bitmap is shown only if its text is still here, as the same
/// record, and still wants exactly it; after `park` none is.
@MainActor
final class MarkLayers {
    /// Where the editor's and the flights' texts are drawn: apart from the renderings of Done, Copy
    /// and Send, so a long rendering never delays the screen.
    nonisolated static let textQueue = DispatchQueue(label: "vignette.editor-texts", qos: .userInteractive)
    /// Where the cards' texts are drawn: apart from the editor's, so a stack of long texts never
    /// delays the one being edited.
    nonisolated static let cardQueue = DispatchQueue(label: "vignette.card-texts", qos: .userInitiated)
    /// Units are image px from the top-left corner, y down; the owner sets its transform.
    let layer = CALayer()
    let pixels: PixelSize
    /// A text's bitmap has just arrived and shows the text as it is. Called inside the transaction
    /// that put it on its layer, so whatever covered the text can go in the same frame.
    var onTextDrawn: ((Mark.ID) -> Void)?
    /// The drawing of the last `show`, with its pins even where `drawsPins` leaves them undrawn.
    private(set) var drawing: Drawing?
    let queue: DispatchQueue
    /// False for the editor's, which draws its pins itself (`EditorPins`). Its drawing keeps them,
    /// so a flight made from it carries them.
    let drawsPins: Bool
    private var shapes: [Mark.ID: ShapeMarkLayer] = [:]
    var texts: [Mark.ID: Text] = [:]
    private var pins: [Pin.ID: PinLayer] = [:]
    private var clusters: [[Pin.ID]: PinLayer] = [:]
    /// The pins as a card draws them, in one layer, so a flight fades them as one picture.
    let flatPins = CALayer()
    private(set) var contentsScale: CGFloat = 2
    var shown: Shown?
    /// The scale and the part of the image of the last `show(_:scale:bound:…)`, for `restyle`.
    private(set) var wholeShow: (scale: CGFloat, bound: CGRect, style: TextStyle)?
    private(set) var isParked = false
    /// A flight's: how its pins change size between its ends.
    var pinGrowth: PinGrowth?
    private(set) var zoom: CGFloat?
    /// The pins as the editor draws them: the editor's own in its marks, and in a flight to or from it a flight's
    /// (`MarkLayers+Glass.swift`).
    var glass: EditorPins?
    /// The glass of the flight this one turned round, over its own until it has faded out.
    var glassLeaving: (pins: EditorPins, look: EditorPins.Shown, share: Tween)?
    /// What a flight's glass shows at the editor's end.
    var glassAtEditor: EditorPins.Shown?
    /// The flat pins that the glass shows joined (`MarkLayers+Joining.swift`).
    var joining: [Joining] = []
    /// What a flight's glass goes on from.
    var glassBefore = GlassBefore()
    private(set) var markStyle: MarkStyle?
    /// The view the marks are shown in, whose window the glass is shown in.
    weak var host: NSView? {
        didSet { glass?.host = host }
    }

    /// The two ends of a flight between a card and the editor. A card draws a pin at the drawing's
    /// size, scaled with the picture, and the editor draws it `PinStyle.side` screen pt across at every
    /// zoom. In between, a pin's side on screen moves from one to the other as the picture's zoom
    /// does, so it follows the flight's spring, and a flight turned around in mid-air shrinks back
    /// the way it grew.
    struct PinGrowth: Equatable {
        /// Screen pt per image px of the picture at that end, and whether the end is the editor.
        struct End: Equatable {
            let zoom: CGFloat
            let editor: Bool
        }

        let from: End, to: End
        /// The editor's end, or the first when neither is.
        var editor: End { to.editor ? to : from }

        /// How many times its drawn size a pin on a drawing of `pointScale` is shown at `zoom`.
        func growth(atZoom zoom: CGFloat, pointScale: CGFloat) -> CGFloat {
            // A pin's side on screen at an end, in multiples of `PinStyle.side`.
            func side(_ end: End) -> CGFloat { end.editor ? 1 : pointScale * end.zoom }
            let drawn = pointScale * zoom
            guard drawn > 0 else { return 1 }
            let growth = max(side(from) + (side(to) - side(from)) * progress(atZoom: zoom), 0) / drawn
            // The last bits differ from step to step, and each new growth draws every pin again.
            return (growth * 65536).rounded() / 65536
        }

        /// How far the flight has come at `zoom`, 0 at its start and 1 at its end. Clamped, so a spring
        /// passing its target, or ends whose zooms nearly match, never carries a pin past either end.
        func progress(atZoom zoom: CGFloat) -> CGFloat {
            let span = to.zoom - from.zoom
            return abs(span) > 0.0001 ? min(max((zoom - from.zoom) / span, 0), 1) : 1
        }

        /// How near the editor's end the flight is at `zoom`: 0 at the card's and 1 at the editor's.
        func towardEditor(atZoom zoom: CGFloat) -> CGFloat {
            let progress = progress(atZoom: zoom)
            return to.editor ? progress : from.editor ? 1 - progress : 0
        }
    }

    /// Decides what a text wants drawn: sets its `wantWhole` and `wantDetail`, and whether its layers
    /// are hidden. True when the text is in view, which is drawn first.
    typealias Plan = (Text, Mark, Mark.Text) -> Bool

    struct Shown {
        let layout: (Mark.Text, Mark) -> TextLayout
        let plan: Plan
    }

    init(pixels: PixelSize, queue: DispatchQueue, drawsPins: Bool = true) {
        self.pixels = pixels
        self.queue = queue
        self.drawsPins = drawsPins
        layer.anchorPoint = .zero
        layer.position = .zero
        layer.bounds = pixels.bounds
        flatPins.anchorPoint = .zero
        // Core Animation's default transition would fade what is taken out where it was, while the picture moves on.
        for holder in [layer, flatPins] { holder.actions = ["sublayers": NSNull()] }
    }

    /// Keeps what is on screen as it is: no bitmap on its way is shown, and `show` changes nothing.
    func park() {
        isParked = true
        for record in texts.values {
            record.wanted.set([])
            record.pending = nil
        }
    }

    /// Lets every layer and bitmap go, and stops every draw on its way: nothing here is on screen any
    /// more.
    func clear() {
        park()
        layer.sublayers = nil
        shapes = [:]
        texts = [:]
        pins = [:]
        clusters = [:]
        flatPins.sublayers = nil
        glass = nil
        glassLeaving = nil
        glassAtEditor = nil
        joining = []
        glassBefore = GlassBefore()
    }

    /// Marks shown at one scale over a part of the image, a card's or a flight's, shown again in a
    /// new text style and mark style. Each text keeps the bitmap it has until its new one arrives.
    func restyle(_ style: TextStyle, markStyle: MarkStyle) {
        guard let drawing, let wholeShow else { return }
        show(drawing, scale: wholeShow.scale, bound: wholeShow.bound, style: style, markStyle: markStyle)
    }

    /// The picture under the marks is shown at `zoom` screen pt per image px, which sizes a flight's pins.
    func setZoom(_ zoom: CGFloat) {
        guard zoom != self.zoom else { return }
        self.zoom = zoom
        growPins()
    }

    /// Has the glass's pipelines built while the first card with pins rests, or its flight would wait for them.
    private static let glassIsAsked: Void = InkGel.buildAhead()

    /// The flat pins and clusters, each with the pins it stands for.
    var flatMarkers: [(pins: [Pin.ID], flat: PinLayer)] { pins.map { ([$0.key], $0.value) } + clusters.map { ($0.key, $0.value) } }

    func growPins() {
        let growth = pinGrowth.flatMap { growth in zoom.map { growth.growth(atZoom: $0, pointScale: drawing?.pointScale ?? 1) } } ?? 1
        for record in Array(pins.values) + Array(clusters.values) { record.growth = growth }
        showGlass(growth: growth)
    }

    /// The device pixels per point of the screen the marks are on.
    func setScale(_ scale: CGFloat) {
        contentsScale = scale
        for record in shapes.values { record.setScale(scale) }
        for record in Array(pins.values) + Array(clusters.values) { record.setScale(scale) }
        if pinGrowth != nil { glass?.setScale(scale) }
    }

    /// Shows `drawing`'s marks in order, the newest on top, and its pins above them, clustered by the
    /// editor's rule at the size they are drawn (`PinPlacement`). `plan` says what each text wants drawn,
    /// here and again whenever one of its bitmaps arrives, in the style of `layout`, the text's
    /// layout, which a text that only moved sideways is checked against. A text new here shows the
    /// bitmap one of `sources` has of the same words in the same place and style, until its own
    /// arrives.
    func show(_ drawing: Drawing, markStyle: MarkStyle, layout: @escaping (Mark.Text, Mark) -> TextLayout,
              adopting sources: [MarkLayers] = [], plan: @escaping Plan) {
        guard !isParked, drawing.pixels == pixels else { return }
        self.drawing = drawing
        self.markStyle = markStyle
        shown = Shown(layout: layout, plan: plan)
        var layers: [CALayer] = []
        var seen = Set<Mark.ID>()
        var inView: [Text] = [], outOfView: [Text] = []
        let ids = Set(drawing.marks.map(\.id))
        var gone = texts.filter { !ids.contains($0.key) }
        for mark in drawing.marks {
            seen.insert(mark.id)
            if case .text(let text) = mark.geometry {
                let record: Text
                if let kept = texts[mark.id] ?? renamed(mark, from: &gone) {
                    record = kept
                } else {
                    record = Text()
                    // What it wants first, so it takes the bitmap nearest that.
                    update(record, mark, text)
                    for source in sources { take(from: source, into: record, mark) }
                }
                texts[mark.id] = record
                if update(record, mark, text) { inView.append(record) } else { outOfView.append(record) }
                layers.append(record.whole)
                layers.append(record.detail)
            } else {
                let record = shapes[mark.id] ?? ShapeMarkLayer(scale: contentsScale)
                record.show(mark, pointScale: drawing.pointScale, markStyle: markStyle)
                shapes[mark.id] = record
                layers.append(record.root)
            }
        }
        let pointScale = drawing.pointScale
        var shownPins = drawing
        if !drawsPins { shownPins.pins = [] }
        let placement = PinPlacement(shownPins, side: markStyle.pin.side * pointScale, edge: markStyle.edgeWidth * pointScale, apart: [],
                                     style: markStyle.pin)
        let alone = Set(placement.drops.map(\.id))
        pins = pins.filter { alone.contains($0.key) }
        var flat: [CALayer] = []
        for pin in shownPins.pins where alone.contains(pin.id) {
            let record = pins[pin.id] ?? PinLayer(scale: contentsScale)
            record.show(pin, on: drawing, markStyle: markStyle)
            pins[pin.id] = record
            flat.append(record.root)
        }
        let grouped = Set(placement.clusters.map(\.pins))
        clusters = clusters.filter { grouped.contains($0.key) }
        for cluster in placement.clusters {
            let record = clusters[cluster.pins] ?? PinLayer(scale: contentsScale)
            let teardrop = PinTeardrop(label: cluster.label, agent: cluster.agent, orientation: cluster.orientation, frame: cluster.frame,
                                       style: markStyle.pin)
            record.show(teardrop, maker: cluster.maker, resolved: cluster.resolved, pointScale: pointScale, markStyle: markStyle)
            clusters[cluster.pins] = record
            flat.append(record.root)
        }
        if (flatPins.sublayers ?? []).map(ObjectIdentifier.init) != flat.map(ObjectIdentifier.init) { flatPins.sublayers = flat }
        if !flat.isEmpty {
            layers.append(flatPins)
            Self.glassIsAsked
        }
        for id in shapes.keys where !seen.contains(id) {
            shapes[id]?.root.removeFromSuperlayer()
            shapes[id] = nil
        }
        for id in texts.keys where !seen.contains(id) {
            texts[id]?.wanted.set([])
            texts[id]?.whole.removeFromSuperlayer()
            texts[id]?.detail.removeFromSuperlayer()
            texts[id] = nil
        }
        if (layer.sublayers ?? []).map(ObjectIdentifier.init) != layers.map(ObjectIdentifier.init) {
            layer.sublayers = layers
        }
        layGlass()
        growPins()
        for record in inView + outOfView { schedule(record) }
    }

    /// Shows `drawing` with every text drawn whole at `scale` device px to a px, over the part of
    /// `bound` its note may touch: the plan for a picture that does not zoom.
    func show(_ drawing: Drawing, scale: CGFloat, bound: CGRect, style: TextStyle, markStyle: MarkStyle, adopting sources: [MarkLayers] = []) {
        guard !isParked else { return }
        wholeShow = (scale, bound, style)
        let imageWidth = CGFloat(drawing.pixels.width), pointScale = drawing.pointScale
        let styles = Styles(text: style, paint: markStyle, pointScale: pointScale)
        show(drawing, markStyle: markStyle, layout: { TextLayout($0, imageWidth: imageWidth, pointScale: pointScale, style: style.forMark($1)) },
             adopting: sources) { record, mark, _ in
            record.wantWhole = Target(mark: mark, region: bound, scale: scale, style: styles)
            return true
        }
    }

    /// Every text that has not got the bitmap it wants takes the one `source` has of the same words
    /// in the same place, when that is nearer what it wants than its own, until its own arrives.
    func adopt(from source: MarkLayers) {
        guard !isParked, let drawing else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for mark in drawing.marks {
            guard case .text(let text) = mark.geometry, let record = texts[mark.id], record.drawn != record.wantWhole,
                  take(from: source, into: record, mark) else { continue }
            update(record, mark, text)
        }
        CATransaction.commit()
    }

    /// The pixels in the text bitmaps held now, for the memory they take.
    var bitmapPixels: Int {
        texts.values.reduce(0) { sum, record in
            sum + [record.whole, record.detail].reduce(0) { sum, bitmap in
                guard let surface = bitmap.contents as? IOSurface else { return sum }
                return sum + surface.width * surface.height
            }
        }
    }

    /// Whether the text's bitmap on screen shows it as it is now.
    func isDrawn(_ id: Mark.ID) -> Bool {
        guard let record = texts[id] else { return false }
        return record.drawn == record.wantWhole
    }

}

