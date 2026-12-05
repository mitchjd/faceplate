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
    /// For each band narrower than one bin, its centre as a fractional bin. Without it, neighbouring bass
    /// bands would read the same bin and move in lockstep.
    private let bandCentres: [Double?]
    /// Each band's decibel offset from `SpectrumStyle.slopeDB`.
    private let slopes: [Double]
    /// Bar heights as the meter moves them, before they're snapped to whole segments.
    private var levels: [Float]
    /// Bar heights as shown, in whole segments.
    private var shown: [Float]
    private var peaks: [Float]
    private var peakTimers: [Double]
    private var trail: [Float]
    /// Time since the trail last stepped.
    private var trailClock: Double = 0
    /// The bass level's recent range. A bass that barely moves, such as a drone, leaves no trail.
    private var bassLow: Float = 0, bassHigh: Float = 0
    /// This frame's target for every band, before smoothing.
    private var targets: [Float]
    /// The same levels before gain and tilt, on a fixed scale, for finding beats and drops. Gain would lift the
    /// quiet stretch before a drop and hide it.
    private var raw: [Float]
    static let pulseFloorDB = -60.0
    /// The loudest band's target, smoothed over a few tenths of a second. A cut is a fall from loud to silent
    /// faster than this can follow.
    private var loudness: Double = 0
    /// Set while the music has cut out: each band's time left before its peak cap blinks out.
    private var cutTimers: [Double]?
    /// The music stopped suddenly and hasn't come back yet.
    var inCut: Bool { cutTimers != nil }
    private var pulse = PulseDetector()
    /// Time since the display last updated, with `SpectrumStyle.tick` set.
    private var tickClock: Double = 0
    private var lastFrame: SpectrumFrame
    /// This tick's level of each band in dB, tilted by `slopeDB`.
    private var bandDB: [Double]
    /// The louder half of the bands' recent level in dB, and the gain that brings it to `bodyHeight`.
    private var playingDB: Double?
    private var gainDB: Double = 0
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
        bandCentres = Self.bandCentres(style: style, sampleRate: sampleRate, fftSize: n)
        slopes = (0..<style.bands).map { b in
            let ratio = min(style.maxHz, sampleRate / 2) / style.minHz
            let centre = style.minHz * pow(ratio, (Double(b) + 0.5) / Double(style.bands))
            return style.slopeDB * log2(centre / 1000)
        }
        levels = Array(repeating: 0, count: style.bands)
        shown = Array(repeating: 0, count: style.bands)
        lastFrame = .silent(bands: style.bands)
        peaks = Array(repeating: 0, count: style.bands)
        peakTimers = Array(repeating: 0, count: style.bands)
        trail = Array(repeating: 0, count: style.bands)
        targets = Array(repeating: 0, count: style.bands)
        raw = Array(repeating: 0, count: style.bands)
        bandDB = Array(repeating: -180, count: style.bands)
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

    static func bandCentres(style: SpectrumStyle, sampleRate: Double, fftSize: Int) -> [Double?] {
        let binHz = sampleRate / Double(fftSize)
        let lastBin = Double(fftSize / 2 - 1)
        let ratio = min(style.maxHz, sampleRate / 2) / style.minHz
        return (0..<style.bands).map { b in
            let lo = style.minHz * pow(ratio, Double(b) / Double(style.bands))
            let hi = style.minHz * pow(ratio, Double(b + 1) / Double(style.bands))
            guard hi - lo < binHz else { return nil }
            return min(lastBin - 1, max(1, (lo * hi).squareRoot() / binHz))
        }
    }

    /// `samples` holds the most recent `fftSize` mono samples. Fewer are zero-padded at the front.
    /// With `SpectrumStyle.tick` set, frames between ticks repeat the last one, and the FFT only runs on a tick.
    public mutating func process(_ samples: [Float], dt: Double) -> SpectrumFrame {
        var dt = dt
        if style.tick > 0 {
            tickClock += dt
            // A little slack, so two 60 fps frames make one 30 Hz tick despite rounding.
            guard tickClock >= style.tick - 1e-6 else {
                var held = lastFrame
                (held.beat, held.drop) = (false, false)
                return held
            }
            dt = style.tick
            // After a stall, carry on from now instead of catching up.
            tickClock = tickClock - style.tick > style.tick ? 0 : max(0, tickClock - style.tick)
        }
        lastFrame = analyze(samples, dt: dt)
        return lastFrame
    }

    private mutating func analyze(_ samples: [Float], dt: Double) -> SpectrumFrame {
        let n = Self.fftSize
        let take = min(n, samples.count)
        let pad = n - take
        var silent = true
        for i in 0..<n {
            let x = i < pad ? 0 : samples[samples.count - take + i - pad]
            if x != 0 { silent = false }
            input[i] = x * window[i]
        }

        // Digital silence needs no FFT.
        if silent {
            for b in 0..<style.bands { (targets[b], raw[b]) = (0, 0) }
        } else {
            fft.magnitudes(of: input, into: &magnitudes, re: &re, im: &im)
            // A Hann window halves a sine's amplitude and the FFT scales it by n / 2,
            // so 4 / n makes a full-scale sine read 1.0 in its bin.
            let scale = 4 / Float(n)
            var loudestDB = -Double.infinity
            for b in 0..<style.bands {
                let mag: Float
                if let centre = bandCentres[b] {
                    let i = Int(centre), f = Float(centre - Double(i))
                    mag = magnitudes[i] * (1 - f) + magnitudes[i + 1] * f
                } else {
                    mag = magnitudes[bandBins[b]].max()!
                }
                let peakMag = mag * scale
                let level = 20 * log10(max(Double(peakMag), 1e-9))
                raw[b] = Float(min(1, max(0, 1 - level / Self.pulseFloorDB)))
                let db = level + slopes[b]
                loudestDB = max(loudestDB, db)
                bandDB[b] = db
            }
            followGain(loudestDB: loudestDB, dt: dt)
            for b in 0..<style.bands {
                targets[b] = Float(min(1, max(0, 1 - (bandDB[b] + gainDB) / style.floorDB)))
            }
        }
        watchForCut(dt: dt)
        for b in 0..<style.bands { step(band: b, target: targets[b], dt: dt) }
        stepTrail(dt: dt)
        let bass = raw[0..<Self.bassBands(of: style.bands)].max() ?? 0
        let mean = raw.reduce(0, +) / Float(max(1, raw.count))
        let (beat, drop) = pulse.step(bass: bass, loudness: mean, dt: dt)
        return SpectrumFrame(levels: shown, peaks: peaks, trail: trail, beat: beat, drop: drop)
    }

    /// How far, in segments, a bar's level must move from the segment shown before the bar moves.
    static let holdRows: Float = 0.8

    /// Where automatic gain puts the louder half of the bands, as a share of the height. Hits and the loudest
    /// bands rise above it, quieter ones sit below.
    static let bodyHeight = 0.6
    /// Seconds the playing level takes to follow louder music, and quieter music. Slower going down, so a quiet
    /// passage still looks quieter for a while.
    static let gainAttackTime = 0.5, gainReleaseTime = 3.0
    /// Below this the loudest band is noise or near silence, which mustn't move the gain.
    static let gainQuietDB = -75.0

    /// Turns the music up or down, by up to `autoGainDB`, so the louder half of the bands sits at `bodyHeight`
    /// whatever the volume. Quiet music fills the display as much as loud music does, and loud music no longer
    /// fills all of it. Measured on the louder half, so bands the music doesn't reach, such as the top octave of an
    /// old recording, don't count.
    private mutating func followGain(loudestDB: Double, dt: Double) {
        guard style.autoGainDB > 0, loudestDB > Self.gainQuietDB else { return }
        let louder = bandDB.sorted(by: >).prefix(max(1, bandDB.count / 2))
        let body = louder.reduce(0, +) / Double(louder.count)
        if let playing = playingDB {
            let time = body > playing ? Self.gainAttackTime : Self.gainReleaseTime
            playingDB = playing + (body - playing) * (1 - exp(-dt / time))
        } else {
            playingDB = body
        }
        let wanted = style.floorDB * (1 - Self.bodyHeight) - playingDB!
        gainDB = min(style.autoGainDB, max(-style.autoGainDB, wanted))
    }

    /// Thresholds on the loudest band, 0...1. A track fading out lowers `loudness` with it, so only a sudden stop counts.
    static let cutFrom = 0.5, cutTo = 0.1, cutEnds = 0.2

    private mutating func watchForCut(dt: Double) {
        let loudest = Double(targets.max() ?? 0)
        if cutTimers == nil, style.cutPeakHold > 0, loudness > Self.cutFrom, loudest < Self.cutTo {
            // Each cap gets its own delay, so they go out one by one.
            cutTimers = (0..<style.bands).map { b in style.cutPeakHold * (0.35 + 0.65 * Self.scatter(b)) }
        } else if cutTimers != nil, loudest > Self.cutEnds {
            cutTimers = nil
        }
        loudness += (loudest - loudness) * (1 - exp(-dt / 0.4))
    }

    /// A fixed value in 0..<1 for each band, spread so neighbours differ.
    static func scatter(_ band: Int) -> Double {
        Double((UInt64(band + 1) &* 0x9E37_79B9_7F4A_7C15) >> 40) / Double(1 << 24)
    }

    private mutating func step(band b: Int, target: Float, dt: Double) {
        let decay = cutTimers == nil ? style.decayPerSecond : style.cutDecayPerSecond
        if target > levels[b] {
            let k = Float(1 - exp(-dt / style.attackTime))
            var rise = (target - levels[b]) * k
            if style.riseRate > 0 { rise = min(rise, Float(style.riseRate * dt)) }
            levels[b] += rise
        } else {
            levels[b] = max(target, levels[b] - Float(decay * dt))
        }
        // Whole segments, and a bar only moves once its level is most of a segment away, so it holds still
        // instead of flickering between two rows.
        let rows = Float(style.rows), exact = levels[b] * rows, row = exact.rounded()
        if abs(exact - shown[b] * rows) >= Self.holdRows || row == 0 || row == rows { shown[b] = row / rows }
        // The cap rides the bar as shown, which can sit up to a segment above its level.
        let top = max(levels[b], shown[b])
        if top >= peaks[b] {
            peaks[b] = top
            peakTimers[b] = style.peakHold
        } else if cutTimers != nil {
            // After a cut the cap stays put, then goes out at once.
            cutTimers![b] -= dt
            if cutTimers![b] <= 0 { peaks[b] = top }
        } else if peakTimers[b] > 0 {
            peakTimers[b] -= dt
        } else {
            peaks[b] = max(top, peaks[b] - Float(style.peakFallPerSecond * dt))
        }
    }

    /// Bands at the low end whose loudest level feeds the bass trail.
    static func bassBands(of bands: Int) -> Int { max(1, bands / 10) }

    /// Seconds the bass range takes to settle on a new level.
    static let bassRangeTime = 1.5
    /// A range narrower than this is a steady drone, which leaves no trail.
    static let minBassRange: Float = 0.08
    /// Between kicks a mark sits this far up the bass bars. On a kick it sits on their top segment.
    static let lowestMark: Float = 0.4

    /// Each mark enters within the bass bars, at their top on a kick and lower down between kicks, then keeps that
    /// height and moves right at a steady pace, so the trail keeps scrolling out after the music stops.
    private mutating func stepTrail(dt: Double) {
        guard style.trailStep > 0, !trail.isEmpty else { return }
        // Each edge of the range jumps to a new extreme at once, then relaxes toward the current level.
        let bass = shown[0..<Self.bassBands(of: style.bands)].max() ?? 0
        let relax = Float(1 - exp(-dt / Self.bassRangeTime))
        bassHigh = bass > bassHigh ? bass : bassHigh - (bassHigh - bass) * relax
        bassLow = bass < bassLow ? bass : bassLow + (bass - bassLow) * relax
        let range = bassHigh - bassLow
        let mark = range > Self.minBassRange ? bass * (Self.lowestMark + (1 - Self.lowestMark) * (bass - bassLow) / range) : 0

        trailClock += dt
        while trailClock >= style.trailStep {
            trailClock -= style.trailStep
            trail.removeLast()
            trail.insert(mark, at: 0)
        }
    }
}

/// Finds beats and drops in the raw band levels, which are on a decibel scale, so a step is a ratio.
/// A beat is the bass jumping well above where it has just been. A drop is a beat that lifts the whole mix
/// well above its level over the last several seconds, after there was music to compare against.
struct PulseDetector {
    /// Bass that follows the music a beat behind, so each hit stands out from it.
    private var bassFloor: Float = 0
    private var sinceBeat = Double.infinity
    private var sinceDrop = Double.infinity
    /// The mix's level over the last fraction of a second, and over the last several seconds.
    private var recent: Double = 0
    private var longer: Double = 0
    /// How long music has played without a silence, so the long level has something to compare against.
    private var playing = 0.0

    /// How far the bass must jump above its floor: about 7 dB.
    static let beatJump: Float = 0.12
    /// Beats closer than this are one hit: 0.25 s is 240 beats a minute.
    static let minBeatGap = 0.25
    static let dropLift = 0.1
    static let minDropGap = 8.0
    static let minPlaying = 5.0

    mutating func step(bass: Float, loudness: Float, dt: Double) -> (beat: Bool, drop: Bool) {
        sinceBeat += dt
        sinceDrop += dt
        let beat = bass > 0.3 && bass - bassFloor > Self.beatJump && sinceBeat >= Self.minBeatGap
        // The floor jumps down at once and creeps up, so a held note soon stops counting as a jump.
        bassFloor = bass < bassFloor ? bass : bassFloor + (bass - bassFloor) * Float(1 - exp(-dt / 0.12))
        recent += (Double(loudness) - recent) * (1 - exp(-dt / 0.3))
        playing = loudness < 0.02 ? 0 : playing + dt
        let drop = beat && playing >= Self.minPlaying && recent - longer > Self.dropLift && sinceDrop >= Self.minDropGap
        longer += (Double(loudness) - longer) * (1 - exp(-dt / 6))
        if beat { sinceBeat = 0 }
        if drop { sinceDrop = 0 }
        return (beat, drop)
    }
}
