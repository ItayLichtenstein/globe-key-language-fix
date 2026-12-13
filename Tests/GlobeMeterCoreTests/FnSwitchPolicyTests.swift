import Testing
@testable import GlobeMeterCore

@Test func fnDownSwitchesImmediately() {
    var policy = FnSwitchPolicy()
    let command = policy.fnPressed()
    #expect(command == .switchToNext)
    #expect(policy.isSwitching)
    let again = policy.fnPressed()
    #expect(again == nil)
}

@Test func letterDuringSwitchIsHeldWithoutFnThenPasses() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed()
    let held = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    #expect(held == .init(disposition: .hold(stripFn: true), command: nil))

    policy.switchConfirmed()
    let next = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    #expect(next == .init(disposition: .passWithoutFn, command: nil))
}

@Test func repeatsDuringSwitchAreDropped() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed()
    let decision = policy.key(.letter, isDown: true, isRepeat: true, fnFlag: false)
    #expect(decision.disposition == .drop)
}

@Test func arrowAsFirstKeyRevertsAndKeepsFn() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed()
    policy.switchConfirmed()
    let decision = policy.key(.arrow, isDown: true, isRepeat: false, fnFlag: true)
    #expect(decision == .init(disposition: .hold(stripFn: false), command: .revert))
    #expect(policy.isSwitching)
}

@Test func modifierWithFnReverts() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed()
    policy.switchConfirmed()
    let command = policy.modifierPressedWithFn()
    #expect(command == .revert)
    let second = policy.modifierPressedWithFn()
    #expect(second == nil)
}

@Test func onlyTheFirstKeyDecides() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed()
    policy.switchConfirmed()
    _ = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    let arrow = policy.key(.arrow, isDown: true, isRepeat: false, fnFlag: true)
    #expect(arrow == .init(disposition: .pass, command: nil))
}

@Test func keyAfterFnReleaseChangesNothing() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed()
    policy.switchConfirmed()
    policy.fnReleased()
    let decision = policy.key(.arrow, isDown: true, isRepeat: false, fnFlag: false)
    #expect(decision == .init(disposition: .pass, command: nil))
}

@Test func letterToggleOffKeepsFnShortcut() {
    var policy = FnSwitchPolicy()
    policy.typesLettersInNewLanguage = false
    _ = policy.fnPressed()
    policy.switchConfirmed()
    let decision = policy.key(.letter, isDown: true, isRepeat: false, fnFlag: true)
    #expect(decision == .init(disposition: .hold(stripFn: false), command: .revert))
}

@Test func keyHeldBeforeFnDoesNotDecide() {
    var policy = FnSwitchPolicy()
    _ = policy.fnPressed()
    policy.switchConfirmed()
    // The key-up of a letter pressed before fn is not a combo.
    let up = policy.key(.letter, isDown: false, isRepeat: false, fnFlag: true)
    #expect(up.command == nil)
    let arrow = policy.key(.arrow, isDown: true, isRepeat: false, fnFlag: true)
    #expect(arrow.command == .revert)
}
