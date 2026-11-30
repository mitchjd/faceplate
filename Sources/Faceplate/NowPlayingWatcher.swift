import Foundation
import FaceplateCore

/// Music and Spotify announce each track change to every app through distributed notifications, which need
/// no permission. Other players don't, so their titles don't show. (The system's own now-playing service
/// is closed to other apps since macOS 15.4.)
@MainActor
final class NowPlayingWatcher {
    private var observers: [NSObjectProtocol] = []

    /// Called with each track that starts playing.
    init(onTrack: @escaping @MainActor (NowPlaying) -> Void) {
        let players = ["com.apple.Music": "com.apple.Music.playerInfo",
                       "com.spotify.client": "com.spotify.client.PlaybackStateChanged"]
        let center = DistributedNotificationCenter.default()
        for (player, name) in players {
            observers.append(center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { note in
                let info = note.userInfo
                guard info?["Player State"] as? String == "Playing", let title = info?["Name"] as? String else { return }
                MainActor.assumeIsolated { onTrack(NowPlaying(title: title, player: player)) }
            })
        }
    }

    isolated deinit {
        for observer in observers { DistributedNotificationCenter.default().removeObserver(observer) }
    }
}
