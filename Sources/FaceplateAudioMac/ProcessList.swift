import CoreAudio
import Foundation
import FaceplateCore

/// A process that Core Audio knows about. Apps appear here once they open an audio connection.
public struct AudioProcess: Hashable, Sendable {
    public let objectID: AudioObjectID
    public let pid: pid_t
    public let bundleID: BundleID?
    public let isRunningOutput: Bool
}

public enum ProcessList {
    public static func all() -> [AudioProcess] {
        let ids = (try? readArray(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList,
                                  of: AudioObjectID.self)) ?? []
        return ids.compactMap { id in
            guard let pid = try? read(id, kAudioProcessPropertyPID, as: pid_t.self) else { return nil }
            let raw = (try? readString(id, kAudioProcessPropertyBundleID)) ?? ""
            let running = (try? read(id, kAudioProcessPropertyIsRunningOutput, as: UInt32.self)) ?? 0
            return AudioProcess(objectID: id, pid: pid, bundleID: raw.isEmpty ? nil : BundleID(raw), isRunningOutput: running != 0)
        }
    }

    /// The app's own process plus its helpers. Chrome and Spotify play audio from helper processes
    /// whose bundle IDs extend the app's, such as `com.google.Chrome.helper`.
    public static func objects(for app: BundleID, in processes: [AudioProcess] = all()) -> Set<AudioObjectID> {
        Set(processes.filter { p in
            guard let id = p.bundleID?.raw else { return false }
            return id == app.raw || id.hasPrefix(app.raw + ".")
        }.map(\.objectID))
    }

    public static func object(forPID pid: pid_t) -> AudioObjectID? {
        var pid = pid
        let id = try? read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyTranslatePIDToProcessObject,
                           as: AudioObjectID.self, qualifier: &pid, qualifierSize: UInt32(MemoryLayout<pid_t>.size))
        return id == kAudioObjectUnknown ? nil : id
    }
}
