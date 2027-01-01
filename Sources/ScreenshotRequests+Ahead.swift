import Foundation

/// A live ink comment's request is written before it is stored, while the comment's pins fly. Storing it is then a few renames, since
/// one slow write on the main thread holds up the frames of the flight.
extension ScreenshotRequests {
    /// What `storeAhead` writes for a request.
    struct Ahead {
        let record: Record
        /// The open request that is to make room for this one, as its record will say once it is cleared. Nil when there is room.
        let clearing: Record?
    }

    /// Where requests wait to be stored. Its name is no request's id, so `load` passes over it.
    private var aheadRoot: URL { root.appendingPathComponent("ahead") }

    private func aheadDirectory(_ request: String) -> URL { aheadRoot.appendingPathComponent(request) }

    /// Where the record of the request that makes room for `request` waits, as cleared.
    private func clearedFile(_ request: String) -> URL { aheadDirectory(request).appendingPathExtension("cleared.json") }

    var openRequests: [Record] { requests.values.filter { $0.status != .cleared }.sorted { $0.created < $1.created } }

    /// Writes the files of the request `id`, which `send` stores next, off the main thread. They are written in the order asked for.
    /// The request that makes room for it stays as it is on disk: its cleared record waits beside them.
    func storeAhead(_ picture: Picture, as id: String, source: ScreenshotKey, to destination: AgentDestination, message: String?, cardTitle: String?,
                    done: @escaping (Refusal?) -> Void) {
        let open = openRequests
        // Those on their way already clear the oldest ones.
        let excess = open.count + ahead.count - Self.maxLiveRequests
        var clearing = open.indices.contains(excess) ? open[excess] : nil
        clearing?.clear(takenBack: false)
        let directory = aheadDirectory(id), clearedFile = clearedFile(id)
        let ahead = Ahead(record: Record(sending: picture, as: id, from: source, to: destination, message: message, cardTitle: cardTitle),
                          clearing: clearing)
        self.ahead[id] = ahead
        let ticket = ReplyProtocol.Ticket(for: id, in: ReplyProtocol.requestDirectory(root: root, requestID: id))
        aheadQueue.async {
            var failure: Error?
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try picture.store(in: directory)
                try self.encode(ticket, to: directory.appendingPathComponent("ticket.json"))
                try self.encode(ahead.record, to: directory.appendingPathComponent(Self.recordFileName))
                if let clearing = ahead.clearing { try self.encode(clearing, to: clearedFile) }
            } catch { failure = error }
            let refusal = failure.map { error in
                Log.write("[send] error \(CommandError.writeFailed.rawValue) \(directory.path): \(error.localizedDescription)")
                return Refusal(reason: SubmissionOutcome.notSaved(error))
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(refusal) } }
        }
    }

    /// Makes the folder `storeAhead` wrote the folder of `request`.
    func takeAhead(_ request: String, into directory: URL) throws { try move(aheadDirectory(request), to: directory) }

    /// Puts the cleared record `storeAhead` wrote in place of the one on disk, when it says what `record` does. False when `record` is
    /// still to be written, as when something else deleted its folder.
    func takeCleared(_ ahead: Ahead?, as record: Record) -> Bool {
        guard let ahead, ahead.clearing == record else { return false }
        let place = ReplyProtocol.requestDirectory(root: root, requestID: record.id).appendingPathComponent(Self.recordFileName)
        clearedFolders.forget(record.id)
        do { try move(clearedFile(ahead.record.id), to: place) } catch {
            Log.write("[requests] the cleared record of \(record.id) is written again: \(error.localizedDescription)")
            return false
        }
        return true
    }

    /// Takes away a cleared record that was not used: another request made room, or none had to.
    func discardCleared(_ ahead: Ahead) {
        let file = clearedFile(ahead.record.id)
        aheadQueue.async { self.remove(file) }
    }

    /// Takes away the files of a request that is not stored after all.
    func discardAhead(_ request: String) {
        ahead[request] = nil
        remove(aheadDirectory(request))
        remove(clearedFile(request))
        if requests[request] == nil { remove(ReplyProtocol.requestDirectory(root: root, requestID: request)) }
    }

    /// Removes what an earlier launch wrote for requests it never stored. The comment's card and its drawing were on disk first.
    func clearAhead() { remove(aheadRoot) }

    private nonisolated func move(_ file: URL, to place: URL) throws {
        guard rename(file.path, place.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    private nonisolated func remove(_ file: URL) {
        do { try FileManager.default.removeItem(at: file) }
        catch where (error as NSError).code == NSFileNoSuchFileError {}
        catch { Log.write("[requests] error cleanup \(file.lastPathComponent): \(error.localizedDescription)") }
    }
}

extension ScreenshotRequests.Record {
    /// The record of a send that is not handed to its client yet.
    init(sending picture: ScreenshotRequests.Picture, as id: String, from source: ScreenshotKey, to destination: AgentDestination, message: String?,
         cardTitle: String?, picked: Decision.Picked? = nil, handPicked: Bool = false, typed: String? = nil) {
        // A New session row names no session yet. The one Vignette starts gets its id now, so the
        // start, the inbox check and a reply's card all name that session.
        var (destinationID, address) = (destination.id, destination.address)
        if case .new = destination.start {
            destinationID = UUID().uuidString.lowercased()
            address = .claudeSession(destinationID)
        }
        self.init(id: id, created: Date(), destinationID: destinationID,
                  destinationName: destination.name, address: address,
                  addressGuard: address.guardTier, source: source.url.lastPathComponent,
                  sourceKey: source.path, status: .prepared, detail: "", start: destination.start,
                  unchanged: picture.isUnchanged ? true : nil, cardTitle: cardTitle, message: message,
                  pins: Self.SentPin.carried(by: picture.pins), picked: picked, handPick: handPicked ? address : nil,
                  typed: typed == message ? nil : typed)
    }
}

extension ReplyProtocol.Ticket {
    /// A new ticket for replies to `request`, whose folder is or will be `directory`.
    init(for request: String, in directory: URL) {
        self.init(requestID: request, secret: ReplyProtocol.newSecret(), requestDirectory: directory.path, app: Bundle.main.bundlePath)
    }
}
