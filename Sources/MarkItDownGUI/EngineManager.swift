import CryptoKit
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

/// Installs and checks the MarkItDown engine: a uv-managed Python plus a virtual
/// environment with MarkItDown and its hash-locked dependencies, all inside
/// `Paths.engineRoot`.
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

    /// Ready only if MarkItDown runs, has the pinned version, and was installed
    /// from the lock file bundled with this build of the app.
    func check() async {
        state = .checking
        if installedLockMatches(), let version = await installedVersion() {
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

        guard let lockFile = Paths.bundledLockFile else {
            state = .failed(message: "The bundled requirements.lock is missing. Rebuild the app with ./install.sh.")
            return
        }

        do {
            let fm = FileManager.default
            for dir in [Paths.engineRoot, Paths.pythonDir, Paths.pythonBinDir, Paths.cacheDir] {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            // Folders left by earlier versions of the app, which used `uv tool install`.
            for legacy in Paths.legacyDirs where fm.fileExists(atPath: legacy.path) {
                try? fm.removeItem(at: legacy)
            }

            let logLine: @Sendable (String) -> Void = { [weak self] line in
                Task { @MainActor in self?.appendLog(line) }
            }

            // 1. A fresh virtual environment on a uv-managed Python.
            let venv = try await ProcessRunner.run(
                uv,
                arguments: ["venv", "--clear", "--python", pythonVersion, Paths.venvDir.path],
                environment: uvEnvironment(),
                currentDirectory: Paths.engineRoot,
                onLine: logLine
            )
            guard venv.succeeded else {
                await Task.yield()
                state = .failed(message: Self.installFailureMessage(from: venv))
                return
            }

            // 2. Exactly the packages in the lock file, each verified against its
            //    SHA-256 hash, from pre-built wheels only (no code runs at install time).
            let result = try await ProcessRunner.run(
                uv,
                arguments: ["pip", "install",
                            "--python", Paths.venvDir.appending(path: "bin/python").path,
                            "--require-hashes", "--no-deps", "--no-build", "--strict",
                            "-r", lockFile.path],
                environment: uvEnvironment(),
                currentDirectory: Paths.engineRoot,
                onLine: logLine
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
            Paths.markitdown, arguments: ["--version"], environment: ProcessRunner.baseEnvironment(),
            timeout: .seconds(60)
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
        env["UV_CACHE_DIR"] = Paths.cacheDir.path
        env["UV_MANAGED_PYTHON"] = "1"   // only uv-managed Python, never the system one
        env["UV_NO_CONFIG"] = "1"        // ignore any uv.toml / pyproject.toml
        env["UV_SYSTEM_CERTS"] = "1"     // trust the macOS keychain (corporate proxies)
        env["UV_NO_PROGRESS"] = "1"
        return env
    }

    private func writeEngineInfo(version: String) {
        var info: [String: String] = [
            "markitdownVersion": version,
            "pythonVersion": pythonVersion,
            "installedAt": ISO8601DateFormatter().string(from: Date()),
        ]
        if let lockHash = Self.bundledLockHash() { info["lockSHA256"] = lockHash }
        if let data = try? JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: Paths.engineInfo, options: .atomic)
        }
    }

    /// Compares the lock file hash recorded at install time with this app's lock file.
    private func installedLockMatches() -> Bool {
        guard let expected = Self.bundledLockHash(),
              let data = try? Data(contentsOf: Paths.engineInfo),
              let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let recorded = info["lockSHA256"] as? String else { return false }
        return recorded == expected
    }

    private static func bundledLockHash() -> String? {
        guard let url = Paths.bundledLockFile, let data = try? Data(contentsOf: url) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func installFailureMessage(from result: ProcessResult) -> String {
        let all = (result.stderr + "\n" + result.stdout).lowercased()
        if all.contains("hash mismatch") {
            return "A downloaded package did not match its expected checksum, so the install was stopped. Try again later; if it keeps happening, report it."
        }
        let networkHints = ["dns", "network", "connect", "timed out", "timeout", "offline",
                            "failed to fetch", "failed to download", "could not resolve", "tls"]
        if networkHints.contains(where: all.contains) {
            return "Could not download MarkItDown. Check your internet connection, then click Retry."
        }
        let tail = OutputTrimmer.lastLines(result.stderr.isEmpty ? result.stdout : result.stderr, count: 2)
        return tail.isEmpty ? "The install failed (exit code \(result.status))." : tail
    }
}
