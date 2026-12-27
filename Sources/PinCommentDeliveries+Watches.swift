import Foundation

// MARK: Watching the turn a delivered comment started, and the Codex queue that holds its line

extension CommentDeliveries {
    func watchTurn(_ id: String) {
        guard let destination = destinations[id], connections[destination.address.client]?.reportsTurns == true else { return }
        turns[id] = CommentTurnWatch(since: now())
        lookAtTurn(id, after: 0.5)
    }

    private func lookAtTurn(_ id: String, after delay: TimeInterval) {
        schedule(delay) { [weak self] in
            guard let self, turns[id] != nil, let destination = destinations[id], let connection = connections[destination.address.client] else { return }
            DispatchQueue.global(qos: .utility).async {
                let turn = connection.turn(of: destination)
                DispatchQueue.main.async { MainActor.assumeIsolated { self.looked(id, turn) } }
            }
        }
    }

    private func looked(_ id: String, _ turn: SessionTurn?) {
        guard var watch = turns[id], let delivery = deliveries.first(where: { $0.id == id }) else { return }
        let effect = watch.look(turn, at: now())
        turns[id] = watch
        switch effect {
        case .wait:
            lookAtTurn(id, after: 1)
        case .started:
            Log.write("[comments] working \(id) \(delivery.address.description)")
            changed(ScreenshotKey(asGiven: delivery.file))
            lookAtTurn(id, after: 1)
        case .ended:
            turns[id] = nil
            if watch.working {
                Log.write("[comments] turn ended \(id) after=\(Int((now() - watch.since) * 1000))ms")
                changed(ScreenshotKey(asGiven: delivery.file))
            }
        }
    }

    /// Watches the queue that holds `delivery`'s line, which has waited `waited` seconds there.
    func watchQueue(_ delivery: Delivery, waited: TimeInterval = 0) {
        guard let line = delivery.line else { return }
        queues[delivery.id] = QueueWatch(line: line, queued: now() - waited, shown: delivery.reason)
        lookAgain(delivery.id)
    }

    private func lookAgain(_ id: String) {
        guard let watch = queues[id] else { return }
        schedule(watch.nextLook(at: now())) { [weak self] in
            guard let self, let watch = queues[id], let delivery = deliveries.first(where: { $0.id == id }),
                  let connection = connections[delivery.client] else { return }
            // A Send's line names its request's folder, and a comment's own line names its pins.
            let marker = joinedSend(delivery) ? id : delivery.pins.first?.uuidString
            DispatchQueue.global(qos: .utility).async {
                let state = connection.look(at: watch.line, carrying: marker) ?? .unread(detail: "\(connection.client.label) has no queue")
                DispatchQueue.main.async { MainActor.assumeIsolated { self.lookedAtQueue(id, watch.line, state) } }
            }
        }
    }

    private func lookedAtQueue(_ id: String, _ line: QueuedLine, _ state: QueuedLine.State) {
        guard var watch = queues[id], watch.line == line, let index = deliveries.firstIndex(where: { $0.id == id }) else { return }
        let effect = watch.look(state, at: now())
        queues[id] = watch
        let file = ScreenshotKey(asGiven: deliveries[index].file)
        switch effect {
        case .wait:
            lookAgain(id)
        case .logUnread(let detail):
            Log.write("[comments] queue unread \(id) line=\(line.id): \(detail)")
            lookAgain(id)
        case .show(let hold):
            if deliveries[index].reason != hold.reason {
                deliveries[index].reason = hold.reason
                save()
                changed(file)
            }
            lookAgain(id)
        case .taken:
            Log.write("[comments] taken \(id) line=\(line.id)")
            settle(index, .sent, reason: nil)
            watchTurn(id)
            changed(file)
        case .removed:
            Log.write("[comments] removed in session \(id) line=\(line.id)")
            settle(index, .failed, reason: Self.removedReason)
            changed(file)
        case .threadGone(let detail):
            Log.write("[comments] error thread gone \(id) line=\(line.id) \(detail)")
            settle(index, .failed, reason: ScreenshotRequests.threadGoneReason)
            changed(file)
        }
    }

    /// The queue let go of delivery `index`'s line: its watch ends and the delivery reads `status`.
    private func settle(_ index: Int, _ status: Status, reason: String?) {
        queues[deliveries[index].id] = nil
        deliveries[index].status = status
        deliveries[index].reason = reason
        deliveries[index].line = nil
        save()
    }

    static let removedReason = "It was removed from the thread's queue in Codex."
}
