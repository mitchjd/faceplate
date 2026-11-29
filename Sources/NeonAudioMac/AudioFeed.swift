import CoreAudio
import Foundation
import NeonCore

/// Owns audio capture for one deck and publishes `SpectrumFrame`s when the renderer asks.
/// The user picks a source. `reconcile()` turns that choice plus the live process list into one tap.
@MainActor
public final class AudioFeed {
    public enum State: Equatable, Sendable {
        case idle
        case running(AudioSource)
        /// The chosen app has no audio process right now, so the feed shows system audio until it returns.
        case sourceGone(BundleID)
        case failed(String)
    }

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
        let want: TapTarget
        let wantState: State
        switch requested {
        case .system:
            (want, wantState) = (.system, .running(.system))
        case .app(let id):
            let objects = ProcessList.objects(for: id)
            (want, wantState) = objects.isEmpty ? (.system, .sourceGone(id)) : (.processes(objects), .running(.app(id)))
        }
        guard want != target || capture == nil else {
            state = wantState
            return
        }
        capture = nil
        do {
            let next = try TapCapture(want, into: ring)
            if next.sampleRate != analyzer.sampleRate {
                analyzer = SpectrumAnalyzer(style: analyzer.style, sampleRate: next.sampleRate)
            }
            capture = next
            target = want
            state = wantState
        } catch {
            target = nil
            state = .failed(String(describing: error))
        }
    }
}
