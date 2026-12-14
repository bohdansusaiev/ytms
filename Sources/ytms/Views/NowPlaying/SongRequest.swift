/// Share a fetch across tab lifetimes. Cancelling one waiter must not cancel another's work.
/// Only the owning model caches completed results, so a failed request can be retried.
@MainActor
final class SongRequest<Key: Hashable, Value: Sendable> {
    private var pending: [Key: Task<Value, Error>] = [:]

    func value(for key: Key, fetch: @escaping @MainActor () async throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        if let task = pending[key] { return try await task.value }
        let task = Task { try await fetch() }
        pending[key] = task
        defer { pending[key] = nil }
        return try await task.value
    }
}
