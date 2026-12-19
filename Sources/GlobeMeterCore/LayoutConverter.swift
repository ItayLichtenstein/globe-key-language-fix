/// Turns text typed with the wrong keyboard layout into what was meant, by
/// the keys that were pressed: "akuo" (English layout) becomes "שלום", and
/// back. Covers the standard macOS Hebrew and English (ABC/US) layouts.
/// Pure logic: no system calls, nothing remembered.
public enum LayoutConverter {
    /// English-layout character -> the Hebrew-layout character on the same key.
    private static let pairs: [(Character, Character)] = [
        ("q", "/"), ("w", "'"), ("e", "ק"), ("r", "ר"), ("t", "א"), ("y", "ט"),
        ("u", "ו"), ("i", "ן"), ("o", "ם"), ("p", "פ"),
        ("a", "ש"), ("s", "ד"), ("d", "ג"), ("f", "כ"), ("g", "ע"), ("h", "י"),
        ("j", "ח"), ("k", "ל"), ("l", "ך"), (";", "ף"), ("'", ","),
        ("z", "ז"), ("x", "ס"), ("c", "ב"), ("v", "ה"), ("b", "נ"), ("n", "מ"),
        ("m", "צ"), (",", "ת"), (".", "ץ"), ("/", "."), ("`", ";"),
    ]
    private static let hebrewOnKey: [Character: Character] = Dictionary(uniqueKeysWithValues: pairs)
    private static let englishOnKey: [Character: Character] =
        Dictionary(uniqueKeysWithValues: pairs.map { ($1, $0) })

    public enum Direction: Equatable, Sendable { case toHebrew, toEnglish }

    /// Hebrew letters outnumber Latin ones: it was typed in Hebrew by mistake.
    public static func direction(of text: String) -> Direction {
        var hebrew = 0, latin = 0
        for scalar in text.unicodeScalars {
            if (0x05D0...0x05EA).contains(scalar.value) { hebrew += 1 }
            else if scalar.properties.isAlphabetic, scalar.isASCII { latin += 1 }
        }
        return hebrew > latin ? .toEnglish : .toHebrew
    }

    public static func convert(_ text: String) -> String {
        let direction = direction(of: text)
        return String(text.map { character in
            switch direction {
            case .toHebrew:
                let key = Character(character.lowercased())
                return hebrewOnKey[key] ?? character
            case .toEnglish:
                return englishOnKey[character] ?? character
            }
        })
    }
}
