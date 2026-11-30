import Foundation
import Testing
@testable import FaceplateCore

// MARK: The clock's transitions

/// Every cell of a Medium deck as the effect draws it.
private func picture(_ e: ActiveEffect) -> [[EffectInk]] {
    (0..<32).map { b in (0..<20).map { r in EffectPattern.accent(e, band: b, row: r, bands: 32, rows: 20) } }
}

private func clock(_ text: String, transition: Double = 1, from previous: String? = nil) -> ActiveEffect {
    var e = ActiveEffect(kind: .clock, progress: 0, reversed: false, seed: 7, text: text)
    e.transition = transition
    e.previousColumns = previous.map(SegmentFont.columns)
    return e
}

@Test func demoModeStartsAfterTwoMinutesOfSilenceByDefault() {
    #expect(EffectSettings.default.demo == .twoMinutes)
    #expect(DeckConfig.default.effects.demo.seconds == 120)
}

@Test func aNewMinuteRollsOnlyTheDigitsThatChanged() {
    let before = picture(clock("12:45")), after = picture(clock("12:46"))
    let midway = picture(clock("12:46", transition: 0.5, from: "12:45"))
    let changed = (0..<32).filter { before[$0] != after[$0] }
    #expect(!changed.isEmpty)
    // The hours and colon stay still. The last digit is caught between 5 and 6.
    for band in 0..<32 where !changed.contains(band) { #expect(midway[band] == after[band], "band \(band)") }
    #expect(changed.contains { midway[$0] != before[$0] && midway[$0] != after[$0] })
    // At the start it still reads the old time, and settled it reads the new one, all in the bar color.
    #expect(picture(clock("12:46", transition: 0, from: "12:45")) == before)
    #expect(picture(clock("12:46", transition: 1, from: "12:45")) == after)
    #expect(midway.joined().allSatisfy { $0 == .off || $0 == .lit })
}

@Test func theClockDecodesInFromFlickeringDots() {
    let settled = picture(clock("9:05"))
    let start = picture(clock("9:05", transition: 0.05))
    // It starts as accent noise, not the time, and settles from the left.
    #expect(start != settled && start.joined().contains(.accent1))
    let late = picture(clock("9:05", transition: 0.6))
    let firstLit = settled.firstIndex { $0.contains(.lit) }!
    #expect(late[firstLit] == settled[firstLit])
    #expect(picture(clock("9:05", transition: 1)) == settled)
}

@Test func theSchedulerRollsTheMinuteAndDecodesTheClockAfterAnEffect() {
    let noon = Date(timeIntervalSince1970: 12 * 3600)
    var s = EffectScheduler(settings: EffectSettings(enabled: false, frequency: .rare, kinds: [], clock: .twentyFourHour), seed: 1)
    var e: ActiveEffect?
    for _ in 0..<Int(6 / dt) { e = s.step(dt: dt, audio: quiet(), now: noon) }
    // Arriving, it decoded in and has settled.
    #expect(e?.kind == .clock && e?.previousColumns == nil && e?.transition == 1)
    e = s.step(dt: dt, audio: quiet(), now: noon + 60)
    #expect(e?.previousColumns == SegmentFont.columns(ClockStyle.twentyFourHour.text(for: noon)))
    #expect(e!.transition < 0.1)
    for _ in 0..<Int(ClockTransition.rollTime / dt + 2) { e = s.step(dt: dt, audio: quiet(), now: noon + 60) }
    #expect(e?.transition == 1)
    // After an effect, the clock decodes in again.
    s.start(.wave)
    while s.step(dt: dt, audio: quiet(), now: noon + 60)?.kind == .wave {}
    e = s.step(dt: dt, audio: quiet(), now: noon + 60)
    #expect(e?.kind == .clock && e?.previousColumns == nil && e!.transition < 0.1)
}
