import CoreGraphics

extension AnnotatorZoom {
    /// How far each side of the frame has grown past the fitted frame. 1 by 1 is the fitted frame.
    var window: CGSize { split(level).window }
    /// The anchor in effect at the level on screen.
    var anchor: CGPoint { aim.anchor(at: level) }
    /// The bar's top edge under the frame on screen.
    var barTop: CGFloat { Zoom.barTop(under: frame, fitted: fitted, bar: bar) }
    /// The middle of the bar, as drawn: under the fitted frame, or on its way there in a re-fit.
    var barCenter: CGFloat { placed.barCenter }
    /// A re-fit is on its way: its spring has not reached 1.
    var refitting: Bool { refitFrom != nil }

    /// Where the whole picture sits in the frame: `cover` times the frame and slid so that the part of
    /// the image `center` names fills it. In the editor's coordinates, which run down from the top.
    var picture: CGRect {
        let bounds = CGRect(origin: .zero, size: frame.size)
        let up = Zoom.picture(in: bounds, camera: cover, center: center)
        return CGRect(x: up.minX, y: bounds.height - up.maxY, width: up.width, height: up.height)
    }

    /// How tall the picture is drawn across a frame of `size`, at the one scale its width gives it.
    func pictureHeight(in size: CGSize) -> CGFloat {
        let shape = image ?? fitted.size
        guard shape.width > 0 else { return size.height * camera.height }
        return size.width * camera.width * shape.height / shape.width
    }

    /// `cover` for a frame of `size`. A picture a fraction of a pixel short of the frame counts as filling it.
    func cover(in size: CGSize) -> CGSize {
        CGSize(width: camera.width, height: size.height > 0 ? max(1, pictureHeight(in: size) / size.height) : 1)
    }

    /// How far a pinch may pull below the fitted size before the level stops following it.
    static let minLevel: CGFloat = 0.5
    /// How much of a pull below the fitted size the frame shows before springing back.
    static let overpull: CGFloat = 0.3
    /// The level stops where the side that fills the room first has been magnified this far past it.
    static let maxCanvasZoom: CGFloat = 8
    /// How far a two-finger double tap zooms in. Preview picks a level from the content; one step of
    /// twice the fitted size is the same gesture without guessing at what is under the cursor.
    static let smartFactor: CGFloat = 2
    /// How far Cmd+Plus and Cmd+Minus magnify, as a multiple of the level.
    static let keyStep: CGFloat = 1.25
    /// How much one point of wheel travel zooms: a factor of e to this per point, so 100 points of
    /// scroll is a zoom of e (2.7 times) in either direction.
    static let wheelRate: CGFloat = 0.01
    /// A gesture's spring. Short enough to follow the fingers; long enough that the frame still moves
    /// once per display refresh when events arrive unevenly.
    static let trackingSeconds = 0.1
    /// A step's spring: a key, a two-finger double tap, or a fit is a movement the eye follows.
    static let stepSeconds = 0.3
    /// The fit the frame makes on its way out, before the card flies back. Shorter than a step: it is
    /// the start of the card leaving rather than a zoom the person asked for.
    static let fitToCloseSeconds = 0.2

    /// How a level divides between the frame's growth and the magnification inside it, per side.
    func split(_ level: CGFloat) -> (window: CGSize, camera: CGSize) {
        Zoom.split(level: level, reach: reach, pull: Self.overpull)
    }

    /// How far each side of the frame may grow: to the whole of the room.
    private var reach: CGSize { Zoom.reach(fitted: fitted, within: room) }

    /// The side that fills the room first is the one magnified most, so its cap is the whole
    /// picture's.
    var maxLevel: CGFloat { min(reach.width, reach.height) * Self.maxCanvasZoom }
}
