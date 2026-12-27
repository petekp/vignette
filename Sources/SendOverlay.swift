import SwiftUI

/// The Copied notice's counterpart for a send: the destination's logo, a badge on it for the
/// delivery, and the session it went to.
/// A delivery usually answers about as the card lands, so the sending state, once on screen, holds
/// `sendingHold` before it gives way: two steps rather than one state flickering into the next.
/// While the send waits out its grace the logo wears a ring that empties, and a Don't send button
/// is the one part of the overlay that takes presses.
///
/// The logo is one view in every state, so when the grace ends it glides to its new place rather
/// than being replaced by a copy drawn there. Its badge shows nothing until the delivery has
/// answered, then grows in whole, never sooner than `sendBadgeDelay` after the logo appeared.
struct SendOverlay: View {
    let notice: SendNotice
    let corner: CGFloat
    let onUnsend: () -> Void
    /// Brings forward where the session runs: it waits on the person, or its turn was cut short.
    var onShowSession: () -> Void = {}
    let onOverControl: (Bool) -> Void
    /// Drawn as it stands once landed, without its veil, over a deleted card's sheet (`PeelChrome`).
    var overSheet = false
    @State private var hasLanded = false
    @State private var shown: SendNotice.State?
    @State private var shownReason: String?
    @State private var since = Date()
    /// When the last step of the notice's changes shows.
    @State private var lastStep = Date.distantPast
    @State private var badgeMayShow = false
    private static let sendingHold: TimeInterval = 0.45
    /// The logo over the smallest Don't send. A card shorter than this puts the button beside it.
    private static let stackedHeight: CGFloat = 57
    /// The narrowest a cut headline is shown at: a few letters either side of the ellipsis.
    private static let shortestCut: CGFloat = 40

    private var state: SendNotice.State { shown ?? notice.state }
    /// The reason of the state shown, which a new notice's own reason waits for.
    private var reason: String? { state == notice.state ? notice.reason : shownReason }
    /// How long a step's spring takes to first reach its end: the logo is at its new place, and a new badge is whole.
    private var glide: TimeInterval { Anim.passesTarget(0.35 * Settings.shared.motionScale, bounce: 0.35) }
    private var landed: Bool { hasLanded || overSheet }
    private var growth: GrowsFromCentre { GrowsFromCentre(landed: landed) }

    private var words: String {
        switch state {
        case .inGrace: return "Sending to \(notice.sessionTitle)"
        case .sending: return notice.starts ? "Starting in \(notice.sessionTitle)" : "Sending to \(notice.sessionTitle)"
        case .sent: return "Sent to \(notice.sessionTitle)"
        case .queued: return "Queued for \(notice.sessionTitle)"
        case .uncertain: return "Check \(notice.sessionTitle)"
        case .failed: return "Not sent"
        case .replyFailed: return "Reply not shown"
        case .awaitingPerson: return "Waiting for you"
        case .done: return "Done in \(notice.sessionTitle)"
        case .cutShort(.failed): return "Didn't finish"
        case .cutShort(.interrupted): return "Stopped"
        }
    }

    /// The words giving way to the next. With Reduce Motion nothing moves: the old words fade out in place, and
    /// the new ones fade in after them, since the two can stand at different heights.
    private static func wordsChange(_ moving: AnyTransition = AnyTransition(.blurReplace)) -> AnyTransition {
        guard Settings.shared.motionScale == 0 else { return moving }
        let half = 0.1 * Settings.shared.fadeScale
        return .asymmetric(insertion: .opacity.animation(Anim.spring(half).delay(half)),
                           removal: .opacity.animation(Anim.spring(half)))
    }

    /// Where a reason names the session, or nothing does, the headline does not.
    private var namesSession: Bool {
        switch state {
        case .failed, .replyFailed, .awaitingPerson, .cutShort: return false
        case .inGrace, .sending, .sent, .queued, .uncertain, .done: return true
        }
    }

    private var offersSession: Bool {
        switch state {
        case .awaitingPerson, .cutShort: return true
        default: return false
        }
    }

    var body: some View {
        let motion = Settings.shared.motionScale
        ZStack {
            if !overSheet {
                RoundedRectangle(cornerRadius: corner, style: .continuous).fill(.black.opacity(CardNotices.veil))
                    .allowsHitTesting(false)
            }
            GeometryReader { geometry in
                let stacked = geometry.size.height >= Self.stackedHeight
                let layout = stacked ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    logo.modifier(growth)
                    details(stacked: stacked)
                }
                .padding(.horizontal, 8)
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
        .coordinateSpace(.named(GrowsFromCentre.card))
        .onAppear {
            shown = notice.state
            shownReason = notice.reason
            since = Date()
            withAnimation(Anim.spring(0.4 * motion, bounce: 0.45)) { hasLanded = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + Settings.shared.motionUI.sendBadgeDelay) {
                badgeMayShow = true
            }
        }
        .onChange(of: notice.state) { previous, next in
            let spring = Anim.spring(0.35 * motion, bounce: 0.35)
            var wait = shown == .sending ? max(0, Self.sendingHold - Date().timeIntervalSince(since)) : 0
            // A step that still waits shows before this change's own.
            wait = max(wait, lastStep.timeIntervalSinceNow + 0.001)
            var last = shown ?? previous
            for step in SendNotice.steps(from: previous, to: next) {
                let leavesGrace = last == .inGrace && step != .inGrace
                lastStep = Date().addingTimeInterval(wait)
                DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                    // The grace is not the sending state: the hold counts from when the logo has
                    // glided to its place.
                    if step == .sending { since = Date().addingTimeInterval(leavesGrace ? glide : 0) }
                    withAnimation(spring) {
                        shown = step
                        shownReason = step == next ? notice.reason : nil
                    }
                }
                wait += (leavesGrace ? glide : 0) + Self.sendingHold
                last = step
            }
        }
    }

    /// What goes with the logo. While the send waits: the words, then Don't send, giving up the
    /// words, then the button's label, before the button, so a send in its grace can always be
    /// cancelled. A line the session's queue holds, or a session waiting on the person or cut short: the words
    /// and why, then the button, giving up the reason before the words. Otherwise: the words, with
    /// any reason under them while the card has room.
    @ViewBuilder
    private func details(stacked: Bool) -> some View {
        if state == .inGrace {
            Group {
                if stacked {
                    let unsend = ViewThatFits(in: .horizontal) {
                        unsendButton
                        unsendMark
                    }
                    ViewThatFits(in: .vertical) {
                        VStack(spacing: 5) {
                            headline.allowsHitTesting(false)
                            unsend
                        }
                        unsend
                    }
                } else {
                    unsendMark
                }
            }
            .transition(Self.wordsChange(.opacity))
        } else if state == .queued, notice.withdrawable {
            Group {
                if stacked {
                    let unsend = ViewThatFits(in: .horizontal) {
                        unsendButton
                        unsendMark
                    }
                    ViewThatFits(in: .vertical) {
                        if let reason {
                            VStack(spacing: 5) {
                                VStack(spacing: 3) {
                                    headline
                                    reasonText(reason)
                                }
                                .allowsHitTesting(false)
                                unsend
                            }
                        }
                        VStack(spacing: 5) {
                            headline.allowsHitTesting(false)
                            unsend
                        }
                        unsend
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            headline.allowsHitTesting(false)
                            unsendMark
                        }
                        unsendMark
                    }
                }
            }
            .id(words)
            .transition(Self.wordsChange())
        } else if offersSession {
            Group {
                if stacked {
                    let show = ViewThatFits(in: .horizontal) {
                        showSessionButton
                        showSessionMark
                    }
                    ViewThatFits(in: .vertical) {
                        if let reason {
                            VStack(spacing: 5) {
                                VStack(spacing: 3) {
                                    headline
                                    reasonText(reason)
                                }
                                .allowsHitTesting(false)
                                show
                            }
                        }
                        VStack(spacing: 5) {
                            headline.allowsHitTesting(false)
                            show
                        }
                        show
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            headline.allowsHitTesting(false)
                            showSessionMark
                        }
                        showSessionMark
                    }
                }
            }
            .id(words)
            .transition(Self.wordsChange())
        } else {
            Group {
                if stacked {
                    ViewThatFits(in: .vertical) {
                        if let reason, state != .sending {
                            VStack(spacing: 3) {
                                headline
                                reasonText(reason)
                            }
                        }
                        headline
                        Color.clear.frame(width: 1, height: 1)
                    }
                } else {
                    headline
                }
            }
            .id(words)
            .transition(Self.wordsChange())
            .allowsHitTesting(false)
        }
    }

    private func reasonText(_ reason: String) -> some View {
        Text(reason).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.85))
            .multilineTextAlignment(.center).lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(growth)
    }

    private var unsendButton: some View {
        Button(action: onUnsend) {
            Text("Don't send").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(.white.opacity(0.18)))
                .fixedSize()
                .modifier(growth)
                .contentShape(Capsule())
        }
        .buttonStyle(TactileButtonStyle(shape: .capsule, growth: growth))
        .onHover(perform: onOverControl)
    }

    private var showSessionButton: some View {
        Button(action: onShowSession) {
            Text("Show session").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(.white.opacity(0.18)))
                .fixedSize()
                .modifier(growth)
                .contentShape(Capsule())
        }
        .buttonStyle(TactileButtonStyle(shape: .capsule, growth: growth))
        .onHover(perform: onOverControl)
    }

    private var showSessionMark: some View {
        Button(action: onShowSession) {
            Image(systemName: "arrow.up.forward.app").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: 22, height: 22).background(Circle().fill(.white.opacity(0.18)))
                .modifier(growth)
                .contentShape(Circle())
        }
        .buttonStyle(TactileButtonStyle(shape: .circle, growth: growth))
        .accessibilityLabel("Show session")
        .onHover(perform: onOverControl)
    }

    private var unsendMark: some View {
        Button(action: onUnsend) {
            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: 22, height: 22).background(Circle().fill(.white.opacity(0.18)))
                .modifier(growth)
                .contentShape(Circle())
        }
        .buttonStyle(TactileButtonStyle(shape: .circle, growth: growth))
        .accessibilityLabel("Don't send")
        .onHover(perform: onOverControl)
    }

    /// The words; on a card too narrow for them, the session's title alone; then the title cut in
    /// the middle, as the toolbar's target cuts it, so a suffix that tells two sessions apart stays.
    /// A failure names no session, so its words are what is cut. Nothing on a card too narrow for
    /// even that.
    private var headline: some View {
        let shortest = namesSession ? notice.sessionTitle : words
        return ViewThatFits(in: .horizontal) {
            label(words).fixedSize()
            if namesSession { label(notice.sessionTitle).fixedSize() }
            label(shortest).truncationMode(.middle).frame(idealWidth: Self.shortestCut)
            Color.clear.frame(width: 1, height: 1)
        }
        .modifier(growth)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
    }

    /// The agent's logo on a white disc, as on a card an agent sent: in its grace with the ring that
    /// empties, and once the delivery has answered, with what it came to at its corner.
    private var logo: some View {
        let motion = Settings.shared.motionScale
        let entrance = AnyTransition.scale(scale: Settings.shared.data.ui.sendBadgeStartScale).combined(with: .opacity)
            .animation(Anim.spring(0.3 * motion, bounce: 0.45))
        let answered = BadgeOutcome(state) != nil
        return logoDisc
            .overlay {
                if state == .inGrace, let grace = notice.grace {
                    GraceRing(grace: grace).padding(-4).transition(.opacity)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if answered, badgeMayShow || overSheet {
                    badge.offset(x: 5, y: 4).transition(entrance)
                }
            }
            .allowsHitTesting(false)
    }

    private var logoDisc: some View {
        ZStack {
            Circle().fill(.white).frame(width: 30, height: 30)
            if let image = Agent.logo(for: notice.client.rawValue) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                    .foregroundStyle(.black.opacity(0.85))
                    .frame(width: 18, height: 18)
            } else {
                Image(systemName: Agent.fallbackSymbol).font(.system(size: 14, weight: .bold)).foregroundStyle(.black.opacity(0.8))
            }
        }
    }

    /// What the delivery came to, on a white ring, which parts it from the disc it sits on.
    private var badge: some View {
        ZStack {
            Circle().fill(.white).frame(width: 18, height: 18)
            if let outcome = BadgeOutcome(state) {
                Group {
                    switch outcome {
                    case .check:
                        // What shows through the coin (`checkClarity`) is a dark disc, not the white ring.
                        ZStack {
                            Circle().fill(Color(white: 0.18)).frame(width: 15, height: 15)
                            CheckCoin(diameter: 15, spins: !overSheet)
                        }
                    case .clock:
                        // One layer, its hands cut out, so they show the white ring beneath.
                        Image(systemName: "clock.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.orange)
                    case .stop:
                        Image(systemName: "stop.circle.fill").font(.system(size: 15, weight: .bold))
                            .symbolRenderingMode(.palette).foregroundStyle(.white, Color(white: 0.42))
                    case .warning(let colour):
                        Image(systemName: "exclamationmark.circle.fill").font(.system(size: 15, weight: .bold))
                            .symbolRenderingMode(.palette).foregroundStyle(.white, colour)
                    }
                }
                .id(outcome)
                // States only move on, so a later outcome draws over the one it replaces.
                .zIndex(outcome.rank)
                // The one that goes stays opaque until the one coming in has reached its full size over it.
                .transition(.asymmetric(insertion: .scale(scale: 0.3).combined(with: .opacity),
                                        removal: .opacity.animation(Anim.spring(0.01).delay(glide))))
            }
        }
    }
}

/// What a delivery's badge shows once it answered. Sent and Done are both the check, so the check
/// stays put when a sent note's turn ends.
private enum BadgeOutcome: Hashable {
    case check, clock, stop, warning(Color)

    init?(_ state: SendNotice.State) {
        switch state {
        case .inGrace, .sending, .awaitingPerson: return nil
        case .sent, .done: self = .check
        case .queued: self = .clock
        case .cutShort(.interrupted): self = .stop
        case .uncertain, .cutShort(.failed): self = .warning(.orange)
        case .failed, .replyFailed: self = .warning(.red)
        }
    }

    var rank: Double {
        switch self {
        case .check, .clock: return 0
        case .stop, .warning: return 1
        }
    }
}

/// Draws its part of the notice growing out of the middle of the card as the notice lands. Only the
/// drawing grows, so a button takes a press at its full place from the start.
struct GrowsFromCentre: ViewModifier {
    static let card = "send notice"
    let landed: Bool

    func body(content: Content) -> some View {
        content.visualEffect { [landed] part, geometry in
            let place = geometry.bounds(of: .named(Self.card)) ?? CGRect(origin: .zero, size: geometry.size)
            let middle = UnitPoint(x: place.midX / max(geometry.size.width, 1), y: place.midY / max(geometry.size.height, 1))
            return part.scaleEffect(landed ? 1 : 0.3, anchor: middle).opacity(landed ? 1 : 0)
        }
    }
}
