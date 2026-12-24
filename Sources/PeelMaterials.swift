import AppKit
import Metal
import simd

/// What the sheets in the air are drawn from: each card's picture as a texture, and its mesh. They are
/// made away from the main thread, and one no longer wanted when it is ready is let go.
@MainActor
final class PeelMaterials {
    struct Material: @unchecked Sendable {
        let picture: MTLTexture
        let mesh: PeelMesh
    }
    /// A sheet being made on another thread.
    private struct Making {
        let card: UUID
        let returns: Bool
    }
    fileprivate struct Made: Sendable {
        let material: Material?
        let path: PeelPath
    }
    private struct Picture: @unchecked Sendable { let texture: MTLTexture }
    typealias Answer = @MainActor @Sendable (_ ready: [(PeelCard, PeelPath)], _ failed: Set<UUID>) -> Void

    private static let mostMeshes = 60
    private static let queue = DispatchQueue(label: "\(Identity.bundleID).peel", qos: .userInteractive, attributes: .concurrent, autoreleaseFrequency: .workItem)
    /// One at a time, so the picture that arrived last is the one that stays.
    private static let redraws = DispatchQueue(label: "\(Identity.bundleID).peel.redraws", qos: .userInteractive, autoreleaseFrequency: .workItem)

    private var ready: [ScreenshotKey: Material] = [:]
    /// What each sheet in the air is drawn from.
    var all: [ScreenshotKey: Material] { ready }
    private var making: [ScreenshotKey: Making] = [:]
    /// Pictures that arrived while their sheets were being made.
    private var late: [ScreenshotKey: (card: Card, size: CGSize, ui: UITweaks, scale: CGFloat, done: @MainActor () -> Void)] = [:]
    /// The meshes of cards deleted before, by size, for cards of this corner.
    private var meshes: [CGSize: PeelMesh] = [:]
    private var meshCorner: CGFloat = 0

    var isMaking: Bool { !making.isEmpty }
    /// A sheet on its way out is being made, which will hold its slot.
    var isMakingLeaving: Bool { making.values.contains { !$0.returns } }
    /// The cards whose sheets on their way back are being made.
    var returning: Set<UUID> { Set(making.values.filter(\.returns).map(\.card)) }

    subscript(key: ScreenshotKey) -> Material? { ready[key] }

    func isMaking(_ key: ScreenshotKey, for card: UUID) -> Bool { making[key]?.card == card }

    /// Makes the sheets of `cards`, and answers with the ones still wanted, in the order given.
    func make(_ cards: [PeelCard], returns: Bool, ui: UITweaks, screen: NSScreen, chance: (Int) -> SIMD3<Double>, then answer: @escaping Answer) {
        guard !cards.isEmpty, let renderer = PeelRenderer.shared else { return }
        let corner = ui.cardCornerRadius
        if corner != meshCorner || meshes.count >= Self.mostMeshes { (meshes, meshCorner) = ([:], corner) }
        struct Job: @unchecked Sendable {
            let parts: PeelPicture
            let mesh: PeelMesh?
            let roomRight: Double
            let chance: SIMD3<Double>
        }
        let jobs = cards.enumerated().map { rank, card in
            Job(parts: PeelPicture(card.card, size: card.size, scale: screen.backingScaleFactor, ui: ui),
                mesh: meshes[card.size], roomRight: screen.frame.width - card.slot.x, chance: chance(rank))
        }
        for card in cards { making[card.card.shot.key] = Making(card: card.card.id, returns: returns) }
        Self.queue.async {
            let made = Made.all(jobs.count) { index in
                let job = jobs[index]
                let picture = job.parts.draw().flatMap(renderer.texture(of:))
                let mesh = job.mesh ?? PeelMesh(size: job.parts.size, corner: corner, device: renderer.device)
                return Made(material: picture.flatMap { picture in mesh.map { Material(picture: picture, mesh: $0) } },
                            path: PeelPath(size: job.parts.size, corner: corner, roomRight: job.roomRight, chance: job.chance))
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in self?.take(made, for: cards, returns: returns, then: answer) }
            }
        }
    }

    private func take(_ made: [Made], for cards: [PeelCard], returns: Bool, then answer: Answer) {
        var done: [(PeelCard, PeelPath)] = [], failed = Set<UUID>()
        for (card, made) in zip(cards, made) {
            let key = card.card.shot.key
            guard let wanted = making[key], wanted.card == card.card.id, wanted.returns == returns else { continue }
            making[key] = nil
            guard let material = made.material else {
                failed.insert(card.card.id)
                continue
            }
            meshes[card.size] = material.mesh
            ready[key] = material
            done.append((card, made.path))
        }
        answer(done, failed)
        for card in cards {
            if let late = late.removeValue(forKey: card.card.shot.key) { redraw(late.card, size: late.size, ui: late.ui, scale: late.scale, then: late.done) }
        }
    }

    /// The picture or drawing of a card on its way back has changed. `done` runs once its sheet has the new one.
    func redraw(_ card: Card, size: CGSize, ui: UITweaks, scale: CGFloat, then done: @escaping @MainActor () -> Void) {
        let key = card.shot.key
        if making[key]?.returns == true {
            late[key] = (card, size, ui, scale, done)
            return
        }
        guard ready[key] != nil else { return }
        let parts = PeelPicture(card, size: size, scale: scale, ui: ui)
        Self.redraws.async {
            guard let picture = parts.draw().flatMap({ PeelRenderer.shared?.texture(of: $0) }).map(Picture.init) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    guard let self, let kept = ready[key] else { return }
                    ready[key] = Material(picture: picture.texture, mesh: kept.mesh)
                    done()
                }
            }
        }
    }

    // MARK: No longer wanted

    /// Stops the sheet being made for `key`. True when that was one on its way out.
    func cancel(_ key: ScreenshotKey) -> Bool { making.removeValue(forKey: key)?.returns == false }

    /// Stops the sheet being made for a card on its way back. False when there is none.
    func cancel(returning card: UUID) -> Bool {
        guard let key = making.first(where: { $0.value.card == card && $0.value.returns })?.key else { return false }
        making[key] = nil
        return true
    }

    func cancelReturning() { making = making.filter { !$0.value.returns } }
    func cancelAll() { making = [:] }
    func remove(_ key: ScreenshotKey) { ready[key] = nil }
    func removeAll() { ready = [:] }
}

private extension PeelMaterials.Made {
    /// `count` sheets, each made on a thread of its own.
    static func all(_ count: Int, _ make: @Sendable (Int) -> PeelMaterials.Made) -> [PeelMaterials.Made] {
        let made = UnsafeMutablePointer<PeelMaterials.Made?>.allocate(capacity: count)
        made.initialize(repeating: nil, count: count)
        defer { made.deinitialize(count: count); made.deallocate() }
        nonisolated(unsafe) let slots = made
        DispatchQueue.concurrentPerform(iterations: count) { slots[$0] = make($0) }
        return (0..<count).compactMap { made[$0] }
    }
}
