import Foundation

extension AppDelegate {
    /// Where an image was taken, when Vignette saw where (`CaptureOrigin.rect(of:pixels:)`, which
    /// each capture asks once).
    func capturedRect(of shot: Screenshot) -> NSRect? {
        guard shot.kind == .image, case .read(let header) = Thumbnailer.lookUp(shot.url), let pixels = header.pixels else { return nil }
        return captureOrigin?.rect(of: shot.url, pixels: pixels)
    }

    /// What a Stitch's file is named for, which tells it from a capture the person took.
    static let stitchNamePrefix = "Stitch "

    /// While `sendCaptureApps` is on, keeps the names of the apps a capture the person took shows on
    /// its file (`CaptureApps`), read now from the windows on screen.
    func captured(_ shot: Screenshot) {
        guard settings.data.sendCaptureApps, shot.kind == .image,
              !shot.url.lastPathComponent.hasPrefix(Self.stitchNamePrefix),
              let owners = captureOrigin?.owners(of: shot.url) else { return }
        keepNames(of: owners, on: shot.url)
    }

    private func keepNames(of owners: [CaptureRect.Owner], on url: URL) {
        let names = CaptureApps.names(of: owners)
        guard !names.isEmpty else { return }
        do {
            try CaptureApps.write(names, to: url)
            Log.write("[capture] apps kept \(url.lastPathComponent) \(names.joined(separator: ","))")
        } catch {
            Log.write("[capture] error apps-not-kept \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }
}
