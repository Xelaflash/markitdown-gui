import Foundation
import Observation

enum EngineState: Equatable {
    case unknown
    case checking
    case missing
    case installing
    case ready(version: String)
    case failed(message: String)

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

/// Installs and checks the MarkItDown engine: a uv-managed Python plus the
/// `markitdown[all]` tool, all inside `Paths.engineRoot`.
@MainActor
@Observable
final class EngineManager {
    private(set) var state: EngineState = .unknown {
        didSet { if state.isReady != oldValue.isReady { onReadyChange?(state.isReady) } }
    }

    /// Full install log of the current/last install (capped).
    private(set) var log: [String] = []
    var lastLogLine: String? { log.last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) }

    /// Set by `RootView` from the Engine menu; shows the confirmation dialog.
    var isReinstallConfirmationPresented = false

    @ObservationIgnored var onReadyChange: ((Bool) -> Void)?

    private let expectedVersion = AppInfo.markitdownVersion
    private let pythonVersion = AppInfo.pythonVersion
    private var isWorking = false

    /// Check the engine and install it if it is missing or outdated.
    func bootstrap() async {
        guard !isWorking else { return }
        await check()
        if !state.isReady { await install() }
    }

    func check() async {
        state = .checking
        if let version = await installedVersion() {
            state = .ready(version: version)
        } else {
            state = .missing
        }
    }

    func install() async {
        guard !isWorking else { return }
        guard let uv = Paths.bundledUV else {
            state = .failed(message: "The bundled uv binary is missing. Rebuild the app with ./install.sh.")
            return
        }
        isWorking = true
        defer { isWorking = false }

        state = .installing
        log = []
        appendLog("Installing MarkItDown \(expectedVersion) with uv…")

        do {
            let fm = FileManager.default
            for dir in [Paths.engineRoot, Paths.pythonDir, Paths.pythonBinDir, Paths.toolsDir, Paths.binDir, Paths.cacheDir] {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }

            let result = try await ProcessRunner.run(
                uv,
                arguments: ["tool", "install", "--force", "--python", pythonVersion,
                            "markitdown[all]==\(expectedVersion)"],
                environment: uvEnvironment(),
                currentDirectory: Paths.engineRoot,
                onLine: { [weak self] line in
                    Task { @MainActor in self?.appendLog(line) }
                }
            )
            // Let queued log lines land before deciding the final state.
            await Task.yield()

            guard result.succeeded else {
                state = .failed(message: Self.installFailureMessage(from: result))
                return
            }

            // The download cache is not needed after install; free the disk space.
            _ = try? await ProcessRunner.run(uv, arguments: ["cache", "clean"], environment: uvEnvironment())

            guard let version = await installedVersion() else {
                state = .failed(message: "MarkItDown was installed but does not run. Try Reinstall Engine.")
                return
            }
            writeEngineInfo(version: version)
            appendLog("MarkItDown \(version) is ready.")
            state = .ready(version: version)
        } catch {
            state = .failed(message: "Could not run the installer: \(error.localizedDescription)")
        }
    }

    /// Delete the whole engine folder, then install from scratch.
    func reinstall() async {
        guard !isWorking else { return }
        state = .installing
        log = ["Removing the existing engine…"]
        do {
            if FileManager.default.fileExists(atPath: Paths.engineRoot.path) {
                try FileManager.default.removeItem(at: Paths.engineRoot)
            }
        } catch {
            state = .failed(message: "Could not remove the engine folder: \(error.localizedDescription)")
            return
        }
        await install()
    }

    var logText: String { log.joined(separator: "\n") }

    // MARK: - Private

    private func appendLog(_ line: String) {
        log.append(line)
        if log.count > 500 { log.removeFirst(log.count - 500) }
    }

    /// Runs `markitdown --version` and returns the version if it matches the pinned one.
    private func installedVersion() async -> String? {
        guard FileManager.default.isExecutableFile(atPath: Paths.markitdown.path) else { return nil }
        guard let result = try? await ProcessRunner.run(
            Paths.markitdown, arguments: ["--version"], environment: ProcessRunner.baseEnvironment()
        ), result.succeeded else { return nil }
        // Output looks like "markitdown 0.1.9".
        let output = (result.stdout + " " + result.stderr)
        let tokens = output.split(whereSeparator: { $0.isWhitespace })
        return tokens.contains(Substring(expectedVersion)) ? expectedVersion : nil
    }

    private func uvEnvironment() -> [String: String] {
        var env = ProcessRunner.baseEnvironment()
        env["UV_PYTHON_INSTALL_DIR"] = Paths.pythonDir.path
        env["UV_PYTHON_BIN_DIR"] = Paths.pythonBinDir.path
        env["UV_PYTHON_INSTALL_BIN"] = "0"
        env["UV_TOOL_DIR"] = Paths.toolsDir.path
        env["UV_TOOL_BIN_DIR"] = Paths.binDir.path
        env["UV_CACHE_DIR"] = Paths.cacheDir.path
        env["UV_MANAGED_PYTHON"] = "1"   // only uv-managed Python, never the system one
        env["UV_NO_CONFIG"] = "1"        // ignore any uv.toml / pyproject.toml
        env["UV_SYSTEM_CERTS"] = "1"     // trust the macOS keychain (corporate proxies)
        env["UV_NO_PROGRESS"] = "1"
        return env
    }

    private func writeEngineInfo(version: String) {
        let info: [String: String] = [
            "markitdownVersion": version,
            "pythonVersion": pythonVersion,
            "installedAt": ISO8601DateFormatter().string(from: Date()),
        ]
        if let data = try? JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: Paths.engineInfo, options: .atomic)
        }
    }

    private static func installFailureMessage(from result: ProcessResult) -> String {
        let all = (result.stderr + "\n" + result.stdout).lowercased()
        let networkHints = ["dns", "network", "connect", "timed out", "timeout", "offline",
                            "failed to fetch", "failed to download", "could not resolve", "tls"]
        if networkHints.contains(where: all.contains) {
            return "Could not download MarkItDown. Check your internet connection, then click Retry."
        }
        let tail = OutputTrimmer.lastLines(result.stderr.isEmpty ? result.stdout : result.stderr, count: 2)
        return tail.isEmpty ? "The install failed (exit code \(result.status))." : tail
    }
}
