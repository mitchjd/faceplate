import CoreAudio
import Foundation

public struct CoreAudioError: Error, CustomStringConvertible {
    public let call: String
    public let status: OSStatus
    public var description: String { "\(call) failed with OSStatus \(status)" }
}

func check(_ status: OSStatus, _ call: String) throws {
    guard status == noErr else { throw CoreAudioError(call: call, status: status) }
}

func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
}

/// Reads a fixed-size property value.
func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, as: T.Type,
             qualifier: UnsafeRawPointer? = nil, qualifierSize: UInt32 = 0) throws -> T {
    var addr = address(selector)
    var size = UInt32(MemoryLayout<T>.size)
    let value = UnsafeMutablePointer<T>.allocate(capacity: 1)
    defer { value.deallocate() }
    try check(AudioObjectGetPropertyData(object, &addr, qualifierSize, qualifier, &size, value), "get '\(fourCC(selector))'")
    return value.pointee
}

func readArray<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, of: T.Type) throws -> [T] {
    var addr = address(selector)
    var size: UInt32 = 0
    try check(AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size), "size '\(fourCC(selector))'")
    let count = Int(size) / MemoryLayout<T>.stride
    guard count > 0 else { return [] }
    let buffer = UnsafeMutablePointer<T>.allocate(capacity: count)
    defer { buffer.deallocate() }
    try check(AudioObjectGetPropertyData(object, &addr, 0, nil, &size, buffer), "get '\(fourCC(selector))'")
    return Array(UnsafeBufferPointer(start: buffer, count: count))
}

func readString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> String {
    var addr = address(selector)
    var ref: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    try check(withUnsafeMutablePointer(to: &ref) { AudioObjectGetPropertyData(object, &addr, 0, nil, &size, $0) },
              "get '\(fourCC(selector))'")
    return (ref?.takeRetainedValue() as String?) ?? ""
}

func fourCC(_ v: UInt32) -> String {
    String(bytes: [24, 16, 8, 0].map { UInt8((v >> $0) & 0xFF) }, encoding: .ascii) ?? "\(v)"
}
