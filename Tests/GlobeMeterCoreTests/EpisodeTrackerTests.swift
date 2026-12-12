import Foundation
import Testing
@testable import GlobeMeterCore

private let english = "com.apple.keylayout.ABC"
private let hebrew = "com.apple.keylayout.Hebrew"

private func context(_ source: String = english) -> FnContext {
    FnContext(wallClock: Date(timeIntervalSince1970: 0), source: source, frontApp: "com.example.app", secureInput: false)
}

@Test func cleanSwitchRecordsLatencyAndNoWrongKeys() throws {
    var tracker = EpisodeTracker()
    let fnDownEarly = tracker.fnDown(at: 1_000, context: context())
    #expect(fnDownEarly == nil)
    tracker.fnUp(at: 1_100)
    tracker.source(hebrew, at: 1_150)
    tracker.key(.letter, at: 1_300)

    let tickEarly = tracker.tick(at: 1_100 + EpisodeTracker.windowMs - 1)
    #expect(tickEarly == nil)
    let recordResult = tracker.tick(at: 1_100 + EpisodeTracker.windowMs)
    let record = try #require(recordResult)

    #expect(record.holdMs == 100)
    #expect(record.switchCount == 1)
    #expect(record.switchMsFromDown == 150)
    #expect(record.switchMsFromUp == 50)
    #expect(record.sourceAfter == hebrew)
    #expect(record.layoutKeysBeforeSwitch == 0)
    #expect(record.layoutKeysInWindow == 1)
    #expect(!tracker.isObserving)
}

@Test func keyDuringFnAndNoSwitchCountsEveryLetterAsWrong() throws {
    var tracker = EpisodeTracker()
    _ = tracker.fnDown(at: 0, context: context())
    tracker.key(.letter, at: 40)
    tracker.fnUp(at: 60)
    tracker.key(.letter, at: 100)
    tracker.key(.punctuation, at: 150)
    tracker.key(.space, at: 200)
    tracker.key(.backspace, at: 900)

    let recordResult = tracker.tick(at: 60 + EpisodeTracker.windowMs)
    let record = try #require(recordResult)
    #expect(record.keysDuringFn == 1)
    #expect(record.firstKeyDuringFn == .letter)
    #expect(record.msToFirstKeyDuringFn == 40)
    #expect(record.switchCount == 0)
    #expect(record.switchMsFromDown == nil)
    #expect(record.layoutKeysBeforeSwitch == 2)
    #expect(record.backspacesInWindow == 1)
}

@Test func lateSwitchCountsLettersTypedBeforeIt() throws {
    var tracker = EpisodeTracker()
    _ = tracker.fnDown(at: 0, context: context())
    tracker.fnUp(at: 80)
    tracker.key(.letter, at: 200)
    tracker.key(.letter, at: 300)
    tracker.source(hebrew, at: 700)
    tracker.key(.letter, at: 800)

    let recordResult = tracker.tick(at: 80 + EpisodeTracker.windowMs)
    let record = try #require(recordResult)
    #expect(record.switchMsFromUp == 620)
    #expect(record.layoutKeysBeforeSwitch == 2)
    #expect(record.layoutKeysInWindow == 3)
}

@Test func newFnPressClosesThePreviousEpisode() throws {
    var tracker = EpisodeTracker()
    tracker.key(.letter, at: 0)
    _ = tracker.fnDown(at: 500, context: context())
    tracker.fnUp(at: 550)
    let firstResult = tracker.fnDown(at: 1_200, context: context())
    let first = try #require(firstResult)
    #expect(first.switchCount == 0)
    #expect(first.msSinceLastKey == 500)

    tracker.fnUp(at: 1_250)
    let secondResult = tracker.tick(at: 1_250 + EpisodeTracker.windowMs)
    let second = try #require(secondResult)
    #expect(second.msSincePreviousFn == 700)
}

@Test func missingReleaseClosesAfterMaxHold() throws {
    var tracker = EpisodeTracker()
    _ = tracker.fnDown(at: 0, context: context())
    let tickEarly = tracker.tick(at: EpisodeTracker.maxHoldMs - 1)
    #expect(tickEarly == nil)
    let recordResult = tracker.tick(at: EpisodeTracker.maxHoldMs)
    let record = try #require(recordResult)
    #expect(record.holdMs == nil)
}

@Test func modifierOnlyCountsWhileFnIsHeld() throws {
    var tracker = EpisodeTracker()
    _ = tracker.fnDown(at: 0, context: context())
    tracker.fnUp(at: 50)
    tracker.modifierChanged()
    let recordResult = tracker.tick(at: 50 + EpisodeTracker.windowMs)
    let record = try #require(recordResult)
    #expect(!record.modifierDuringFn)
}

@Test func switchBackAndForthIsCounted() throws {
    var tracker = EpisodeTracker()
    _ = tracker.fnDown(at: 0, context: context())
    tracker.fnUp(at: 50)
    tracker.source(hebrew, at: 100)
    tracker.source(english, at: 200)
    tracker.source(english, at: 300)
    let recordResult = tracker.tick(at: 50 + EpisodeTracker.windowMs)
    let record = try #require(recordResult)
    #expect(record.switchCount == 2)
    #expect(record.sourceAfter == english)
}

@Test func heldKeyCounterTracksOverlapAndExpires() {
    var counter = HeldKeyCounter()
    counter.keyDown(at: 0)
    #expect(counter.held(at: 10) == 1)
    counter.keyUp(at: 50)
    #expect(counter.held(at: 60) == 0)

    counter.keyDown(at: 100)
    counter.keyRepeat(at: 1_900)
    #expect(counter.held(at: 3_000) == 1)
    #expect(counter.held(at: 1_900 + HeldKeyCounter.staleAfterMs) == 0)

    counter.keyUp(at: 10_000)
    counter.keyUp(at: 10_010)
    #expect(counter.held(at: 10_020) == 0)
}

@Test func keysHeldAtFnDownIsRecorded() throws {
    var tracker = EpisodeTracker()
    var ctx = context()
    ctx.keysHeld = 1
    _ = tracker.fnDown(at: 0, context: ctx)
    tracker.fnUp(at: 50)
    let recordResult = tracker.tick(at: 50 + EpisodeTracker.windowMs)
    let record = try #require(recordResult)
    #expect(record.keysHeldAtFnDown == 1)
}
