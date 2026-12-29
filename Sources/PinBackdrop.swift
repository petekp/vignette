import AppKit
import Metal

/// What lies under the editor's markers, for their glass to bend: the screenshot, and over it the arrows, boxes and texts.
/// Glass that bends what is behind it is opaque, so whatever is missing here vanishes under it.
@MainActor
final class PinBackdrop {
    /// The marks of the open drawing but its pins, and how they are drawn.
    struct Marks: Equatable {
        let marks: [Mark]
        let pixels: PixelSize
        let pointScale: CGFloat
        let style: TextStyle
        let markStyle: MarkStyle
        /// The rect a mark covers, without the edge and the shadow round it.
        let extent: (Mark) -> CGRect

        static func == (a: Marks, b: Marks) -> Bool {
            a.marks == b.marks && a.pixels == b.pixels && a.pointScale == b.pointScale && a.style == b.style && a.markStyle == b.markStyle
        }
    }

    /// Marks as a texture, and the part of the image it covers.
    private struct Overlay {
        let region: CGRect
        let texture: MTLTexture
    }

    /// The screenshot as the editor shows it, or nil for glass that bends nothing.
    private var image: CGImage?
    /// The image's size in the drawing's px, which its decode can be smaller than.
    private var pixels = CGSize.zero
    /// Called after each step of the bend's fade, and when the marks were drawn again.
    var onStep: (() -> Void)?
    /// How far the glass has gone from clear to bending what is behind it, once there is a picture to bend.
    private(set) var share: Tween?
    private var picture: MTLTexture?
    private var wanted: Marks?
    private var overlay: Overlay?
    private var isLoading = false, isDrawing = false
    /// Whether another backdrop showed the screenshot already, as a flight's does when its pins land in the editor.
    private var isShared = false
    /// Counts the times it let go, so a texture that was on its way then is dropped.
    private var turn = 0

    /// `sharper` says `image` is a larger decode of the one before, whose texture stays until the new one is made.
    func show(_ image: CGImage?, pixels: CGSize, sharper: Bool = false) {
        self.pixels = pixels
        guard image !== self.image else { return }
        self.image = image
        guard sharper, let image, picture != nil else { return letGo() }
        turn += 1
        isDrawing = false
        load(image)
    }

    /// Takes the marks the pins may lie on. Without a pin it holds no texture.
    func lie(over marks: Marks?, hasPins: Bool) {
        guard let image, hasPins else {
            if picture != nil || isLoading { letGo() }
            return
        }
        let marks = marks.flatMap { $0.marks.isEmpty ? nil : $0 }
        let isNew = marks != wanted
        if isNew { wanted = marks }
        if picture == nil {
            if !isLoading { load(image) }
        } else if isNew {
            drawMarks()
        }
    }

    private func letGo() {
        share?.stop()
        (share, picture, wanted, overlay, isLoading, isDrawing) = (nil, nil, nil, nil, false, false)
        turn += 1
    }

    private func load(_ image: CGImage) {
        if let made = PinPicture.made(of: image) {
            (picture, isShared) = (made, true)
            drawMarks()
            return
        }
        isLoading = true
        let turn = turn
        PinPicture.make(of: image) { [weak self] texture in
            guard let self, self.turn == turn, let texture else { return }
            (self.isLoading, self.isShared, self.picture) = (false, false, texture)
            self.drawMarks()
        }
    }

    // MARK: The marks

    /// The most px the marks' texture has, 4 bytes each.
    private static let mostPixels: CGFloat = 4_000_000
    /// How far a mark's edge and its shadow reach past its extent, pt.
    private static let pastMark: CGFloat = 12
    /// The marks drawn last, which a flight and the editor it lands in both show.
    private static var latest: (marks: Marks, region: CGRect, texture: () -> MTLTexture?)?

    /// Draws all the marks off the main thread, one drawing at a time, so a marker that is dragged over them draws nothing again.
    /// The last drawing stays until the next is there.
    private func drawMarks() {
        guard let picture, !isDrawing else { return }
        guard let marks = wanted else {
            take(nil, bentBefore: isShared)
            return
        }
        if let latest = Self.latest, latest.marks == marks, let texture = latest.texture() {
            take(Overlay(region: latest.region, texture: texture), bentBefore: isShared)
            return
        }
        let past = Self.pastMark * marks.pointScale
        let region = marks.marks.reduce(CGRect.null) { $0.union(marks.extent($1).insetBy(dx: -past, dy: -past)) }.intersection(marks.pixels.bounds)
        guard region.width >= 1, region.height >= 1 else {
            take(nil, bentBefore: isShared)
            return
        }
        let scale = min(CGFloat(picture.width) / max(pixels.width, 1), (Self.mostPixels / (region.width * region.height)).squareRoot())
        isDrawing = true
        let turn = turn, passed = PinPicture.Passed(value: marks)
        DispatchQueue.global(qos: .userInitiated).async {
            let made = PinPicture.Passed(value: Self.texture(of: passed.value, in: region, scale: scale))
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.drew(passed.value, in: region, made.value, turn: turn) }
            }
        }
    }

    private func drew(_ marks: Marks, in region: CGRect, _ texture: MTLTexture?, turn: Int) {
        guard turn == self.turn else { return }
        isDrawing = false
        Self.latest = (marks, region, { [weak texture] in texture })
        take(texture.map { Overlay(region: region, texture: $0) }, bentBefore: false)
        if wanted != marks { drawMarks() }
    }

    private nonisolated static func texture(of marks: Marks, in region: CGRect, scale: CGFloat) -> MTLTexture? {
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

    /// Seconds the bend takes to come in.
    private static let fade = 0.2

    /// Shows `new` under the glass. The first time, it starts to bend: at once if the glass `bentBefore` in a flight, and
    /// over `fade` if it was clear until now.
    private func take(_ new: Overlay?, bentBefore: Bool) {
        overlay = new
        guard share == nil else {
            onStep?()
            return
        }
        let share = Tween(initial: bentBefore ? 1 : 0, ticks: .inkClock) { [weak self] _ in self?.onStep?() }
        self.share = share
        if bentBefore { onStep?() } else { share.animate(to: 1, duration: Self.fade * Settings.shared.fadeScale) }
    }

    // MARK: Behind a layer

    /// What is behind a gel whose coordinates `toPicture` takes into image px, or nil while there is nothing to bend.
    func behind(_ toPicture: CGAffineTransform) -> Behind? {
        guard let picture, let share, share.value > 0 else { return nil }
        return Behind(picture: picture, marks: overlay?.texture, marksFrame: overlay?.region ?? .zero, pixels: pixels,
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
