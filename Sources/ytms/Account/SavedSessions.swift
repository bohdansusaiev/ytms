import Foundation
import Synchronization

/// Keychain writes, in order and off the main thread and the request path: a write can wait on macOS asking whether
/// ytms may use its own item, and nothing else should wait with it.
final class SavedSessions: Sendable {
    static let shared = SavedSessions { Keychain.set($0, for: $1) }

    private let queue = DispatchQueue(label: "ytms.keychain", qos: .utility)
    private let write: @Sendable (_ cookies: String?, _ key: String) -> Bool
    /// Signed out of. An answer still on its way as that happens brings new cookies, which would put the session back
    /// in the Keychain, where nothing would ever delete it. A key is never used again: a new sign-in gets its own.
    private let forgotten = Mutex<Set<String>>([])

    init(write: @escaping @Sendable (_ cookies: String?, _ key: String) -> Bool) { self.write = write }

    func save(_ cookies: String, as key: String) {
        queue.async { [self] in
            guard !forgotten.withLock({ $0.contains(key) }) else { return }
            if !write(cookies, key) { devLog("keychain: couldn't save the session") }
        }
    }

    func forget(_ key: String) {
        forgotten.withLock { _ = $0.insert(key) }
        queue.async { [self] in _ = write(nil, key) }
    }

    /// Once everything asked for so far has been written.
    func settle() async { await withCheckedContinuation { done in queue.async { done.resume() } } }
}
