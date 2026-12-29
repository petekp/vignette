import Metal

/// Keeps the gels' Metal work from idling. After more than 1.0 to 1.7 s without any, the next gel commit holds the main
/// thread for 3 to 10 ms before it is scheduled (`GelDrawable.show`). A one-pixel clear at least 20 ms earlier takes the wait away.
@MainActor
final class InkGelWarmth {
    static let every: TimeInterval = 0.5

    private(set) var clears = 0
    private var target: MTLTexture?
    private var timer: Timer?

    var isKept: Bool { timer != nil }

    /// Clears now, and every `every` until `letGo`.
    func keep() {
        guard timer == nil else { return }
        clear()
        let timer = Timer(timeInterval: Self.every, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.clear() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func letGo() {
        timer?.invalidate()
        timer = nil
    }

    func clear() {
        guard let metal = InkGel.metal else { return }
        if target == nil {
            let described = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)
            described.usage = .renderTarget
            described.storageMode = .private
            target = metal.device.makeTexture(descriptor: described)
        }
        guard let target, let commands = metal.queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        commands.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        commands.commit()
        clears += 1
    }
}
