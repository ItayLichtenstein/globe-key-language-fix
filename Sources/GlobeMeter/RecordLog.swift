import Foundation
import GlobeMeterCore

/// Appends records to a local JSON Lines file inside the app's sandbox container.
final class RecordLog {
    let directory: URL
    let fileURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = support.appendingPathComponent("GlobeMeter", isDirectory: true)
        fileURL = directory.appendingPathComponent("records.jsonl")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func append(_ record: some Encodable) {
        guard let line = try? RecordCoding.line(record) else { return }
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: fileURL)
        }
    }
}
