import Foundation

/// Saves what's playing every so often, besides at quit, so a crash or a power cut costs at most the last moments.
/// Looks only at what changed: the queue is written whole when it has, else the song and where in it.
@MainActor
final class QueueSaver {
    static let interval = Duration.seconds(15)

    private let player: Player
    private let database: AppDatabase
    private var last: SavedQueue?
    private var saving: Task<Void, Never>?

    init(player: Player, database: AppDatabase) {
        self.player = player
        self.database = database
        last = player.saved
    }

    func start() {
        saving = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.interval)
                await self?.saveInTheBackground()
            }
        }
    }

    /// A new queue is encoded off the main thread: a few thousand songs held it up for a tenth of a second.
    private func saveInTheBackground() async {
        let now = player.saved
        guard let now, now.items != last?.items else { return save() }
        let songs = await Self.encoded(now.items)
        do {
            try database.saveQueue(now, encoded: songs)
            last = now
        } catch {
            devLog("database: couldn't save the queue: \(error)")
        }
    }

    @concurrent nonisolated private static func encoded(_ items: [QueueItem]) async -> [String?] {
        items.map { (try? JSONEncoder().encode($0)).flatMap { String(bytes: $0, encoding: .utf8) } }
    }

    func save() {
        let now = player.saved
        guard now != last else { return }
        do {
            if let now, let last, now.items == last.items {
                try database.savePlace(now)
            } else {
                try database.saveQueue(now)
            }
            last = now
        } catch {
            devLog("database: couldn't save the queue: \(error)")
        }
    }
}
