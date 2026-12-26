import Foundation
import Testing
@testable import GlobeMeterCore

@Test func macOSSwitchesAreSplitIntoOnTimeAndLate() {
    var counts = SwitchCounts()
    counts.macOSSwitched(afterMs: 20)
    counts.macOSSwitched(afterMs: 400)
    counts.backups += 1
    #expect(counts.macOSOnTime == 1)
    #expect(counts.macOSLate == 1)
    #expect(counts.slowestMs == 400)
    #expect(counts.tapsAlone == 3)
}

/// The report promises numbers only: fail if a field of another kind appears.
@Test func switchCountsHoldOnlyNumbers() throws {
    let data = try JSONEncoder().encode(SwitchCounts())
    let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(Set(fields.keys) == [
        "macOSOnTime", "macOSLate", "slowestMs", "backups", "lateSwitchesUndone",
        "pressedAgain", "rescued", "unconfirmed", "pausedByMacOS",
        "undoneByLooking", "backInOldAfterBackup", "backInOldAfterMacOS", "seenTooLate",
    ])
    #expect(fields.values.allSatisfy { $0 is NSNumber })
}
