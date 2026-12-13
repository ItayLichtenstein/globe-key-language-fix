import Testing
@testable import GlobeMeterCore

private let he = "Hebrew", en = "ABC", ar = "Arabic"

@Test func twoLayoutsToggleWhateverTheTiming() {
    var order = InputSourceOrder()
    let first = order.target(current: he, available: [en, he], now: 0)
    #expect(first == en)
    let quick = order.target(current: en, available: [en, he], now: 100)
    #expect(quick == he)
    let slow = order.target(current: he, available: [en, he], now: 5_000)
    #expect(slow == en)
}

@Test func singleTapReturnsToPreviousLayout() {
    var order = InputSourceOrder()
    order.noteActive(en, now: 0)
    order.noteActive(he, now: 10_000)
    // Recent: Hebrew, English, Arabic.
    let first = order.target(current: he, available: [en, he, ar], now: 20_000)
    #expect(first == en)
    let back = order.target(current: en, available: [en, he, ar], now: 30_000)
    #expect(back == he)
}

@Test func quickTapsWalkToTheThirdLayout() {
    var order = InputSourceOrder()
    order.noteActive(en, now: 0)
    order.noteActive(he, now: 10_000)
    let first = order.target(current: he, available: [en, he, ar], now: 20_000)
    #expect(first == en)
    let second = order.target(current: en, available: [en, he, ar], now: 20_300)
    #expect(second == ar)
    // A later single tap returns to where the walk started.
    let later = order.target(current: ar, available: [en, he, ar], now: 30_000)
    #expect(later == he)
}

@Test func revertRestoresTheOrder() {
    var order = InputSourceOrder()
    order.noteActive(en, now: 0)
    order.noteActive(he, now: 10_000)
    _ = order.target(current: he, available: [en, he, ar], now: 20_000)
    order.revertLastTap()
    #expect(order.recent == [he, en, ar])
}

@Test func removedLayoutsAreSkippedAndOneLayoutDoesNothing() {
    var order = InputSourceOrder()
    _ = order.target(current: he, available: [en, he, ar], now: 0)
    let next = order.target(current: en, available: [en, he], now: 10_000)
    #expect(next == he)
    let none = order.target(current: he, available: [he], now: 20_000)
    #expect(none == nil)
}
