import AppKit
import Metal

/// What lies under the editor's markers, for their glass to bend: the screenshot, and over it the arrows, boxes and texts
/// the markers lie on. Glass that bends what is behind it is opaque, so whatever is missing here vanishes under it.
@MainActor
final class PinBackdrop {
    /// The marks of the open drawing but its pins, and how they are drawn.
    struct Marks: Equatable {
        var marks: [Mark]
        let pixels: PixelSize
        let pointScale: CGFloat
        let style: TextStyle
        let markStyle: MarkStyle
        /// Layer px an image px takes on screen.
        let zoom: CGFloat
        /// The rect a mark covers, without the edge and the shadow round it.
        let extent: (Mark) -> CGRect

        static func == (a: Marks, b: Marks) -> Bool {
            a.marks == b.marks && a.pixels == b.pixels && a.pointScale == b.pointScale && a.style == b.style && a.markStyle == b.markStyle
        }
    }

    /// The screenshot as the editor shows it, or nil for glass that bends nothing.
    private var image: CGImage?
    /// The image's size in the drawing's px, which its decode can be smaller than.
    private var pixels = CGSize.zero
    /// Called after each step of the bend's fade, and once the picture is there to bend.
    var onStep: (() -> Void)?
    /// How far the glass has gone from clear to bending what is behind it, once there is a picture to bend.
    private(set) var share: Tween?
    private var picture: MTLTexture?
    private var isLoading = false
    private var overlay: (drawn: Overlay, texture: MTLTexture)?

    /// The part of the image the markers lie on, and what is drawn there.
    private struct Overlay: Equatable {
        let marks: Marks
        let region: CGRect
        let scale: CGFloat
    }

    func show(_ image: CGImage?, pixels: CGSize) {
        self.pixels = pixels
        guard image !== self.image else { return }
        self.image = image
        letGo()
    }

    /// Takes the markers' bodies, in image px, and the marks they may lie on. True when what is behind them changed.
    func lie(under bodies: [CGRect], over marks: Marks?) -> Bool {
        guard let image, !bodies.isEmpty else {
            letGo()
            return false
        }
        if picture == nil, !isLoading { take(image) }
        guard var marks, !marks.marks.isEmpty else { return setOverlay(nil) }
        let past = Self.pastMark * marks.pointScale
        let covered = marks.marks.map { mark in (mark, marks.extent(mark).insetBy(dx: -past, dy: -past)) }
        let lying = bodies.filter { body in covered.contains { $0.1.intersects(body) } }
        guard let reach = lying.reduce(nil, { $0?.union($1) ?? $1 }) else { return setOverlay(nil) }
        marks.marks = covered.filter { mark in lying.contains { $0.intersects(mark.1) } }.map(\.0)
        // On a grid, so a marker that is dragged over a mark draws it again only now and then.
        let step = Self.grid / marks.zoom
        let region = CGRect(x: (reach.minX / step).rounded(.down) * step, y: (reach.minY / step).rounded(.down) * step, width: 0, height: 0)
            .union(CGRect(x: (reach.maxX / step).rounded(.up) * step, y: (reach.maxY / step).rounded(.up) * step, width: 0, height: 0))
            .intersection(marks.pixels.bounds)
        guard region.width >= 1, region.height >= 1 else { return setOverlay(nil) }
        // A power of two, so a zoom does not draw the marks again at each step.
        let finest = (Self.mostPixels / (region.width * region.height)).squareRoot()
        return setOverlay(Overlay(marks: marks, region: region, scale: min(exp2(log2(marks.zoom).rounded(.up)), finest)))
    }

    private static let grid: CGFloat = 64
    /// The most px the marks' picture has, 4 bytes each.
    private static let mostPixels: CGFloat = 2_000_000
    /// How far a mark's edge and its shadow reach past its extent, pt.
    private static let pastMark: CGFloat = 12

    private func setOverlay(_ new: Overlay?) -> Bool {
        guard new != overlay?.drawn else { return false }
        overlay = new.flatMap { new in Self.texture(of: new).map { (new, $0) } }
        return true
    }

    private func letGo() {
        share?.stop()
        (share, picture, overlay, isLoading) = (nil, nil, nil, false)
    }

    /// Bends `image` at once if another backdrop shows it already, as a flight's does when its pins land in the editor.
    private func take(_ image: CGImage) {
        func bend(_ texture: MTLTexture, from start: CGFloat) -> Tween {
            picture = texture
            let share = Tween(initial: start, ticks: .inkClock) { [weak self] _ in self?.onStep?() }
            self.share = share
            return share
        }
        if let made = PinPicture.made(of: image) {
            _ = bend(made, from: 1)
            return
        }
        isLoading = true
        PinPicture.make(of: image) { [weak self] texture in
            guard let self, self.image === image, self.isLoading, let texture else { return }
            self.isLoading = false
            bend(texture, from: 0).animate(to: 1, duration: Self.fade * Settings.shared.fadeScale)
        }
    }

    /// Seconds the bend takes to come in once the picture is there.
    private static let fade = 0.2

    private static func texture(of overlay: Overlay) -> MTLTexture? {
        let region = overlay.region, scale = overlay.scale, marks = overlay.marks
        let width = Int((region.width * scale).rounded(.up)), height = Int((region.height * scale).rounded(.up))
        return PinPicture.draw(width: width, height: height) { context in
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: CGFloat(width) / region.width, y: -CGFloat(height) / region.height)
            context.translateBy(x: -region.minX, y: -region.minY)
            for mark in marks.marks {
                mark.draw(in: context, pointScale: marks.pointScale, imageWidth: CGFloat(marks.pixels.width), style: marks.style, markStyle: marks.markStyle)
            }
        }
    }

    // MARK: Behind a layer

    /// What is behind a gel whose coordinates `toPicture` takes into image px, or nil while there is nothing to bend.
    func behind(_ toPicture: CGAffineTransform) -> Behind? {
        guard let picture, let share, share.value > 0 else { return nil }
        return Behind(picture: picture, marks: overlay?.texture, marksFrame: overlay?.drawn.region ?? .zero, pixels: pixels,
                      toPicture: toPicture, share: min(max(share.value, 0), 1))
    }

    struct Behind {
        let picture: MTLTexture
        let marks: MTLTexture?
        let marksFrame: CGRect
        let pixels: CGSize
        let toPicture: CGAffineTransform
        let share: CGFloat

        /// Where it is from the corner of a layer's `frame`, whose points have `scale` px each.
        func placed(from frame: CGRect, scale: CGFloat) -> Placed {
            func at(_ rect: CGRect) -> SIMD4<Float> {
                guard rect.width > 0, rect.height > 0 else { return .zero }
                let corner = frame.origin.applying(toPicture)
                return SIMD4(Float(toPicture.a / scale / rect.width), Float(toPicture.d / scale / rect.height),
                             Float((corner.x - rect.minX) / rect.width), Float((corner.y - rect.minY) / rect.height))
            }
            let picture = at(CGRect(origin: .zero, size: pixels)), marks = at(marksFrame)
            func finer(_ texture: MTLTexture?, _ at: SIMD4<Float>) -> Float { texture.map { log2(max(Float($0.width) * at.x, 1e-6)) } ?? 0 }
            return Placed(textures: (self.picture, self.marks),
                          glass: GlassBackdrop(picture: picture, marks: marks, share: Float(share),
                                               pictureFiner: finer(self.picture, picture), marksFiner: finer(self.marks, marks)))
        }
    }

    struct Placed {
        let textures: (picture: MTLTexture, marks: MTLTexture?)
        var glass: GlassBackdrop

        /// Whether a layer drawn over `other` shows the same as one over this, to a twentieth of a texel.
        func isSame(as other: Placed?) -> Bool {
            guard let other, textures.picture === other.textures.picture, textures.marks === other.textures.marks,
                  glass.share == other.glass.share else { return false }
            func near(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ texture: MTLTexture?) -> Bool {
                guard let texture else { return true }
                let size = SIMD2(Float(texture.width), Float(texture.height)), moved = (a.highHalf - b.highHalf) * size
                return a.lowHalf == b.lowHalf && max(abs(moved.x), abs(moved.y)) < 0.05
            }
            return near(glass.picture, other.glass.picture, textures.picture) && near(glass.marks, other.glass.marks, textures.marks)
        }
    }
}
