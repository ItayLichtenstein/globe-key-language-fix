import Foundation
import Testing
@testable import GlobeMeterCore

/// Guards the privacy promise: the on-disk format has exactly these fields,
/// and none of them can carry a key code or a character.
@Test func episodeRecordHasOnlyAllowedFields() throws {
    var tracker = EpisodeTracker()
    let context = FnContext(wallClock: Date(), source: "a", frontApp: "b", secureInput: false)
    _ = tracker.fnDown(at: 0, context: context)
    tracker.key(.letter, at: 10)
    tracker.fnUp(at: 20)
    tracker.source("c", at: 30)
    let recordResult = tracker.tick(at: 20 + EpisodeTracker.windowMs)
    let record = try #require(recordResult)

    let line = try RecordCoding.line(record)
    let object = try #require(JSONSerialization.jsonObject(with: line) as? [String: Any])
    let allowed: Set<String> = [
        "type", "startedAt", "sourceBefore", "sourceAfter", "frontApp", "secureInput",
        "holdMs", "msSinceLastKey", "msSincePreviousFn", "keysHeldAtFnDown", "keysDuringFn", "firstKeyDuringFn",
        "msToFirstKeyDuringFn", "modifierDuringFn", "switchCount", "switchMsFromDown",
        "switchMsFromUp", "layoutKeysBeforeSwitch", "layoutKeysInWindow", "backspacesInWindow",
    ]
    #expect(Set(object.keys).isSubset(of: allowed))
    #expect(line.last == 0x0A)
}

@Test func keyClassValuesAreCategoriesOnly() {
    #expect(KeyClass.classify(keyCode: 0, commandOrControl: false) == .letter)
    #expect(KeyClass.classify(keyCode: 43, commandOrControl: false) == .punctuation)
    #expect(KeyClass.classify(keyCode: 18, commandOrControl: false) == .digit)
    #expect(KeyClass.classify(keyCode: 51, commandOrControl: false) == .backspace)
    #expect(KeyClass.classify(keyCode: 123, commandOrControl: false) == .arrow)
    #expect(KeyClass.classify(keyCode: 49, commandOrControl: false) == .space)
    #expect(KeyClass.classify(keyCode: 0, commandOrControl: true) == .shortcut)
    #expect(KeyClass.classify(keyCode: 999, commandOrControl: false) == .other)
    #expect(KeyClass.letter.isLayoutDependent)
    #expect(!KeyClass.digit.isLayoutDependent)
}
