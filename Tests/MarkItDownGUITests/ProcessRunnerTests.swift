import Foundation
import Testing
@testable import MarkItDownGUI

@Suite struct ProcessRunnerTests {
    let sleep = URL(filePath: "/bin/sleep")
    let env = ["PATH": "/usr/bin:/bin"]

    @Test func collectsOutputAndStatus() async throws {
        let result = try await ProcessRunner.run(URL(filePath: "/bin/sh"),
                                                 arguments: ["-c", "echo out; echo err >&2; exit 3"],
                                                 environment: env)
        #expect(result.status == 3)
        #expect(result.stdout == "out")
        #expect(result.stderr == "err")
    }

    @Test func timeoutStopsTheProcess() async throws {
        let start = ContinuousClock.now
        await #expect(throws: ProcessError.timedOut(.seconds(1))) {
            _ = try await ProcessRunner.run(sleep, arguments: ["30"], environment: env, timeout: .seconds(1))
        }
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func cancellationStopsTheProcess() async throws {
        let start = ContinuousClock.now
        let task = Task {
            try await ProcessRunner.run(sleep, arguments: ["30"], environment: env)
        }
        try await Task.sleep(for: .milliseconds(300))
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(ContinuousClock.now - start < .seconds(10))
    }
}
