import AppKit
import Collaboration

extension PinHoverCard {
    /// A writer's avatar. The person's is their macOS account picture, or their initial on their pins'
    /// colour when the account has none. An agent's is what its pin wears (`PinFace`) on its pins'
    /// colour: its logo, or the first letter of its name, in the words' colour. `avatar` is layer-backed
    /// and round. An agent with a one-colour logo has its own avatar (`Agent.oneColourAvatar`). The
    /// pin's popover shows the same beside each comment.
    static func paint(_ avatar: NSImageView, as maker: PinMaker) {
        let style = Settings.shared.data.ui.markStyle.painting(maker)
        avatar.layer?.masksToBounds = true
        switch (maker, PinFace(maker)) {
        case (.person, _):
            avatar.image = accountPicture ?? letter(accountInitial, on: style.pin.personColor, in: style.wordColor)
        case (.agent, .letter(let first)):
            avatar.image = letter(first, on: style.agentColor, in: style.wordColor)
        case (.agent(let agent), _):
            let look = Agent.oneColourAvatar(maker, style: style.pin) ?? (fill: style.agentColor, ink: style.wordColor, logoSize: style.pin.logoSize)
            avatar.image = logo(agent, on: look.fill, in: look.ink, filling: look.logoSize)
        }
    }

    /// The picture of the macOS account the app runs in, as Users & Groups shows it.
    private static let accountPicture = CBIdentity(name: NSUserName(), authority: .default())?.image

    private static let accountInitial: String = {
        let name = NSFullUserName().isEmpty ? NSUserName() : NSFullUserName()
        return name.first.map { String($0).uppercased() } ?? "?"
    }()

    /// `letter` centred on a square of `fill`, which the avatar's round layer clips to a coin.
    private static func letter(_ letter: String, on fill: SRGB, in color: SRGB) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor(srgbRed: fill.red, green: fill.green, blue: fill.blue, alpha: 1).setFill()
            rect.fill()
            let words = NSAttributedString(string: letter, attributes: [
                .font: NSFont.systemFont(ofSize: rect.height * Settings.shared.data.ui.pinAvatarLetterSize, weight: .semibold),
                .foregroundColor: NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1),
            ])
            let size = words.size()
            words.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            return true
        }
    }

    /// The logo of the agent named `name` (`AgentLogos`, the fallback symbol for one without a name) in
    /// `color`, `fraction` of the side across as on its pin, centred on a square of `fill`, which the
    /// avatar's round layer clips to a coin.
    private static func logo(_ name: String, on fill: SRGB, in color: SRGB, filling fraction: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor(srgbRed: fill.red, green: fill.green, blue: fill.blue, alpha: 1).setFill()
            rect.fill()
            guard let shape = AgentLogos.shared.image(for: name), let ctx = NSGraphicsContext.current?.cgContext else { return true }
            let side = rect.width * fraction
            let box = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.draw(shape, in: box)
            ctx.setBlendMode(.sourceIn)
            ctx.setFillColor(NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1).cgColor)
            ctx.fill(box)
            ctx.endTransparencyLayer()
            return true
        }
    }
}
