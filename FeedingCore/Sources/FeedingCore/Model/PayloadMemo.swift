import Foundation

/// An entry's details, unpacked once and kept beside it (`docs/planning/24-faster-screens.md`).
/// The screens used to unpack every entry in the log on every redraw, which made the wheels and
/// taps lag more each day as the log grew. The kept copy belongs to the bytes it was unpacked
/// from: an event whose payload changes starts a new memo, and a memo shown other bytes unpacks
/// them again, so a kept copy can never stand for details it wasn't unpacked from. It is never
/// saved, synced or compared: two events are equal, and hash alike, whatever their memos hold.
struct PayloadMemo: Hashable, Sendable {
    private var box = Box()

    static func == (lhs: PayloadMemo, rhs: PayloadMemo) -> Bool { true }
    func hash(into hasher: inout Hasher) {}

    /// A new, empty memo, for an event whose payload has just changed, so the copies made before
    /// the change keep theirs.
    mutating func reset() { box = Box() }

    /// The details in `bytes`, unpacked the first time and kept after that.
    func payload(for bytes: Data?) -> EventPayload? { box.payload(for: bytes) }

    /// Shared by an event's copies; the lock lets the alerts and the screens read it at once.
    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var filled = false
        private var bytes: Data?
        private var payload: EventPayload?

        func payload(for bytes: Data?) -> EventPayload? {
            lock.lock()
            defer { lock.unlock() }
            if filled, self.bytes == bytes { return payload }
            let unpacked = PayloadCoder.decode(EventPayload.self, from: bytes)
            self.bytes = bytes
            payload = unpacked
            filled = true
            return unpacked
        }
    }
}
