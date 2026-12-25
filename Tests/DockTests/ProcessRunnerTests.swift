import XCTest
@testable import DockCore

// Regression cover for ProcessRunner. The deadlock it prevents — a child
// filling the ~64 KB pipe buffer while the parent waits for it to exit — was
// invisible to the existing suite, because no test produced that much output.
final class ProcessRunnerTests: XCTestCase {
    private let shell = URL(fileURLWithPath: "/bin/sh")

    private func run(
        _ command: String,
        timeout: TimeInterval = 20,
        maxOutputBytes: Int = 4 * 1024 * 1024
    ) -> ProcessResult? {
        ProcessRunner.run(
            executable: shell,
            arguments: ["-c", command],
            timeout: timeout,
            maxOutputBytes: maxOutputBytes
        )
    }

    func testCapturesStdoutAndStderrSeparately() throws {
        let result = try XCTUnwrap(run("echo to-out; echo to-err >&2"))
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(result.standardOutput, "to-out\n")
        XCTAssertEqual(result.standardError, "to-err\n")
        XCTAssertFalse(result.timedOut)
    }

    func testMergedStreamsGoToStandardOutput() throws {
        let result = try XCTUnwrap(ProcessRunner.run(
            executable: shell,
            arguments: ["-c", "echo to-out; echo to-err >&2"],
            timeout: 20,
            mergeStandardError: true
        ))
        XCTAssertTrue(result.standardOutput.contains("to-out"))
        XCTAssertTrue(result.standardOutput.contains("to-err"))
        XCTAssertTrue(result.standardError.isEmpty)
    }

    func testReportsNonZeroExitCode() throws {
        let result = try XCTUnwrap(run("exit 3"))
        XCTAssertEqual(result.exitCode, 3)
        XCTAssertFalse(result.timedOut)
    }

    // The deadlock itself: far more output than a pipe buffer holds. Before the
    // runner drained concurrently, this never returned.
    func testLargeOutputDoesNotDeadlock() throws {
        let result = try XCTUnwrap(run("yes skilldock | head -c 2000000"))
        XCTAssertFalse(result.timedOut, "输出超过管道缓冲时卡死了")
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(result.standardOutput.count, 2_000_000)
    }

    func testLargeOutputOnBothStreamsDoesNotDeadlock() throws {
        let result = try XCTUnwrap(run("""
        (yes out | head -c 1000000) &
        (yes err | head -c 1000000 >&2) &
        wait
        """))
        XCTAssertFalse(result.timedOut, "stdout 与 stderr 同时写满时卡死了")
        XCTAssertEqual(result.standardOutput.count, 1_000_000)
        XCTAssertEqual(result.standardError.count, 1_000_000)
    }

    // Output beyond the cap is discarded but still drained, so a child that
    // writes without bound is neither a memory nor a deadlock problem.
    func testOutputBeyondCapIsTruncatedWithoutHanging() throws {
        let result = try XCTUnwrap(run("yes x | head -c 500000", maxOutputBytes: 1024))
        XCTAssertFalse(result.timedOut)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(result.standardOutput.count, 1024)
    }

    func testTimeoutTerminatesProcess() throws {
        let started = Date()
        let result = try XCTUnwrap(run("sleep 30", timeout: 1))
        XCTAssertTrue(result.timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(started), 10,
                          "超时后未能在合理时间内返回")
    }

    // A command that ignores SIGTERM must still be reaped via SIGKILL.
    func testTimeoutKillsProcessThatIgnoresSIGTERM() throws {
        let started = Date()
        let result = try XCTUnwrap(run("trap '' TERM; sleep 30", timeout: 1))
        XCTAssertTrue(result.timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(started), 15,
                          "忽略 SIGTERM 的进程没有被强杀")
    }

    // A child that exits while a grandchild still holds the pipe must not
    // block the runner forever.
    func testReturnsEvenWhenGrandchildHoldsPipeOpen() throws {
        let started = Date()
        let result = try XCTUnwrap(run("sleep 20 & echo done", timeout: 10))
        XCTAssertFalse(result.timedOut)
        XCTAssertTrue(result.standardOutput.contains("done"))
        XCTAssertLessThan(Date().timeIntervalSince(started), 15,
                          "孙进程持有管道时没有及时返回")
    }

    func testMissingExecutableReturnsNil() {
        XCTAssertNil(ProcessRunner.run(
            executable: URL(fileURLWithPath: "/nonexistent/skilldock-test-binary"),
            arguments: [],
            timeout: 5
        ))
    }

    func testPassesEnvironmentAndWorkingDirectory() throws {
        let result = try XCTUnwrap(ProcessRunner.run(
            executable: shell,
            arguments: ["-c", "echo \"$SKILLDOCK_TEST_VAR\"; pwd"],
            currentDirectory: URL(fileURLWithPath: "/tmp"),
            environment: ["SKILLDOCK_TEST_VAR": "carried", "PATH": "/usr/bin:/bin"],
            timeout: 20
        ))
        XCTAssertTrue(result.standardOutput.contains("carried"))
        XCTAssertTrue(result.standardOutput.contains("/tmp")
                      || result.standardOutput.contains("/private/tmp"))
    }

    // Version probes must still find a version when a tool writes to stderr.
    func testVersionProbeReadsStderr() {
        let dock = Dock(home: FileManager.default.temporaryDirectory
            .appendingPathComponent("skilldock-probe-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: dock.home) }

        let version = dock.probeVersion(
            executablePath: "/bin/sh",
            args: ["-c", "echo 'go version go1.22.1 darwin/arm64' >&2"]
        )
        XCTAssertEqual(version, "1.22.1")
    }
}
