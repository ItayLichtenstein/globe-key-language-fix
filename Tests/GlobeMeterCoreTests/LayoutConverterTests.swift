import Testing
@testable import GlobeMeterCore

/// The standard macOS English and Hebrew layouts, for the keys used here.
private let rows: [(UInt16, Character, Character, Character)] = [
    // code, English, English with Shift, Hebrew
    (12, "q", "Q", "/"), (13, "w", "W", "'"), (14, "e", "E", "ק"), (15, "r", "R", "ר"),
    (17, "t", "T", "א"), (16, "y", "Y", "ט"), (32, "u", "U", "ו"), (34, "i", "I", "ן"),
    (31, "o", "O", "ם"), (35, "p", "P", "פ"), (0, "a", "A", "ש"), (1, "s", "S", "ד"),
    (2, "d", "D", "ג"), (3, "f", "F", "כ"), (5, "g", "G", "ע"), (4, "h", "H", "י"),
    (38, "j", "J", "ח"), (40, "k", "K", "ל"), (37, "l", "L", "ך"), (41, ";", ":", "ף"),
    (39, "'", "\"", ","), (6, "z", "Z", "ז"), (7, "x", "X", "ס"), (8, "c", "C", "ב"),
    (9, "v", "V", "ה"), (11, "b", "B", "נ"), (45, "n", "N", "מ"), (46, "m", "M", "צ"),
    (43, ",", "<", "ת"), (47, ".", ">", "ץ"), (44, "/", "?", "."), (49, " ", " ", " "),
]
private let english = KeyLayout(id: "ABC", characters: Dictionary(uniqueKeysWithValues:
    rows.map { (KeyPress(code: $0.0, shift: false), $0.1) } + rows.filter { $0.0 != 49 }.map { (KeyPress(code: $0.0, shift: true), $0.2) }))
private let hebrew = KeyLayout(id: "Hebrew", characters: Dictionary(uniqueKeysWithValues:
    rows.map { (KeyPress(code: $0.0, shift: false), $0.3) } + [(KeyPress(code: 44, shift: true), Character("?"))]))
private let russian = KeyLayout(id: "Russian", characters: [
    KeyPress(code: 0, shift: false): "ф", KeyPress(code: 40, shift: false): "л", KeyPress(code: 49, shift: false): " ",
])

private func convert(_ text: String, recent: [String] = []) -> String? {
    LayoutConverter.convert(text, layouts: [english, hebrew], recent: recent)?.text
}

@Test func englishKeysBecomeHebrew() {
    #expect(convert("akuo") == "שלום")
    #expect(convert("Akuo") == "שלום")
    #expect(convert("nv aub/") == "מה שונ.")
}

@Test func hebrewKeysBecomeEnglish() {
    #expect(convert("יקךךם") == "hello")
}

@Test func convertingTwiceGivesTheTextBack() {
    for text in ["akuo, nv amkl?", "יקךךם אישא'ד"] {
        #expect(convert(convert(text)!) == text)
    }
}

@Test func nothingToConvert() {
    #expect(convert("123 !") == nil)
}

/// With three layouts, the text goes to the last one used that is not its own.
@Test func threeLayoutsUseTheMostRecentOther() {
    let all = [english, hebrew, russian]
    let toHebrew = LayoutConverter.convert("ak", layouts: all, recent: ["ABC", "Hebrew", "Russian"])
    #expect(toHebrew?.target.id == "Hebrew")
    let toRussian = LayoutConverter.convert("ak", layouts: all, recent: ["Russian", "ABC", "Hebrew"])
    #expect(toRussian?.text == "фл")
}

@Test func lastRunStopsWhereTheLanguageChanges() {
    let layouts = [english, hebrew]
    #expect(LayoutConverter.lengthOfLastRun(in: "היי akuo nv", among: layouts) == "akuo nv".count)
    #expect(LayoutConverter.lengthOfLastRun(in: "hi יקךךם", among: layouts) == "יקךךם".count)
    #expect(LayoutConverter.lengthOfLastRun(in: "akuo nv", among: layouts) == 7)
    #expect(LayoutConverter.lengthOfLastRun(in: "היי akuo/", among: layouts) == "akuo/".count)
    #expect(LayoutConverter.lengthOfLastRun(in: "123 ", among: layouts) == 0)
    #expect(LayoutConverter.lengthOfLastRun(in: "first line\nakuo", among: layouts) == 4)
}
