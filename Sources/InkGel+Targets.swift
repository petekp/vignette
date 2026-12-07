import Metal

extension InkGel {
    /// A field pass's targets for a layer `width` by `height` px.
    static func targets(width: Int, height: Int, device: MTLDevice) -> (field: MTLTexture, depth: MTLTexture)? {
        let field = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: fieldFormat, width: width, height: height, mipmapped: false)
        field.usage = [.renderTarget, .shaderRead]
        field.storageMode = .private
        let depth = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: width, height: height, mipmapped: false)
        depth.usage = .renderTarget
        // The depth only picks the nearest part within the field pass, so on Apple's GPUs it never
        // needs memory.
        depth.storageMode = device.supportsFamily(.apple7) ? .memoryless : .private
        guard let fieldTexture = device.makeTexture(descriptor: field), let depthTexture = device.makeTexture(descriptor: depth) else { return nil }
        return (fieldTexture, depthTexture)
    }
}
