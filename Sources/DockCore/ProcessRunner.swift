import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// Every child process SkillDock starts (git, runtime version probes, skill
// verification commands) goes through here.
//
// Two failure modes this exists to prevent:
//
// 1. Pipe deadlock. A pipe holds only ~64 KB. Waiting for the process to exit
//    *before* reading its output deadlocks as soon as the child writes more
//    than that: the child blocks writing, the parent blocks waiting. Output is
//    therefore drained on background threads while the process runs.
//
// 2. A missing EOF. The parent keeps its own copy of each pipe's write end
//    open, so a reader never sees end-of-file and hangs forever. The write
//    ends are closed right after launch.
//
// Output is capped so a runaway child cannot exhaust memory, but reading
// continues past the cap — stopping early would re-create the deadlock.

struct ProcessResult {
    let exitCode: Int32
    let standardOutput: String
    let standardError: String
    let timedOut: Bool

    /// stdout and stderr joined, for callers that do not care which stream
    /// a version string or a log line arrived on.
    var combinedOutput: String {
        [standardOutput, standardError].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

enum ProcessRunner {
    /// - Parameters:
    ///   - mergeStandardError: route stderr into stdout, as a shell would.
    ///   - maxOutputBytes: per-stream cap on retained output.
    /// - Returns: the result, or `nil` when the process could not be launched.
    @discardableResult
    static func run(
        executable: URL,
        arguments: [String],
        currentDirectory: URL? = nil,
        environment: [String: String]? = nil,
        timeout: TimeInterval,
        mergeStandardError: Bool = false,
        maxOutputBytes: Int = 4 * 1024 * 1024
    ) -> ProcessResult? {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }
        if let environment { process.environment = environment }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = mergeStandardError ? outPipe : errPipe

        let outBox = OutputBox(limit: maxOutputBytes)
        let errBox = OutputBox(limit: maxOutputBytes)
        // Each blocking read gets its own OS thread. Using the global dispatch
        // queue would let blocked reads exhaust libdispatch's worker pool and
        // starve other processes (and tests) when several run concurrently.
        let readers = DispatchGroup()
        readers.enter()
        Thread {
            outBox.drain(outPipe.fileHandleForReading)
            readers.leave()
        }.start()
        if !mergeStandardError {
            readers.enter()
            Thread {
                errBox.drain(errPipe.fileHandleForReading)
                readers.leave()
            }.start()
        }

        do {
            try process.run()
        } catch {
            // The child never started, so nothing will ever write to the pipes.
            try? outPipe.fileHandleForWriting.close()
            try? errPipe.fileHandleForWriting.close()
            _ = readers.wait(timeout: .now() + 1)
            return nil
        }

        // Drop the parent's write ends so the readers can observe EOF.
        try? outPipe.fileHandleForWriting.close()
        if !mergeStandardError { try? errPipe.fileHandleForWriting.close() }

        let exited = DispatchSemaphore(value: 0)
        Thread {
            process.waitUntilExit()
            exited.signal()
        }.start()

        var timedOut = false
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            if process.isRunning { process.terminate() }
            if exited.wait(timeout: .now() + 2) == .timedOut {
                // SIGTERM was ignored; do not leave the child behind.
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                _ = exited.wait(timeout: .now() + 2)
            }
        }

        // A grandchild may still hold the pipe open; do not wait forever.
        _ = readers.wait(timeout: .now() + 2)

        return ProcessResult(
            exitCode: process.isRunning ? -1 : process.terminationStatus,
            standardOutput: outBox.text,
            standardError: mergeStandardError ? "" : errBox.text,
            timedOut: timedOut
        )
    }
}

/// Thread-safe accumulator that keeps reading to EOF while retaining at most
/// `limit` bytes.
private final class OutputBox {
    private let limit: Int
    private let lock = NSLock()
    private var data = Data()

    init(limit: Int) { self.limit = limit }

    func drain(_ handle: FileHandle) {
        // FileHandle.read(upToCount:) loops until the requested count or EOF on
        // Darwin, which hangs when a grandchild keeps the pipe open. POSIX read
        // returns whatever is already buffered, so output is delivered promptly.
        let fd = handle.fileDescriptor
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            if count < 0 {
                if errno == EINTR { continue }
                break
            }
            if count == 0 { break }
            lock.lock()
            if data.count < limit {
                data.append(buffer, count: min(Int(count), limit - data.count))
            }
            lock.unlock()
        }
        try? handle.close()
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}
