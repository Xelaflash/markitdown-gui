import Foundation

struct ProcessResult: Sendable {
    let status: Int32
    let stdout: String
    let stderr: String

    var succeeded: Bool { status == 0 }
}

enum ProcessError: Error, Equatable {
    /// The process ran longer than the allowed time and was stopped.
    case timedOut(Duration)
}

/// Runs a child process off the main actor and collects its output.
enum ProcessRunner {
    /// - Parameters:
    ///   - timeout: stop the process (SIGTERM, then SIGKILL) and throw
    ///     `ProcessError.timedOut` if it runs longer than this.
    ///   - onLine: called (on a background thread) for every line written
    ///     to stdout or stderr, as it arrives.
    /// - Throws: `CancellationError` if the calling task is cancelled; the
    ///   process is stopped in that case too.
    static func run(
        _ executable: URL,
        arguments: [String],
        environment: [String: String],
        currentDirectory: URL? = nil,
        timeout: Duration? = nil,
        onLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> ProcessResult {
        try Task.checkCancellation()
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

        let stopper = ProcessStopper(process)

        return try await withTaskCancellationHandler {
            try process.run()
            stopper.didStart()

            let watchdog = timeout.map { limit in
                Task.detached {
                    try await Task.sleep(for: limit)
                    stopper.stop(reason: .timedOut)
                }
            }
            defer { watchdog?.cancel() }

            // Reading ends when the process exits (or is stopped) and closes its pipes.
            async let out = collect(outPipe.fileHandleForReading, onLine: onLine)
            async let err = collect(errPipe.fileHandleForReading, onLine: onLine)
            let (stdout, stderr) = try await (out, err)
            let status = await exit.wait()

            switch stopper.reason {
            case .cancelled: throw CancellationError()
            case .timedOut: throw ProcessError.timedOut(timeout ?? .zero)
            case nil: return ProcessResult(status: status, stdout: stdout, stderr: stderr)
            }
        } onCancel: {
            stopper.stop(reason: .cancelled)
        }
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

/// Stops a process on cancellation or timeout: SIGTERM first, then SIGKILL if
/// it is still running a few seconds later. Safe to call before the process starts.
private final class ProcessStopper: @unchecked Sendable {
    enum Reason { case cancelled, timedOut }

    private let lock = NSLock()
    private let process: Process
    private var started = false
    private var _reason: Reason?

    init(_ process: Process) { self.process = process }

    var reason: Reason? {
        lock.lock(); defer { lock.unlock() }
        return _reason
    }

    func didStart() {
        lock.lock()
        started = true
        let pending = _reason != nil
        lock.unlock()
        if pending { terminate() }
    }

    func stop(reason: Reason) {
        lock.lock()
        guard _reason == nil else { lock.unlock(); return }
        _reason = reason
        let canTerminate = started
        lock.unlock()
        if canTerminate { terminate() }
    }

    private func terminate() {
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        process.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [process] in
            if process.isRunning { kill(pid, SIGKILL) }
        }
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
