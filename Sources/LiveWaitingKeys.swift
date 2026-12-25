import Foundation

/// The keys typed from a press that may open the note's field until that field has the keys, in order. A press
/// that comes while they wait starts its own, so each key goes to the field its press opened. `LiveKeyTap`
/// keeps them, and `LiveInk.holdKeyTap` says where they go.
struct WaitingKeys<Key> {
    /// How long after the press, or after its button came up, the keys may wait. A field that opens over a menu
    /// waits up to `LiveInk.revealLimit` for the menu's picture and then for the menu to close.
    static var limit: TimeInterval { 2 }

    private struct Waiting {
        let press: Int
        let keyCode: UInt32
        let isDown: Bool
        let key: Key
    }

    private var keys: [Waiting] = []
    /// The keys that went down while waiting and have not come up: their repeats and releases wait too.
    private var down: Set<UInt32> = []
    private(set) var lastPress = 0
    private var settledPress = 0
    /// The keys whose press the field took and that have not come up.
    private var takenByField: Set<UInt32> = []
    /// How many key events are on their way back to the app in front.
    private var goingBack = 0
    private var since: TimeInterval = 0

    var isWaiting: Bool { isWaiting(for: lastPress) }

    /// Whether the keys of press `press`, or of one before it, wait for a place to go.
    func isWaiting(for press: Int) -> Bool { settledPress < min(press, lastPress) }

    /// The button went down at `now`, in seconds. Answers the press's number.
    mutating func pressed(at now: TimeInterval) -> Int {
        lastPress += 1
        since = now
        return lastPress
    }

    /// Takes a key event to wait, or answers false for one that goes on: with no press waiting, and the repeats
    /// and the release of a key that went down before the press.
    mutating func take(_ key: Key, keyCode: UInt32, isDown: Bool, isRepeat: Bool) -> Bool {
        guard isWaiting else { return false }
        if isDown {
            guard !isRepeat || down.contains(keyCode) else { return false }
            down.insert(keyCode)
        } else {
            guard down.remove(keyCode) != nil else { return false }
        }
        keys.append(Waiting(press: lastPress, keyCode: keyCode, isDown: isDown, key: key))
        return true
    }

    /// Whether `keyCode` went down while waiting and has not come up.
    func isDown(_ keyCode: UInt32) -> Bool { down.contains(keyCode) }

    /// A key came up with no press waiting.
    mutating func released(_ keyCode: UInt32) {
        down.remove(keyCode)
        takenByField.remove(keyCode)
    }

    /// The next key for the field that press `press` opened. Nil once none is left, and from then on that
    /// press's keys go on as they are typed.
    mutating func next(for press: Int) -> Key? {
        if let first = keys.first, first.press <= press {
            if first.isDown { takenByField.insert(first.keyCode) } else { takenByField.remove(first.keyCode) }
            return keys.removeFirst().key
        }
        settledPress = max(settledPress, min(press, lastPress))
        return nil
    }

    /// Every key up to press `press`, which no field will take, but not the repeats and the release of a key the
    /// field took. Later keys go on as they are typed.
    mutating func end(_ press: Int) -> [Key] {
        var ended: [Key] = []
        while let first = keys.first, first.press <= press {
            let isFieldsKey = takenByField.contains(first.keyCode)
            if isFieldsKey, !first.isDown { takenByField.remove(first.keyCode) }
            if !isFieldsKey { ended.append(first.key) }
            keys.removeFirst()
        }
        settledPress = max(settledPress, min(press, lastPress))
        return ended
    }

    /// `end`, for keys that go back to the app in front. Until each has `cameBack`, a key typed goes back behind them.
    mutating func endToGiveBack(_ press: Int) -> [Key] {
        let ended = end(press)
        goBack(ended.count)
        return ended
    }

    /// `count` keys that waited go back to the app in front.
    mutating func goBack(_ count: Int) { goingBack += count }

    /// Whether a key typed now must be posted behind the ones on their way back. If so, it is on its way too.
    mutating func followsKeysGoingBack() -> Bool {
        guard goingBack > 0 else { return false }
        goingBack += 1
        return true
    }

    /// A key given back passed the tap on its way to the app in front.
    mutating func cameBack() { goingBack = max(0, goingBack - 1) }

    /// Every key, to give back, once they have waited `limit` with the button up.
    mutating func endIfLate(isButtonDown: Bool, at now: TimeInterval) -> [Key] {
        if isButtonDown { since = now }
        guard isWaiting, now - since >= Self.limit else { return [] }
        return endToGiveBack(lastPress)
    }
}
