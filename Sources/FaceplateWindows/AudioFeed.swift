import FaceplateCore
import FaceplateWin32

/// Owns audio capture for one deck and publishes `SpectrumFrame`s when the deck asks, like FaceplateAudioMac's
/// AudioFeed. Windows sends no notice when apps start or stop playing, so the feed checks every two seconds.
final class AudioFeed {
    private(set) var state: CaptureState = .idle
    private(set) var requested: AudioSource = .system

    private let ring = SampleRing()
    private var capture: OpaquePointer?
    private var target: CaptureTarget<UInt32>?
    private var analyzer: SpectrumAnalyzer
    private var stopped = true
    private var lastCheck = 0.0
    private var lastWriteCount = 0
    private let silence = [Float](repeating: 0, count: SpectrumAnalyzer.fftSize)

    init(style: SpectrumStyle) {
        analyzer = SpectrumAnalyzer(style: style, sampleRate: 48_000)
    }

    deinit { close() }

    /// Safe to call repeatedly. The same choice keeps the running capture.
    func select(_ source: AudioSource) {
        requested = source
        stopped = false
        reconcile()
    }

    /// Releases the capture until the next `select`.
    func stop() {
        stopped = true
        close()
        state = .idle
    }

    func setStyle(_ style: SpectrumStyle) {
        guard style != analyzer.style else { return }
        analyzer = SpectrumAnalyzer(style: style, sampleRate: analyzer.sampleRate)
    }

    /// No new samples counts as silence, so the bars fall instead of freezing on the last window.
    /// Loopback capture delivers nothing at all while nothing plays.
    func frame(dt: Double) -> SpectrumFrame {
        let now = fp_now()
        if now - lastCheck >= 2 {
            lastCheck = now
            reconcile()
        }
        let count = ring.writeCount
        defer { lastWriteCount = count }
        guard capture != nil, count != lastWriteCount else { return analyzer.process(silence, dt: dt) }
        return analyzer.process(ring.latest(SpectrumAnalyzer.fftSize), dt: dt)
    }

    private func close() {
        if let capture { fp_capture_stop(capture) }
        capture = nil
        target = nil
    }

    private func reconcile() {
        guard !stopped else { return }
        // The output device changed or went away: start again on the new default.
        if let capture, fp_capture_alive(capture) == 0 { close() }
        let (want, wantState) = CaptureTarget<UInt32>.resolve(requested) { id in
            AudioApp.running().first { $0.id == id }?.pid
        }
        guard want != target || capture == nil else {
            state = wantState
            return
        }
        close()
        let pid: UInt32 = switch want {
        case .system: 0
        case .app(let pid): pid
        }
        var rate = 0.0
        var error = [CChar](repeating: 0, count: 256)
        let context = Unmanaged.passUnretained(ring).toOpaque()
        let started = fp_capture_start(pid, { context, mono, frames in
            // The capture thread. The ring is the only thing it touches.
            let ring = Unmanaged<SampleRing>.fromOpaque(context!).takeUnretainedValue()
            ring.write(count: Int(frames)) { mono![$0] }
        }, context, &rate, &error, Int32(error.count))
        guard let started else {
            state = .failed(String(cString: error))
            return
        }
        if rate > 0, rate != analyzer.sampleRate {
            analyzer = SpectrumAnalyzer(style: analyzer.style, sampleRate: rate)
        }
        capture = started
        target = want
        state = wantState
    }
}

/// The apps "Listen To" can pick: apps with an audio session on the default output device.
/// An app's id is its executable's file name, such as "spotify.exe".
struct AudioApp {
    let id: BundleID
    let name: String
    let pid: UInt32
    let playing: Bool

    static func running() -> [AudioApp] {
        var apps = [FPAudioApp](repeating: FPAudioApp(), count: 64)
        let count = Int(fp_audio_apps(&apps, Int32(apps.count)))
        return apps.prefix(count).map { app in
            AudioApp(id: BundleID(string(app.exe)), name: string(app.name), pid: app.pid, playing: app.active != 0)
        }
        .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    /// The app's name while it runs, or its file name without ".exe" when it doesn't.
    static func name(of id: BundleID) -> String {
        if let app = running().first(where: { $0.id == id }) { return app.name }
        return id.raw.hasSuffix(".exe") ? String(id.raw.dropLast(4)) : id.raw
    }

    private static func string<T>(_ tuple: T) -> String {
        withUnsafeBytes(of: tuple) { raw in String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
