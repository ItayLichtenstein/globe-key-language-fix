import Darwin
import Foundation

/// The busy-Mac half of the test. Runs as a child process, so it ends with the
/// test even if the test crashes.
enum Load {
    static let flag = "--load"
    private static let memoryBytes = 1_500_000_000

    /// Three busy threads per core, plus memory that is touched all the time.
    static func runUntilParentExits() -> Never {
        let parent = getppid()
        for _ in 0..<(ProcessInfo.processInfo.activeProcessorCount * 3) {
            let thread = Thread {
                var x: UInt64 = 1
                while true { x = x &* 6_364_136_223_846_793_005 &+ 1; if x == 0 { print(x) } }
            }
            thread.qualityOfService = .userInteractive
            thread.start()
        }
        let memory = UnsafeMutableRawPointer.allocate(byteCount: memoryBytes, alignment: 16384)
        arc4random_buf(memory, memoryBytes)  // random, so macOS cannot compress it
        let end = Date().addingTimeInterval(600)
        var offset = 0
        while getppid() == parent, Date() < end {
            memory.storeBytes(of: UInt8.random(in: 0...255), toByteOffset: offset, as: UInt8.self)
            offset = (offset + 16384) % memoryBytes
        }
        exit(0)
    }

    static func start() throws -> Process {
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = [flag]
        try process.run()
        return process
    }
}
