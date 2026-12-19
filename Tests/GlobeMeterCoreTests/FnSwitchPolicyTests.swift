import Testing
@testable import GlobeMeterCore

@Test func fnAloneLeavesSwitchingToMacOS() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed(keyAlreadyDown: false)
    #expect(!policy.isSwitching)
    #expect(policy.fnReleased() == nil)
}

@Test func letterWithFnSwitchesAndIsHeldWithoutFn() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed(keyAlreadyDown: false)
    let held = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    #expect(held == .init(disposition: .hold(stripFn: true), command: .switchToNext))

    policy.switchConfirmed()
    let next = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    #expect(next == .init(disposition: .passWithoutFn, command: nil))
    #expect(policy.fnReleased() == nil)
}

@Test func repeatsDuringSwitchAreDropped() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed(keyAlreadyDown: false)
    _ = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    let decision = policy.key(.letter, isDown: true, isRepeat: true, fnFlag: true)
    #expect(decision.disposition == .drop)
}

@Test func arrowWithFnIsAShortcut() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed(keyAlreadyDown: false)
    let decision = policy.key(.arrow, isDown: true, isRepeat: false, fnFlag: true)
    #expect(decision == .init(disposition: .pass, command: nil))
    #expect(policy.fnReleased() == nil)
}

@Test func modifierWithFnIsAShortcut() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed(keyAlreadyDown: true)
    policy.modifierPressedWithFn()
    let letter = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    #expect(letter.command == nil)
    #expect(policy.fnReleased() == nil)
}

@Test func onlyTheFirstKeyDecides() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed(keyAlreadyDown: false)
    _ = policy.key(.arrow, isDown: true, isRepeat: false, fnFlag: true)
    let letter = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    #expect(letter == .init(disposition: .passWithoutFn, command: nil))
}

private func tappedAlone() -> FnSwitchPolicy {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed(keyAlreadyDown: false)
    _ = policy.fnReleased()
    return policy
}

@Test func typingAfterATapIsHeldUntilMacOSSwitches() {
    var policy = tappedAlone()
    let down = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: false)
    #expect(down == .init(disposition: .hold(stripFn: false), command: nil))
    // Everything after the first letter is held too, so the order is kept.
    #expect(policy.key(.letter, isDown: false, isRepeat: false, fnFlag: false).disposition == .hold(stripFn: false))
    #expect(policy.key(.backspace, isDown: true, isRepeat: false, fnFlag: false).disposition == .hold(stripFn: false))
    #expect(policy.key(.letter, isDown: true, isRepeat: true, fnFlag: false).disposition == .drop)

    policy.macOSSwitched()
    #expect(policy.key(.letter, isDown: true, isRepeat: false, fnFlag: false).disposition == .pass)
    #expect(policy.macOSTimedOut() == nil)
}

@Test func fnFixSwitchesWhenMacOSDoesNot() {
    var policy = tappedAlone()
    _ = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: false)
    #expect(policy.macOSTimedOut() == .switchToNext)
    #expect(policy.key(.letter, isDown: true, isRepeat: false, fnFlag: false).disposition == .hold(stripFn: false))
    policy.switchConfirmed()
    #expect(policy.key(.letter, isDown: true, isRepeat: false, fnFlag: false).disposition == .pass)
}

@Test func arrowsAndShortcutsAfterATapAreNotDelayed() {
    var policy = tappedAlone()
    #expect(policy.key(.arrow, isDown: true, isRepeat: false, fnFlag: false).disposition == .pass)
    #expect(policy.key(.shortcut, isDown: true, isRepeat: false, fnFlag: false).disposition == .pass)
}

@Test func tappingAgainWithNothingTypedDoesNotSwitchTwice() {
    var policy = tappedAlone()
    #expect(policy.fnPressed(keyAlreadyDown: false) == nil)
    #expect(!policy.isAwaitingMacOS)
}

@Test func tappingAgainAfterTypingSwitchesForTheHeldKeys() {
    var policy = tappedAlone()
    _ = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: false)
    #expect(policy.fnPressed(keyAlreadyDown: false) == .switchToNext)
}

@Test func shortcutsAreNotWaitedFor() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed(keyAlreadyDown: false)
    _ = policy.key(.arrow, isDown: true, isRepeat: false, fnFlag: true)
    _ = policy.fnReleased()
    #expect(!policy.isAwaitingMacOS)
    #expect(policy.macOSTimedOut() == nil)
}

@Test func letterToggleOffKeepsFnShortcut() {
    var policy = FnSwitchPolicy()
    policy.typesLettersInNewLanguage = false
    _ = policy.fnPressed(keyAlreadyDown: false)
    let decision = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    #expect(decision == .init(disposition: .pass, command: nil))
}

@Test func keyHeldFromBeforeFnSwitchesOnRelease() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed(keyAlreadyDown: true)
    // The key-up of the letter pressed before fn is not a combo.
    let up = policy.key(.letter, isDown: false, isRepeat: false, fnFlag: true)
    #expect(up.command == nil)
    #expect(policy.fnReleased() == .switchToNext)
    #expect(policy.isSwitching)
}

/// On a slow Mac the event tap can be paused and miss fn going up.
@Test func typingAfterALostFnReleaseDoesNotSwitch() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed(keyAlreadyDown: false)
    policy.eventsLost()
    let letter = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: false)
    #expect(letter == .init(disposition: .pass, command: nil))
    // The next press works as usual.
    _ = policy.fnPressed(keyAlreadyDown: false)
    _ = policy.fnReleased()
    #expect(policy.isAwaitingMacOS)
}

@Test func lostEventsKeepHeldKeysWaiting() {
    var policy = tappedAlone()
    _ = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: false)
    policy.eventsLost()
    #expect(policy.macOSTimedOut() == .switchToNext)
}

/// FnFix sees typing only while the policy is not idle, so idle must mean
/// that a key would pass unchanged.
@Test func idleOnlyWhenNothingIsInFlight() {
    var policy = FnSwitchPolicy()
    #expect(policy.isIdle)
    _ = policy.fnPressed(keyAlreadyDown: false)
    #expect(!policy.isIdle)
    _ = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    _ = policy.fnReleased()
    #expect(!policy.isIdle)
    policy.switchConfirmed()
    #expect(policy.isIdle)

    var tapped = tappedAlone()
    #expect(!tapped.isIdle)
    tapped.macOSSwitched()
    #expect(tapped.isIdle)
    #expect(tapped.key(.letter, isDown: true, isRepeat: false, fnFlag: false).disposition == .pass)
}
