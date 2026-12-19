/// A key on the keyboard, with or without Shift.
public struct KeyPress: Hashable, Sendable {
    public var code: UInt16
    public var shift: Bool
    public init(code: UInt16, shift: Bool) {
        self.code = code
        self.shift = shift
    }
}

/// What each key types in one keyboard layout. FnFix reads it from the
/// layouts installed on the Mac, so any pair of languages works.
public struct KeyLayout: Sendable {
    public let id: String
    let characters: [KeyPress: Character]
    let keys: [Character: KeyPress]
    /// Letters typed without Shift: what tells one language's text from another's.
    let plainLetters: Set<Character>

    public init(id: String, characters: [KeyPress: Character]) {
        self.id = id
        self.characters = characters
        plainLetters = Set(characters.filter { !$0.key.shift && $0.value.isLetter }.values)
        var keys: [Character: KeyPress] = [:]
        // Prefer the unshifted key when two keys type the same character.
        for (key, character) in characters.sorted(by: { !$0.key.shift && $1.key.shift }) where keys[character] == nil {
            keys[character] = key
        }
        self.keys = keys
    }
}

/// Turns text typed with the wrong keyboard layout into what was meant, by
/// the keys that were pressed: "akuo" (English layout) becomes "שלום", and
/// back. Pure logic: no system calls, nothing remembered.
public enum LayoutConverter {
    /// The layout the text was typed in: the one that has the most of its letters.
    public static func source(of text: String, among layouts: [KeyLayout]) -> KeyLayout? {
        let letters = text.filter(\.isLetter)
        guard !letters.isEmpty else { return nil }
        let scored = layouts.map { layout in
            (layout, letters.filter { layout.keys[$0] != nil || layout.keys[Character($0.lowercased())] != nil }.count)
        }
        guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 > 0 else { return nil }
        return best.0
    }

    /// How many characters at the end of `text` (the line up to the cursor)
    /// were typed in one language: from the last letter back to where letters
    /// of another language begin. Spaces and punctuation in between are part
    /// of it. 0 if there are no letters.
    public static func lengthOfLastRun(in text: String, among layouts: [KeyLayout]) -> Int {
        let characters = Array(text)
        func owners(_ character: Character) -> Set<String> {
            let lower = Character(character.lowercased())
            return Set(layouts.filter { $0.plainLetters.contains(character) || $0.plainLetters.contains(lower) }.map(\.id))
        }
        guard let last = characters.lastIndex(where: \.isLetter) else { return 0 }
        let language = owners(characters[last])
        guard !language.isEmpty else { return 0 }
        var start = last
        var index = last - 1
        while index >= 0, characters[index] != "\n" {
            let character = characters[index]
            if character.isLetter {
                guard !owners(character).isDisjoint(with: language) else { break }
                start = index
            }
            index -= 1
        }
        return characters.count - start
    }

    /// Where the text should go: with two layouts the other one; with more, the
    /// most recently used one (`recent`, newest first) that is not the source.
    public static func target(from source: KeyLayout, among layouts: [KeyLayout], recent: [String]) -> KeyLayout? {
        let others = layouts.filter { $0.id != source.id }
        if let id = recent.first(where: { id in others.contains { $0.id == id } }) {
            return others.first { $0.id == id }
        }
        return others.first
    }

    public static func convert(_ text: String, from: KeyLayout, to: KeyLayout) -> String {
        String(text.map { character in
            if let key = from.keys[character] {
                let converted = to.characters[key] ?? character
                // An uppercase Latin letter typed by mistake: use the plain key.
                if key.shift, character.isLetter, converted == character,
                   let plain = to.characters[KeyPress(code: key.code, shift: false)] {
                    return plain
                }
                return converted
            }
            let lower = Character(character.lowercased())
            if lower != character, let key = from.keys[lower], let converted = to.characters[key] {
                return converted
            }
            return character
        })
    }

    /// Converts the text to the layout it was meant for. Nil if there is
    /// nothing to convert.
    public static func convert(_ text: String, layouts: [KeyLayout], recent: [String])
        -> (text: String, target: KeyLayout)? {
        guard let source = source(of: text, among: layouts),
              let target = target(from: source, among: layouts, recent: recent) else { return nil }
        let converted = convert(text, from: source, to: target)
        return converted == text ? nil : (converted, target)
    }
}
