import CoreAudio
import Foundation
import FaceplateCore

/// What a tap listens to. `.processes` holds Core Audio process object IDs.
enum TapTarget: Equatable {
    case system
    case processes(Set<AudioObjectID>)
}

/// One live process tap: tap, private aggregate device, and IO proc. Created running and torn down in deinit.
final class TapCapture {
    private(set) var sampleRate: Double = 0
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?

    init(_ target: TapTarget, into ring: SampleRing) throws {
        let description: CATapDescription
        switch target {
        case .system:
            // Leave our own process out so a future sound effect in Faceplate can't feed back into the bars.
            let own = ProcessList.object(forPID: getpid()).map { [$0] } ?? []
            description = CATapDescription(stereoGlobalTapButExcludeProcesses: own)
        case .processes(let ids):
            description = CATapDescription(stereoMixdownOfProcesses: Array(ids))
        }
        description.isPrivate = true
        description.muteBehavior = .unmuted

        do {
            try check(AudioHardwareCreateProcessTap(description, &tapID), "AudioHardwareCreateProcessTap")
            let format = try read(tapID, kAudioTapPropertyFormat, as: AudioStreamBasicDescription.self)
            sampleRate = format.mSampleRate

            let aggregate: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Faceplate Tap",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceTapListKey: [[
                    kAudioSubTapUIDKey: description.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true,
                ]],
            ]
            try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID), "AudioHardwareCreateAggregateDevice")

            let interleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
            let ioQueue = DispatchQueue(label: "faceplate.tap", qos: .userInteractive)
            try check(AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, ioQueue) { _, input, _, _, _ in
                Self.mixToMono(input, interleaved: interleaved, into: ring)
            }, "AudioDeviceCreateIOProcIDWithBlock")
            try check(AudioDeviceStart(deviceID, procID), "AudioDeviceStart")
        } catch {
            teardown()
            throw error
        }
    }

    deinit { teardown() }

    private func teardown() {
        if deviceID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(deviceID, procID)
                AudioDeviceDestroyIOProcID(deviceID, procID)
            }
            AudioHardwareDestroyAggregateDevice(deviceID)
            deviceID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        procID = nil
    }

    private static func mixToMono(_ input: UnsafePointer<AudioBufferList>, interleaved: Bool, into ring: SampleRing) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let first = buffers.first, let data = first.mData else { return }
        if interleaved {
            let channels = Int(max(1, first.mNumberChannels))
            let samples = data.assumingMemoryBound(to: Float.self)
            let frames = Int(first.mDataByteSize) / (4 * channels)
            ring.write(count: frames) { f in
                var sum: Float = 0
                for c in 0..<channels { sum += samples[f * channels + c] }
                return sum / Float(channels)
            }
        } else {
            let planes = buffers.compactMap { $0.mData?.assumingMemoryBound(to: Float.self) }
            let frames = Int(first.mDataByteSize) / 4
            ring.write(count: frames) { f in
                var sum: Float = 0
                for p in planes { sum += p[f] }
                return sum / Float(planes.count)
            }
        }
    }
}
