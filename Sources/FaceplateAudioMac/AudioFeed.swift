import CoreAudio
import Foundation
import FaceplateCore

/// Owns audio capture for one deck and publishes `SpectrumFrame`s when the renderer asks.
/// The user picks a source. `reconcile()` turns that choice plus the live process list into one tap.
@MainActor
public final class AudioFeed {
    public typealias State = CaptureState

    public private(set) var state: State = .idle {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    public var onStateChange: ((State) -> Void)?
    public private(set) var requested: AudioSource = .system

    private let ring = SampleRing()
    private var capture: TapCapture?
    private var target: TapTarget?
    private var analyzer: SpectrumAnalyzer
    private var listener: AudioObjectPropertyListenerBlock?

    public init(style: SpectrumStyle) {
        analyzer = SpectrumAnalyzer(style: style, sampleRate: 48_000)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.reconcile() }
        }
        var addr = address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main, block)
        listener = block
    }

    isolated deinit {
        if let listener {
            var addr = address(kAudioHardwarePropertyProcessObjectList)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main, listener)
        }
    }

    /// Safe to call repeatedly. The same choice keeps the running tap.
    public func select(_ source: AudioSource) {
        requested = source
        stopped = false
        reconcile()
    }

    /// Releases the tap. It stays released, even as apps start and stop playing, until the next `select`.
    public func stop() {
        stopped = true
        generation += 1
        pending = nil
        capture = nil
        target = nil
        state = .idle
    }

    private var stopped = false

    public func setStyle(_ style: SpectrumStyle) {
        guard style != analyzer.style else { return }
        analyzer = SpectrumAnalyzer(style: style, sampleRate: analyzer.sampleRate)
    }

    /// A paused app or a fresh tap can deliver no samples at all. That counts as silence, so the bars
    /// fall instead of freezing on the last window. With no capture the analyzer still runs, so bars decay smoothly.
    public func frame(dt: Double) -> SpectrumFrame {
        let count = ring.writeCount
        defer { lastWriteCount = count }
        guard capture != nil, count != lastWriteCount else {
            return analyzer.process(silence, dt: dt)
        }
        return analyzer.process(ring.latest(SpectrumAnalyzer.fftSize), dt: dt)
    }

    private var lastWriteCount = 0
    private let silence = [Float](repeating: 0, count: SpectrumAnalyzer.fftSize)

    private func reconcile() {
        guard !stopped else { return }
        let (resolved, wantState) = CaptureTarget.resolve(requested) { id in
            let objects = ProcessList.objects(for: id)
            return objects.isEmpty ? nil : objects
        }
        let want: TapTarget = switch resolved {
        case .system: .system
        case .app(let objects): .processes(objects)
        }
        guard want != target || (capture == nil && pending == nil) else {
            if pending == nil { state = wantState }
            return
        }
        guard want != pending else { return }
        // Creating a tap blocks while macOS shows its audio permission prompt, which on first launch and after
        // every rebuild of the ad-hoc signed app waits for the user. Build it off the main thread, so the deck
        // keeps drawing meanwhile. A newer request while one is pending wins: the stale tap is dropped.
        capture = nil
        target = nil
        pending = want
        generation += 1
        let generation = generation, ring = ring
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result<Box<TapCapture>, any Error> { Box(try TapCapture(want, into: ring)) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.finish(result, for: want, generation: generation, state: wantState) }
            }
        }
    }

    /// The tap being created, if any.
    private var pending: TapTarget?
    private var generation = 0

    private func finish(_ result: Result<Box<TapCapture>, any Error>, for want: TapTarget, generation: Int, state wantState: State) {
        guard generation == self.generation else { return }
        pending = nil
        guard !stopped else { return }
        switch result {
        case .success(let box):
            let next = box.value
            if next.sampleRate != analyzer.sampleRate {
                analyzer = SpectrumAnalyzer(style: analyzer.style, sampleRate: next.sampleRate)
            }
            capture = next
            target = want
            state = wantState
            // The app may have come or gone while the tap was being made.
            reconcile()
        case .failure(let error):
            // The next change to the process list, or the next `select`, tries again.
            state = .failed(String(describing: error))
        }
    }
}

/// Carries a tap from the queue that made it to the main actor. Nothing else touches it in between.
private final class Box<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}
