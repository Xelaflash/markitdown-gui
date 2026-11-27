import Foundation

struct ProcessResult: Sendable {
    let status: Int32
    let stdout: String
    let stderr: String

    var succeeded: Bool { status == 0 }
}

/// Runs a child process off the main actor and collects its output.
enum ProcessRunner {
    /// - Parameter onLine: called (on a background thread) for every line written
    ///   to stdout or stderr, as it arrives.
    static func run(
        _ executable: URL,
        arguments: [String],
        environment: [String: String],
        currentDirectory: URL? = nil,
        onLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> ProcessResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }
        process.standardInput = FileHandle.nullDevice

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let exit = ExitWaiter()
        process.terminationHandler = { exit.finish($0.terminationStatus) }

        try process.run()

        async let out = collect(outPipe.fileHandleForReading, onLine: onLine)
        async let err = collect(errPipe.fileHandleForReading, onLine: onLine)
        let (stdout, stderr) = try await (out, err)
        let status = await exit.wait()
        return ProcessResult(status: status, stdout: stdout, stderr: stderr)
    }

    /// A minimal environment for child processes. Nothing from the user's shell
    /// configuration leaks in, except proxy settings needed to reach the network.
    static func baseEnvironment() -> [String: String] {
        let inherited = ProcessInfo.processInfo.environment
        var env: [String: String] = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": NSHomeDirectory(),
            "LANG": "en_US.UTF-8",
            "LC_ALL": "en_US.UTF-8",
            "TMPDIR": FileManager.default.temporaryDirectory.path,
            "NO_COLOR": "1",
            "PYTHONIOENCODING": "utf-8",
        ]
        for key in ["USER", "LOGNAME", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY",
                    "http_proxy", "https_proxy", "all_proxy", "no_proxy"] {
            if let value = inherited[key] { env[key] = value }
        }
        return env
    }

    private static func collect(
        _ handle: FileHandle,
        onLine: (@Sendable (String) -> Void)?
    ) async throws -> String {
        var lines: [String] = []
        for try await line in handle.bytes.lines {
            lines.append(line)
            onLine?(line)
        }
        return lines.joined(separator: "\n")
    }
}

/// Bridges `Process.terminationHandler` to async/await, whichever happens first.
private final class ExitWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var status: Int32?
    private var continuation: CheckedContinuation<Int32, Never>?

    func finish(_ value: Int32) {
        lock.lock()
        if let continuation {
            self.continuation = nil
            lock.unlock()
            continuation.resume(returning: value)
        } else {
            status = value
            lock.unlock()
        }
    }

    func wait() async -> Int32 {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let status {
                lock.unlock()
                continuation.resume(returning: status)
            } else {
                self.continuation = continuation
                lock.unlock()
            }
        }
    }
}
