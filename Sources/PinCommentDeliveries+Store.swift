import Foundation

// MARK: The store

extension CommentDeliveries {
    func load() {
        guard let store, let data = try? Data(contentsOf: store) else { return }
        guard let read = try? JSONDecoder().decode([Delivery].self, from: data) else {
            return Log.write("[comments] error the delivery records at \(store.path) did not decode")
        }
        sends = read.filter { $0.request != nil }
        // A line still going when the app stopped may or may not have reached its session.
        deliveries = read.filter { $0.request == nil }.map { delivery in
            var delivery = delivery
            if delivery.status == .sending { delivery.status = .uncertain }
            return delivery
        }
        // A line Codex still held is watched again, as often as its age calls for (`QueueWatch.nextLook`).
        for delivery in deliveries where delivery.status == .queued {
            watchQueue(delivery, waited: Date().timeIntervalSince(delivery.at))
        }
    }

    /// Writes the store. With `later` it is written off the main thread, and `finishSaves` waits for it.
    func save(later: Bool = false) {
        // Lines and Sends go oldest first together, so no Send's words go while an older line stays.
        let times = (deliveries + sends).map(\.at).sorted()
        if times.count > Self.kept {
            let oldestKept = times[times.count - Self.kept]
            let pruned = deliveries.filter { $0.at < oldestKept }.map(\.id)
            deliveries.removeAll { $0.at < oldestKept }
            sends.removeAll { $0.at < oldestKept }
            pruned.forEach(forget)
        }
        guard let store else { return }
        let records = deliveries + sends
        let write: @Sendable () -> Void = {
            do {
                try FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(records).write(to: store, options: .atomic)
            } catch {
                Log.write("[comments] error \(CommandError.writeFailed.rawValue) \(store.path): \(error.localizedDescription)")
            }
        }
        if later { saves.async(execute: write) } else { saves.sync(execute: write) }
    }

    /// Waits until everything saved so far is on disk.
    func finishSaves() { saves.sync {} }
}
