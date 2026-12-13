import Testing
@testable import GlobeMeterCore

@Test func fnAloneLeavesSwitchingToMacOS() {
    var policy = FnSwitchPolicy()
    policy.fnPressed(keyAlreadyDown: false)
    #expect(!policy.isSwitching)
    #expect(policy.fnReleased() == nil)
}

@Test func letterWithFnSwitchesAndIsHeldWithoutFn() {
    var policy = FnSwitchPolicy()
    policy.fnPressed(keyAlreadyDown: false)
    let held = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    #expect(held == .init(disposition: .hold(stripFn: true), command: .switchToNext))

    policy.switchConfirmed()
    let next = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    #expect(next == .init(disposition: .passWithoutFn, command: nil))
    #expect(policy.fnReleased() == nil)
}

@Test func repeatsDuringSwitchAreDropped() {
    var policy = FnSwitchPolicy()
    policy.fnPressed(keyAlreadyDown: false)
    _ = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    let decision = policy.key(.letter, isDown: true, isRepeat: true, fnFlag: true)
    #expect(decision.disposition == .drop)
}

@Test func arrowWithFnIsAShortcut() {
    var policy = FnSwitchPolicy()
    policy.fnPressed(keyAlreadyDown: false)
    let decision = policy.key(.arrow, isDown: true, isRepeat: false, fnFlag: true)
    #expect(decision == .init(disposition: .pass, command: nil))
    #expect(policy.fnReleased() == nil)
}

@Test func modifierWithFnIsAShortcut() {
    var policy = FnSwitchPolicy()
    policy.fnPressed(keyAlreadyDown: true)
    policy.modifierPressedWithFn()
    let letter = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    #expect(letter.command == nil)
    #expect(policy.fnReleased() == nil)
}

@Test func onlyTheFirstKeyDecides() {
    var policy = FnSwitchPolicy()
    policy.fnPressed(keyAlreadyDown: false)
    _ = policy.key(.arrow, isDown: true, isRepeat: false, fnFlag: true)
    let letter = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    #expect(letter == .init(disposition: .passWithoutFn, command: nil))
}

@Test func keyAfterFnReleaseChangesNothing() {
    var policy = FnSwitchPolicy()
    policy.fnPressed(keyAlreadyDown: false)
    _ = policy.fnReleased()
    let decision = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: false)
    #expect(decision == .init(disposition: .pass, command: nil))
}

@Test func letterToggleOffKeepsFnShortcut() {
    var policy = FnSwitchPolicy()
    policy.typesLettersInNewLanguage = false
    policy.fnPressed(keyAlreadyDown: false)
    let decision = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    #expect(decision == .init(disposition: .pass, command: nil))
}

@Test func keyHeldFromBeforeFnSwitchesOnRelease() {
    var policy = FnSwitchPolicy()
    policy.fnPressed(keyAlreadyDown: true)
    // The key-up of the letter pressed before fn is not a combo.
    let up = policy.key(.letter, isDown: false, isRepeat: false, fnFlag: true)
    #expect(up.command == nil)
    #expect(policy.fnReleased() == .switchToNext)
    #expect(policy.isSwitching)
}
