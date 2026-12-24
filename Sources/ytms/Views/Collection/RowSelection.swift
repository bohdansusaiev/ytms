/// The rows chosen in a list, as Finder and Music choose them: a click chooses one, ⌘-click adds one or
/// takes it out, ⇧-click chooses the run from the last row clicked (⌘⇧-click adds it), Select All chooses them
/// all.
struct RowSelection<ID: Hashable>: Equatable {
    private(set) var ids: Set<ID> = []
    /// Where a ⇧-click runs from: the row clicked (or ⌘-clicked) last. A ⇧-click leaves it, so the next one runs
    /// from the same row.
    private(set) var anchor: ID?

    var isEmpty: Bool { ids.isEmpty }

    func contains(_ id: ID) -> Bool { ids.contains(id) }

    /// A click on `id`; `order` is the list's rows, top to bottom, for a ⇧-click's run.
    mutating func click(_ id: ID, command: Bool = false, shift: Bool = false, in order: [ID] = []) {
        if shift, let anchor, let from = order.firstIndex(of: anchor), let to = order.firstIndex(of: id) {
            let run = Set(order[min(from, to)...max(from, to)])
            ids = command ? ids.union(run) : run
            return
        }
        if !command {
            ids = [id]
        } else if ids.remove(id) == nil {
            ids.insert(id)
        }
        anchor = id
    }

    /// A right-click: a row not chosen becomes the only one, so the menu is about it; one chosen leaves them be.
    mutating func pick(_ id: ID) {
        guard !ids.contains(id) else { return }
        ids = [id]
        anchor = id
    }

    /// The song that plays has changed: where its row alone was chosen, the new song's is now, the nearest of `rows`
    /// that has it, or none is. Rows chosen for something else stay.
    mutating func follow<Song: Equatable>(from old: Song?, to new: Song?, in rows: [(id: ID, song: Song)]) {
        guard let old, let new, ids.count == 1, let from = rows.firstIndex(where: { ids.contains($0.id) }),
              rows[from].song == old else { return }
        let next = rows.indices.filter { rows[$0].song == new }
            .min { (abs($0 - from), -$0) < (abs($1 - from), -$1) }   // twice as near: the one below, as Next goes
        guard let next else { return clear() }
        ids = [rows[next].id]
        anchor = rows[next].id
    }

    mutating func selectAll(_ order: [ID]) {
        ids = Set(order)
        if anchor == nil { anchor = order.first }
    }

    mutating func clear() {
        ids = []
        anchor = nil
    }
}
