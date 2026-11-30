import Synchronization

/// Mono samples from the realtime audio thread to the render thread.
/// One writer, one reader, no locks. The reader copies the latest window. If the writer laps it
/// mid-copy, one frame shows slightly mixed audio, which is harmless for a visualizer.
public final class SampleRing: Sendable {
    public let capacity = 1 << 15
    private nonisolated(unsafe) let storage: UnsafeMutablePointer<Float>
    private let written = Atomic<Int>(0)

    public init() {
        storage = .allocate(capacity: capacity)
        storage.initialize(repeating: 0, count: capacity)
    }

    deinit { storage.deallocate() }

    /// Realtime thread only. `sample(i)` returns frame i, already mixed to mono.
    public func write(count: Int, _ sample: (Int) -> Float) {
        let start = written.load(ordering: .relaxed)
        let mask = capacity - 1
        for i in 0..<count { storage[(start + i) & mask] = sample(i) }
        written.store(start + count, ordering: .releasing)
    }

    /// Total samples written so far. If it hasn't moved since the last read, no audio arrived.
    public var writeCount: Int { written.load(ordering: .acquiring) }

    public func latest(_ n: Int) -> [Float] {
        let end = written.load(ordering: .acquiring)
        let mask = capacity - 1
        return (0..<n).map { storage[(end - n + $0) & mask] }
    }
}
