import Accelerate
import Foundation

/// Turns the latest window of mono samples into bar and peak levels.
/// It has no I/O and no clock. The caller passes `dt`, so tests drive it with synthetic signals.
public struct SpectrumAnalyzer {
    public static let fftSize = 2048

    public let style: SpectrumStyle
    public let sampleRate: Double
    private let fft: vDSP.FFT<DSPSplitComplex>
    private let window: [Float]
    /// For each band, the FFT bin range it covers.
    private let bandBins: [ClosedRange<Int>]
    private var levels: [Float]
    private var peaks: [Float]
    private var peakTimers: [Double]

    public init(style: SpectrumStyle, sampleRate: Double) {
        self.style = style
        self.sampleRate = sampleRate
        let n = Self.fftSize
        fft = vDSP.FFT(log2n: vDSP_Length(log2(Double(n))), radix: .radix2, ofType: DSPSplitComplex.self)!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
        bandBins = Self.bandBins(style: style, sampleRate: sampleRate, fftSize: n)
        levels = Array(repeating: 0, count: style.bands)
        peaks = Array(repeating: 0, count: style.bands)
        peakTimers = Array(repeating: 0, count: style.bands)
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
        var input = [Float](repeating: 0, count: n)
        let take = min(n, samples.count)
        input.replaceSubrange((n - take)..<n, with: samples.suffix(take))

        // Digital silence needs no FFT. The bars still fall at their normal rate.
        if vDSP.maximumMagnitude(input) == 0 {
            for b in 0..<style.bands { step(band: b, target: 0, dt: dt) }
            return SpectrumFrame(levels: levels, peaks: peaks)
        }
        vDSP.multiply(input, window, result: &input)

        let half = n / 2
        var real = [Float](repeating: 0, count: half)
        var imag = [Float](repeating: 0, count: half)
        var magnitudes = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { re in
            imag.withUnsafeMutableBufferPointer { im in
                var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                input.withUnsafeBytes { raw in
                    vDSP.convert(interleavedComplexVector: Array(raw.bindMemory(to: DSPComplex.self)), toSplitComplexVector: &split)
                }
                fft.forward(input: split, output: &split)
                vDSP.absolute(split, result: &magnitudes)
            }
        }
        // vDSP's real FFT returns twice the textbook value, and a Hann window halves a sine's amplitude.
        // Dividing by n / 2 makes a full-scale sine read 1.0 in its bin.
        let scale = 1 / Float(n / 2)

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
