import Foundation
import YTMKit

/// What was playing at quit, and Recently played.
extension AppDatabase {
    /// Nothing playing: the queue goes, so the next launch opens on nothing.
    /// `encoded`: its songs' JSON, if it's been made already.
    func saveQueue(_ saved: SavedQueue?, encoded: [String?]? = nil) throws {
        try transaction {
            try exec("DELETE FROM queue; DELETE FROM playback")
            guard let saved else { return }
            try run("INSERT INTO queue (position, item) VALUES (?, ?)", each: saved.items.indices.map { n in
                [.int(Int64(n)), try encoded?[n].map(Value.text) ?? json(saved.items[n])]
            })
            try run("INSERT INTO playback (id, current, seconds, source) VALUES (1, ?, ?, ?)",
                    [.int(Int64(saved.index)), .double(saved.position), saved.source.map(Value.text) ?? .null])
        }
    }

    /// The song and where in it, the queue being the one saved.
    func savePlace(_ saved: SavedQueue) throws {
        try run("UPDATE playback SET current = ?, seconds = ?, source = ? WHERE id = 1",
                [.int(Int64(saved.index)), .double(saved.position), saved.source.map(Value.text) ?? .null])
    }

    func savedQueue() throws -> SavedQueue? {
        guard let row = try rows("SELECT current, seconds, source FROM playback").first, let index = row[0].int else {
            return nil
        }
        let items = try rows("SELECT item FROM queue ORDER BY position").map { try decode(QueueItem.self, $0[0]) }
        return SavedQueue(items: items, index: Int(index), position: row[1].double ?? 0, source: row[2].text)
    }

    /// Newest first: by insertion (`INSERT OR REPLACE` gives a played-again item a new, highest rowid),
    /// not by the clock, which can go back.
    func recentlyPlayed(for account: String, limit: Int) throws -> [ShelfItem] {
        try rows("SELECT item FROM recently_played WHERE account = ? ORDER BY rowid DESC LIMIT ?",
                 [.text(account), .int(Int64(limit))])
            .compactMap { try? decode(ShelfItem.self, $0[0]) }
    }

    /// Puts `item` first (once), and lets the oldest past `limit` go.
    func addRecentlyPlayed(_ item: ShelfItem, for account: String, keeping limit: Int) throws {
        try transaction {
            try run("INSERT OR REPLACE INTO recently_played (account, id, item) VALUES (?, ?, ?)",
                    [.text(account), .text(item.id), try json(item)])
            try run("""
                DELETE FROM recently_played WHERE account = ?1 AND rowid NOT IN
                (SELECT rowid FROM recently_played WHERE account = ?1 ORDER BY rowid DESC LIMIT ?2)
                """, [.text(account), .int(Int64(limit))])
        }
    }

    /// What these accounts played and searched for.
    func forgetRecents(of accounts: [String]) throws {
        try transaction {
            for account in accounts {
                try run("DELETE FROM recently_played WHERE account = ?", [.text(account)])
                try run("DELETE FROM recent_search WHERE account = ?", [.text(account)])
            }
        }
    }

    func removeRecentlyPlayed(_ id: String, for account: String) throws {
        try run("DELETE FROM recently_played WHERE account = ? AND id = ?", [.text(account), .text(id)])
    }

    private func json(_ value: some Encodable) throws -> Value {
        .text(String(bytes: try JSONEncoder().encode(value), encoding: .utf8) ?? "")
    }

    private func decode<T: Decodable>(_ type: T.Type, _ value: Value) throws -> T {
        try JSONDecoder().decode(type, from: Data((value.text ?? "").utf8))
    }
}
