import Foundation

/// A radix-2 FFT in plain Swift, so the analyzer runs unchanged on every platform.
struct FFT: Sendable {
    let size: Int
    private let cosines: [Float]
    private let sines: [Float]
    private let bitReversed: [Int]

    init(size: Int) {
        precondition(size > 1 && size & (size - 1) == 0, "FFT size must be a power of two")
        self.size = size
        let half = size / 2
        cosines = (0..<half).map { Float(cos(2 * Double.pi * Double($0) / Double(size))) }
        sines = (0..<half).map { Float(sin(2 * Double.pi * Double($0) / Double(size))) }
        let bits = size.trailingZeroBitCount
        bitReversed = (0..<size).map { i in
            (0..<bits).reduce(0) { r, b in r | ((i >> b) & 1) << (bits - 1 - b) }
        }
    }

    /// Magnitudes of bins 0..<size/2 for real input. Textbook scale: a sine of amplitude A reads A × size / 2.
    /// `re` and `im` are scratch space of `size` elements, passed in so a frame allocates nothing.
    func magnitudes(of input: [Float], into out: inout [Float], re: inout [Float], im: inout [Float]) {
        for i in 0..<size {
            re[bitReversed[i]] = input[i]
            im[i] = 0
        }
        var span = 2
        while span <= size {
            let half = span / 2, stride = size / span
            var start = 0
            while start < size {
                for k in 0..<half {
                    let c = cosines[k * stride], s = sines[k * stride]
                    let a = start + k, b = a + half
                    // (re + i·im) × e^(-iθ)
                    let tr = re[b] * c + im[b] * s
                    let ti = im[b] * c - re[b] * s
                    re[b] = re[a] - tr
                    im[b] = im[a] - ti
                    re[a] += tr
                    im[a] += ti
                }
                start += span
            }
            span *= 2
        }
        for k in 0..<size / 2 { out[k] = (re[k] * re[k] + im[k] * im[k]).squareRoot() }
    }
}
