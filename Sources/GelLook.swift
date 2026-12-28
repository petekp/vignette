import CoreGraphics
import Foundation

/// What the gel of live ink and of pins is made of, as the shader reads it: `GelLook` in InkGelLight.h has the same values in
/// the same order. Lengths are points.
struct GelLook: Equatable {
    // The body, from its edge to its middle.
    var height: Float      // how far the middle stands up, which bends the light
    var flat: Float        // 1 is a drop; higher keeps the middle level and turns nearer the edge
    var shoulder: Float    // lower is a steep round wall, higher runs out thin at the edge
    // What the light meets inside.
    var deepen: Float      // the colour grows richer where the gel is thick
    var pale: Float        // and lighter where it is thin
    var milk: Float        // a pale cloud in the body
    var gather: Float      // light goes in on one side and glows on the other
    var blackLight: Float  // the light a black gel is lent, which has no colour to glow in
    var shade: Float       // the side away from the light is darker
    var currents: Float    // slow streams of deeper and paler colour
    // What it meets on top.
    var gloss: Float       // rough spreads a light out, smooth keeps it small and sharp
    var window: Float      // a soft window reflected in the top
    var grazing: Float     // the surface mirrors more where it turns away
    var coat: Float        // a second, glassy skin
    var film: Float        // a thin film's colours in the reflections
    // Where the light comes from.
    var lamp: Float        // the glint of the lamp over the pointer
    var follow: Float      // how much of the light moves with the pointer
    var angle: Float       // where the window is, in radians, y down
    var tilt: Float        // a low window shows nearer the edge
    var thinQuiet: Float   // outlines and lines glint less than pins do
    var strip: Float       // a thin light from the other side
    var wander: Float      // how far the light drifts by itself
    var calm: Float        // keeps a glint off the number
    // How it ends.
    var rim: Float         // the light along the edge over dark content
    var rimWidth: Float
    var rimWhite: Float    // from the gel's own colour to white
    var rimTurn: Float     // even all round, or brighter toward the light
    var deepEdge: Float    // the dark band inside the edge over light content
    var deepWidth: Float
    var whiteEdge: Float   // how much of that band white content gets, where the body stands out by itself
    // How it lies on what is under it.
    var contact: Float     // a fine dark line where the two meet
    var shadow: Float
    var shadowSize: Float
    var shadowDrop: Float  // how far the shadow lies from the light
    var shadowTint: Float  // from black to the gel's own colour
    var caustic: Float     // coloured light the gel gathers onto what is under it
    // An outline or a line, too thin to stand up.
    var thinFlat: Float    // it lies flat rather than round like a tube
    var thinLight: Float   // and is brighter, a little lighter on one side
    /// Where a pin's thinking light is whole, as a share of the way from its middle to its edge. It fades from there toward the
    /// middle, and 0 is a gel that is not a light.
    var fades: Float = 0
    /// How far past a body's edge its shadow and the light it throws go.
    var reach: Float = 0

    /// The look with every knob at 0.
    static let unturned = GelLook(
        height: 0.8, flat: 1.1, shoulder: 0.6,
        deepen: 0.5, pale: 0, milk: 0, gather: 0.6, blackLight: 0.5, shade: 0.6, currents: 0,
        gloss: 0.2, window: 0, grazing: 0, coat: 0, film: 0,
        lamp: 0.12, follow: 0.8, angle: -122 * .pi / 180, tilt: 0.55, thinQuiet: 0.6, strip: 0, wander: 0.35, calm: 0.85,
        rim: 0.4, rimWidth: 0.8, rimWhite: 0.6, rimTurn: 0.45, deepEdge: 1, deepWidth: 1.6, whiteEdge: 0.4,
        contact: 0, shadow: 0.13, shadowSize: 3, shadowDrop: 1, shadowTint: 0.35, caustic: 0,
        thinFlat: 0.9, thinLight: 1, reach: 8.8)

    /// How far a line and a pin turn toward their deep colour over light content.
    static let deepOnLight: Float = 0.3
    /// The share of an agent's colour that its deep colour keeps.
    static let deepShare: CGFloat = 0.85
    /// How round a teardrop's tip is, in points.
    static let tip: CGFloat = 2
    /// How round the corners of an area's outline are, in points.
    static let outlineCorner: CGFloat = 3
    /// How far the light a gel throws goes, as `causticSize` in InkGelLight.h.
    private static let causticSize: Float = 4

    /// How far past a body's edge its shadow and the light it throws go.
    private var laid: Float { max(shadow > 0 || contact > 0 ? shadowSize * 2.6 + shadowDrop : 0, caustic > 0 ? Self.causticSize * 3 : 0, 1) }
}

extension GelLook {
    /// The look as the knobs turn it. With the knobs as they ship, it is Moonrise.
    init(_ ui: UITweaks) {
        self = .unturned
        for knob in GelKnob.allCases { knob.turn(&self, by: Float(min(max(ui[keyPath: knob.setting], -1), 1))) }
        hold()
        reach = laid
    }

    /// The look of a pin's thinking light (`LivePinLight`) over what the pin lies on: paler all through, and with nothing
    /// under it, since the pin it lies on has that.
    func lit(over ground: CGFloat) -> GelLook {
        let light = Float(InkContrast.lightness(of: ground))
        var look = self
        (look.pale, look.deepen, look.shade) = (0.1, 0.25, 0.2)
        look.gather = 0.25 + 0.35 * light
        look.fades = 0.85 - 0.13 * light
        (look.contact, look.shadow, look.caustic) = (0, 0, 0)
        return look
    }

    /// The look of a gel drawn at `share` of its full size, as on a `GelStage`: its edges, its shadow and how far it reaches
    /// a share as long.
    func scaled(by share: CGFloat) -> GelLook {
        var look = self
        let share = Float(share)
        look.rimWidth *= share
        look.deepWidth *= share
        look.shadowSize *= share
        look.shadowDrop *= share
        look.reach *= share
        return look
    }

    /// Keeps every value a knob moves where the shader can draw it.
    private mutating func hold() {
        func keep(_ value: inout Float, _ range: ClosedRange<Float>) { value = min(max(value, range.lowerBound), range.upperBound) }
        keep(&height, 0...1.4); keep(&flat, 1...6); keep(&shoulder, 0.35...1.4)
        keep(&deepen, 0...3); keep(&pale, 0...1.5); keep(&milk, 0...1); keep(&gather, 0...2); keep(&shade, 0...1); keep(&currents, 0...1)
        keep(&gloss, 0...1); keep(&window, 0...1.5); keep(&grazing, 0...1.5); keep(&coat, 0...1); keep(&film, 0...1)
        keep(&lamp, 0...2); keep(&strip, 0...1); keep(&wander, 0...1.5)
        keep(&rim, 0...1.5); keep(&rimWidth, 0.3...4); keep(&rimTurn, 0...1); keep(&deepEdge, 0...1)
        keep(&contact, 0...1); keep(&shadowDrop, 0...6); keep(&caustic, 0...1.5)
    }
}

/// A knob of the gel's look: one word that moves several of its values at once, from -1 to 1.
enum GelKnob: CaseIterable {
    case plump, soft, deep, wet, alive, quiet

    var name: String {
        switch self {
        case .plump: "Plump"
        case .soft: "Soft"
        case .deep: "Deep"
        case .wet: "Wet"
        case .alive: "Alive"
        case .quiet: "Quiet"
        }
    }

    /// What it looks like turned all the way down, and all the way up.
    var ends: (low: String, high: String) {
        switch self {
        case .plump: ("Flat tablet", "Full drop")
        case .soft: ("Hard glass", "Velvet")
        case .deep: ("Thin paint", "Deep water")
        case .wet: ("Dry", "Dripping")
        case .alive: ("Still", "Stirring")
        case .quiet: ("Bright", "Hushed")
        }
    }

    var setting: WritableKeyPath<UITweaks, Double> {
        switch self {
        case .plump: \.gelPlump
        case .soft: \.gelSoft
        case .deep: \.gelDeep
        case .wet: \.gelWet
        case .alive: \.gelAlive
        case .quiet: \.gelQuiet
        }
    }

    /// Its row in the tweak panel.
    var tweak: TweakSpec { .number(key, name, setting, -1...1, step: 0.05, safe: -1...1) }

    private var key: String {
        switch self {
        case .plump: "gelPlump"
        case .soft: "gelSoft"
        case .deep: "gelDeep"
        case .wet: "gelWet"
        case .alive: "gelAlive"
        case .quiet: "gelQuiet"
        }
    }

    fileprivate func turn(_ look: inout GelLook, by turned: Float) {
        guard turned != 0 else { return }
        /// Adds what a full turn up adds, or a full turn down.
        func move(_ value: inout Float, up: Float, down: Float) { value += turned > 0 ? up * turned : -down * turned }
        switch self {
        case .plump:
            move(&look.height, up: 0.45, down: -0.35)
            move(&look.flat, up: -0.5, down: 2.6)
            move(&look.shoulder, up: -0.08, down: 0.1)
            move(&look.gather, up: 0.35, down: -0.3)
            move(&look.shadowDrop, up: 0.9, down: -0.8)
        case .soft:
            move(&look.gloss, up: -0.55, down: 0.35)
            move(&look.window, up: -0.2, down: 0.2)
            move(&look.milk, up: 0.22, down: -0.1)
            move(&look.coat, up: -0.6, down: 0.35)
            move(&look.rimWidth, up: 0.8, down: -0.35)
            move(&look.shoulder, up: 0.18, down: -0.1)
            move(&look.grazing, up: 0.15, down: -0.05)
        case .deep:
            move(&look.deepen, up: 1.1, down: -0.8)
            move(&look.pale, up: 0.45, down: -0.35)
            move(&look.gather, up: 0.5, down: -0.4)
            move(&look.deepEdge, up: 0.35, down: -0.3)
            move(&look.shade, up: 0.15, down: -0.15)
        case .wet:
            move(&look.coat, up: 0.8, down: -0.5)
            move(&look.lamp, up: 0.45, down: -0.5)
            move(&look.window, up: 0.35, down: -0.35)
            move(&look.caustic, up: 0.45, down: -0.2)
            move(&look.contact, up: 0.15, down: -0.1)
            move(&look.gloss, up: 0.2, down: -0.25)
        case .alive:
            move(&look.currents, up: 0.55, down: -0.6)
            move(&look.gather, up: 0.35, down: -0.2)
            move(&look.wander, up: 0.6, down: -0.6)
            move(&look.film, up: 0.25, down: -0.4)
        case .quiet:
            move(&look.lamp, up: -0.4, down: 0.4)
            move(&look.window, up: -0.25, down: 0.25)
            move(&look.rim, up: -0.25, down: 0.35)
            move(&look.film, up: -0.4, down: 0.15)
            move(&look.strip, up: -0.4, down: 0.2)
            move(&look.caustic, up: -0.3, down: 0.2)
            move(&look.currents, up: -0.35, down: 0.12)
            move(&look.rimTurn, up: -0.25, down: 0.2)
        }
    }
}
