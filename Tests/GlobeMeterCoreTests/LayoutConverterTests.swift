import Testing
@testable import GlobeMeterCore

@Test func englishKeysBecomeHebrew() {
    #expect(LayoutConverter.convert("akuo") == "שלום")
    #expect(LayoutConverter.convert("nv aub/") == "מה שונ.")
    #expect(LayoutConverter.convert("Akuo 123") == "שלום 123")
}

@Test func hebrewKeysBecomeEnglish() {
    #expect(LayoutConverter.convert("יקךךם") == "hello")
    #expect(LayoutConverter.convert("יקךךם, , איקרק") == "hello' ' there")
}

@Test func convertingTwiceGivesTheTextBack() {
    for text in ["akuo, nv amkl?", "יקךךם אישא'ד"] {
        #expect(LayoutConverter.convert(LayoutConverter.convert(text)) == text)
    }
}

@Test func directionFollowsTheMajority() {
    #expect(LayoutConverter.direction(of: "akuo") == .toHebrew)
    #expect(LayoutConverter.direction(of: "יקךךם") == .toEnglish)
    #expect(LayoutConverter.direction(of: "שלום a") == .toEnglish)
}
