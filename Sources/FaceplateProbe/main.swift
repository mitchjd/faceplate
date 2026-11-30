// Debug tool for the audio module. Prints which processes have audio, or draws live bars as text.
//   faceplate-probe list
//   faceplate-probe system [seconds]
//   faceplate-probe com.spotify.client [seconds]
//   faceplate-probe system,com.apple.Music [seconds]   switches source at equal intervals
import AppKit
import FaceplateAudioMac
import FaceplateCore

let args = CommandLine.arguments.dropFirst()
guard let command = args.first else {
    print("usage: FaceplateProbe list | system [seconds] | <bundle id> [seconds]")
    exit(2)
}

if command == "list" {
    for p in ProcessList.all().sorted(by: { ($0.bundleID?.raw ?? "") < ($1.bundleID?.raw ?? "") }) {
        let name = NSRunningApplication(processIdentifier: p.pid)?.localizedName ?? "?"
        print("\(p.isRunningOutput ? "▶" : " ") \(p.bundleID?.raw ?? "(no bundle id)")  pid \(p.pid)  \(name)")
    }
    exit(0)
}

let sources: [AudioSource] = command.split(separator: ",").map { $0 == "system" ? .system : .app(BundleID(String($0))) }
let seconds = args.dropFirst().first.flatMap(Double.init) ?? 10

MainActor.assumeIsolated {
    let feed = AudioFeed(style: .headUnit)
    feed.onStateChange = { print("state: \($0)") }
    feed.select(sources[0])
    let glyphs = Array(" ▁▂▃▄▅▆▇█")
    let dt = 0.1
    var elapsed = 0.0
    Timer.scheduledTimer(withTimeInterval: dt, repeats: true) { _ in
        MainActor.assumeIsolated {
            let frame = feed.frame(dt: dt)
            let bars = String(frame.levels.map { glyphs[min(glyphs.count - 1, Int($0 * Float(glyphs.count - 1) + 0.5))] })
            let mean = frame.levels.reduce(0, +) / Float(max(1, frame.levels.count))
            print(String(format: "%5.1fs |%@| mean %.2f", elapsed, bars, mean))
            elapsed += dt
            let index = min(sources.count - 1, Int(elapsed / (seconds / Double(sources.count))))
            if feed.requested != sources[index] { print("select \(sources[index])"); feed.select(sources[index]) }
            if elapsed >= seconds { exit(0) }
        }
    }
}
RunLoop.main.run()
