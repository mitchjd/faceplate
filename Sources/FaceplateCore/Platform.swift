import Foundation

// Rules the platform layers share: how a chosen source becomes a capture, what the status line says, and
// where the deck window goes. Each platform calls the OS and passes the results in here.

/// What the audio feed is doing right now.
public enum CaptureState: Equatable, Sendable {
    case idle
    case running(AudioSource)
    /// The chosen app has no audio right now, so the feed shows system audio until it returns.
    case sourceGone(BundleID)
    case failed(String)

    /// One line on what the deck is listening to, or why it isn't. `name` turns an app's id into its name.
    public func statusText(needsAudio: Bool, name: (BundleID) -> String) -> String {
        if !needsAudio { return "Deck hidden. Not listening." }
        return switch self {
        case .idle: "Not listening"
        case .running(.system): "Listening to all system audio"
        case .running(.app(let id)): "Listening to \(name(id))"
        case .sourceGone(let id): "\(name(id)) is closed. Showing all audio."
        case .failed(let reason): "Audio capture failed: \(reason)"
        }
    }
}

/// What to capture: everything, or one app through the OS's own handle for it.
public enum CaptureTarget<App: Equatable>: Equatable {
    case system
    case app(App)

    /// `find` returns the OS's handle for an app's audio, or nil when the app has none right now.
    /// A missing app falls back to system audio, so the deck keeps moving.
    public static func resolve(_ requested: AudioSource, find: (BundleID) -> App?) -> (target: Self, state: CaptureState) {
        switch requested {
        case .system:
            return (.system, .running(.system))
        case .app(let id):
            guard let app = find(id) else { return (.system, .sourceGone(id)) }
            return (.app(app), .running(.app(id)))
        }
    }
}

// MARK: Now playing

/// What a player says it is playing. Each platform reads it from the OS: Music and Spotify's notifications
/// on the Mac, the system media controls on Windows.
public struct NowPlaying: Hashable, Sendable {
    public var title: String
    /// The player: a bundle id on the Mac, an app id such as "Spotify.exe" on Windows.
    public var player: String

    public init(title: String, player: String) { (self.title, self.player) = (title, player) }

    /// Titles show when the deck listens to all audio, or to the app that's playing. The ids for one app
    /// don't always match exactly ("spotify.exe" against "Spotify.exe", or an id with more after it), so
    /// either containing the other counts.
    public func matches(_ source: AudioSource) -> Bool {
        guard case .app(let id) = source else { return true }
        let app = id.raw.lowercased().replacingOccurrences(of: ".exe", with: "")
        let player = player.lowercased().replacingOccurrences(of: ".exe", with: "")
        guard !app.isEmpty, !player.isEmpty else { return false }
        return player.contains(app) || app.contains(player)
    }
}

// MARK: Window placement

/// Window frames are in the platform's own points, with y growing up on the Mac and down on Windows.
/// The rules below don't depend on which way y grows, except where a function says so.
extension WindowFrame {
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }

    /// The same centre with a new size.
    public func resized(width w: Double, height h: Double) -> WindowFrame {
        WindowFrame(x: midX - w / 2, y: midY - h / 2, width: w, height: h)
    }

    /// Turning between horizontal and vertical swaps width and height around the centre,
    /// so a 600×200 strip becomes a 200×600 column.
    public var axesSwapped: WindowFrame { resized(width: height, height: width) }

    /// Moved the least distance that puts it inside `visible`.
    public func fitted(in visible: WindowFrame) -> WindowFrame {
        var f = self
        f.x = min(max(f.x, visible.x), visible.x + visible.width - f.width)
        f.y = min(max(f.y, visible.y), visible.y + visible.height - f.height)
        return f
    }

    /// Where a new deck opens: a strip near the bottom centre, or a column at the right edge.
    /// `yUp` is true when y grows upward, as on the Mac.
    public static func initial(orientation: Orientation, visible: WindowFrame, yUp: Bool) -> WindowFrame {
        let (w, h) = DeckSize.medium.dimensions(for: orientation)
        if orientation.isVertical {
            return WindowFrame(x: visible.x + visible.width - w - 20, y: visible.midY - h / 2, width: w, height: h)
        }
        let bottom = yUp ? visible.y + 80 : visible.y + visible.height - 80 - h
        return WindowFrame(x: visible.midX - w / 2, y: bottom, width: w, height: h)
    }
}

extension DeckSize {
    /// The preset a window of this size matches, if any. The user can still drag to any size in between.
    public static func matching(width: Double, height: Double, orientation: Orientation) -> DeckSize? {
        allCases.first { preset in
            let (w, h) = preset.dimensions(for: orientation)
            return abs(width - w) <= 24 && abs(height - h) <= 24
        }
    }
}

extension SettingControl {
    /// A slider's values as a short list, for menus that can't hold a slider. At most about nine values,
    /// each a whole number of steps from the bottom, and always including both ends.
    public static func menuSteps(range: ClosedRange<Double>, step: Double, maxCount: Int = 9) -> [Double] {
        let steps = Int(((range.upperBound - range.lowerBound) / step).rounded())
        guard steps > 0 else { return [range.lowerBound] }
        let stride = max(1, Int((Double(steps) / Double(maxCount - 1)).rounded(.up)))
        var values = Swift.stride(from: 0, to: steps, by: stride).map { range.lowerBound + Double($0) * step }
        values.append(range.upperBound)
        return values
    }
}
