import Foundation

/// Turns the latest window of mono samples into bar and peak levels.
/// It has no I/O and no clock. The caller passes `dt`, so tests drive it with synthetic signals.
public struct SpectrumAnalyzer {
    public static let fftSize = 2048

    public let style: SpectrumStyle
    public let sampleRate: Double
    private let fft: FFT
    private let window: [Float]
    /// For each band, the FFT bin range it covers.
    private let bandBins: [ClosedRange<Int>]
    private var levels: [Float]
    private var peaks: [Float]
    private var peakTimers: [Double]
    private var input: [Float]
    private var magnitudes: [Float]
    private var re: [Float]
    private var im: [Float]

    public init(style: SpectrumStyle, sampleRate: Double) {
        self.style = style
        self.sampleRate = sampleRate
        let n = Self.fftSize
        fft = FFT(size: n)
        window = (0..<n).map { 0.5 * (1 - Float(cos(2 * Double.pi * Double($0) / Double(n)))) }
        bandBins = Self.bandBins(style: style, sampleRate: sampleRate, fftSize: n)
        levels = Array(repeating: 0, count: style.bands)
        peaks = Array(repeating: 0, count: style.bands)
        peakTimers = Array(repeating: 0, count: style.bands)
        input = Array(repeating: 0, count: n)
        magnitudes = Array(repeating: 0, count: n / 2)
        re = Array(repeating: 0, count: n)
        im = Array(repeating: 0, count: n)
    }

    /// Log-spaced bands between minHz and maxHz. Every band gets at least one bin.
    static func bandBins(style: SpectrumStyle, sampleRate: Double, fftSize: Int) -> [ClosedRange<Int>] {
        let binHz = sampleRate / Double(fftSize)
        let lastBin = fftSize / 2 - 1
        let maxHz = min(style.maxHz, sampleRate / 2)
        let ratio = maxHz / style.minHz
        return (0..<style.bands).map { b in
            let lo = style.minHz * pow(ratio, Double(b) / Double(style.bands))
            let hi = style.minHz * pow(ratio, Double(b + 1) / Double(style.bands))
            let first = min(lastBin, max(1, Int((lo / binHz).rounded())))
            let last = min(lastBin, max(first, Int((hi / binHz).rounded()) - 1))
            return first...last
        }
    }

    /// `samples` holds the most recent `fftSize` mono samples. Fewer are zero-padded at the front.
    public mutating func process(_ samples: [Float], dt: Double) -> SpectrumFrame {
        let n = Self.fftSize
        let take = min(n, samples.count)
        let pad = n - take
        var silent = true
        for i in 0..<n {
            let x = i < pad ? 0 : samples[samples.count - take + i - pad]
            if x != 0 { silent = false }
            input[i] = x * window[i]
        }

        // Digital silence needs no FFT. The bars still fall at their normal rate.
        if silent {
            for b in 0..<style.bands { step(band: b, target: 0, dt: dt) }
            return SpectrumFrame(levels: levels, peaks: peaks)
        }
        fft.magnitudes(of: input, into: &magnitudes, re: &re, im: &im)
        // A Hann window halves a sine's amplitude and the FFT scales it by n / 2,
        // so 4 / n makes a full-scale sine read 1.0 in its bin.
        let scale = 4 / Float(n)

        for b in 0..<style.bands {
            let peakMag = magnitudes[bandBins[b]].max()! * scale
            let db = 20 * log10(max(Double(peakMag), 1e-9))
            let target = Float(min(1, max(0, 1 - db / style.floorDB)))
            step(band: b, target: target, dt: dt)
        }
        return SpectrumFrame(levels: levels, peaks: peaks)
    }

    private mutating func step(band b: Int, target: Float, dt: Double) {
        if target > levels[b] {
            let k = Float(1 - exp(-dt / style.attackTime))
            levels[b] += (target - levels[b]) * k
        } else {
            levels[b] = max(target, levels[b] - Float(style.decayPerSecond * dt))
        }
        if levels[b] >= peaks[b] {
            peaks[b] = levels[b]
            peakTimers[b] = style.peakHold
        } else if peakTimers[b] > 0 {
            peakTimers[b] -= dt
        } else {
            peaks[b] = max(levels[b], peaks[b] - Float(style.peakFallPerSecond * dt))
        }
    }
}
