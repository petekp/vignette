import Combine
import SwiftUI

/// One value a setup page reads from the settings. The page is drawn again when that value changes,
/// not on every settings change: SwiftUI going over a page takes longer than a frame, and live ink's
/// choice, which setup makes itself, changes none of what the pages show.
@MainActor
@propertyWrapper
struct SetupSetting<Value: Equatable>: DynamicProperty {
    @StateObject private var watched: Watched

    init(_ value: KeyPath<Settings, Value>) {
        _watched = StateObject(wrappedValue: Watched(value))
    }

    var wrappedValue: Value { watched.value }

    final class Watched: ObservableObject {
        @Published private(set) var value: Value
        private var changes: AnyCancellable?

        init(_ path: KeyPath<Settings, Value>) {
            value = Settings.shared[keyPath: path]
            // The settings say they are about to change, so the new value is read once the change is made.
            changes = Settings.shared.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let now = Settings.shared[keyPath: path]
                    if now != self.value { self.value = now }
                }
            }
        }
    }
}
