import Darwin
import Foundation

/// The busy-Mac half of the test. Runs as a child process, so it ends with the
/// test even if the test crashes.
enum Load {
    static let flag = "--load"
    /// A normally busy Mac: one ordinary busy thread per core.
    static let moderateFlag = "--moderate"
    /// Keeps the processor busy but leaves memory alone.
    static let noMemoryFlag = "--cpu-only"
    private static let memoryBytes = 1_500_000_000

    /// Three urgent busy threads per core, far beyond normal use, plus memory that is touched all the time.
    static func runUntilParentExits() -> Never {
        let parent = getppid()
        let moderate = CommandLine.arguments.contains(moderateFlag)
        for _ in 0..<(ProcessInfo.processInfo.activeProcessorCount * (moderate ? 1 : 3)) {
            let thread = Thread {
                var x: UInt64 = 1
                while true { x = x &* 6_364_136_223_846_793_005 &+ 1; if x == 0 { print(x) } }
            }
            thread.qualityOfService = moderate ? .default : .userInteractive
            thread.start()
        }
        if CommandLine.arguments.contains(noMemoryFlag) {
            while getppid() == parent { usleep(200_000) }
            exit(0)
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
        process.arguments = [flag] + CommandLine.arguments.filter { [moderateFlag, noMemoryFlag].contains($0) }
        try process.run()
        return process
    }
}
