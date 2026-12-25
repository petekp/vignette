import Foundation

/// The keys typed from a press that may open the note's field until that field has the keys, in order. A press
/// that comes while they wait starts its own, so each key goes to the field its press opened. `LiveKeyTap`
/// keeps them, and `LiveInk.holdKeyTap` says where they go.
struct WaitingKeys<Key> {
    /// How long after the press, or after its button came up, the keys may wait. A field that opens over a menu
    /// waits up to `LiveInk.revealLimit` for the menu's picture and then for the menu to close.
    static var limit: TimeInterval { 2 }

    private var keys: [(press: Int, key: Key)] = []
    /// The keys that went down while waiting and have not come up: their repeats and releases wait too.
    private var down: Set<UInt32> = []
    private(set) var lastPress = 0
    private var settledPress = 0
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
        keys.append((lastPress, key))
        return true
    }

    /// A key came up with no press waiting.
    mutating func released(_ keyCode: UInt32) { down.remove(keyCode) }

    /// The next key for the field that press `press` opened. Nil once none is left, and from then on that
    /// press's keys go on as they are typed.
    mutating func next(for press: Int) -> Key? {
        if let first = keys.first, first.press <= press { return keys.removeFirst().key }
        settledPress = max(settledPress, min(press, lastPress))
        return nil
    }

    /// Every key up to press `press`, which has no field to come. Later keys go on as they are typed.
    mutating func end(_ press: Int) -> [Key] {
        var ended: [Key] = []
        while let key = next(for: press) { ended.append(key) }
        return ended
    }

    /// Every key, once they have waited `limit` with the button up.
    mutating func endIfLate(isButtonDown: Bool, at now: TimeInterval) -> [Key] {
        if isButtonDown { since = now }
        guard isWaiting, now - since >= Self.limit else { return [] }
        return end(lastPress)
    }
}
