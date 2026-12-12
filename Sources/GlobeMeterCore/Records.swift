import Foundation

/// One fn/globe press and what happened in the observation window after it.
/// By design there is no field that can hold a key code or a character.
public struct EpisodeRecord: Codable, Equatable, Sendable {
    public var type = "fn"
    public var startedAt: Date
    public var sourceBefore: String
    public var sourceAfter: String
    public var frontApp: String?
    public var secureInput: Bool
    /// Time fn was held down. Nil if the release was never seen.
    public var holdMs: Double?
    /// Time since the previous key press: were you typing when you pressed fn?
    public var msSinceLastKey: Double?
    public var msSincePreviousFn: Double?
    /// Keys still held when fn went down (pressed before fn, released after).
    public var keysHeldAtFnDown: Int
    /// Keys pressed while fn was still held (the suspected cause of misses).
    public var keysDuringFn: Int
    public var firstKeyDuringFn: KeyClass?
    public var msToFirstKeyDuringFn: Double?
    /// Another modifier (Shift, Control...) changed while fn was held.
    public var modifierDuringFn: Bool
    public var switchCount: Int
    public var switchMsFromDown: Double?
    public var switchMsFromUp: Double?
    /// Letter keys typed after fn was released and before the switch
    /// (all of the window's letter keys if there was no switch).
    public var layoutKeysBeforeSwitch: Int
    public var layoutKeysInWindow: Int
    public var backspacesInWindow: Int
}

/// A timestamped marker: session start, a miss marked by hand, a tap reset.
public struct EventRecord: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case session, mark, tapDisabled
    }

    public var type: Kind
    public var at: Date
    public var osVersion: String?

    public init(type: Kind, at: Date, osVersion: String? = nil) {
        self.type = type
        self.at = at
        self.osVersion = osVersion
    }
}

public enum RecordCoding {
    /// One JSON object per line, stable key order.
    public static func line(_ record: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(record)
        data.append(0x0A)
        return data
    }
}
