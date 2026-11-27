import Foundation

/// Every location the app reads from or writes to.
///
/// The app never relies on the user's `PATH`: apps launched from Finder do not
/// inherit the shell environment, so every executable is addressed by full path.
enum Paths {
    /// `~/Library/Application Support/markitdown-gui/`
    static let engineRoot: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appending(path: "markitdown-gui", directoryHint: .isDirectory)

    static let pythonDir = engineRoot.appending(path: "python", directoryHint: .isDirectory)
    static let pythonBinDir = engineRoot.appending(path: "python-bin", directoryHint: .isDirectory)
    static let toolsDir = engineRoot.appending(path: "tools", directoryHint: .isDirectory)
    static let binDir = engineRoot.appending(path: "bin", directoryHint: .isDirectory)
    static let cacheDir = engineRoot.appending(path: "cache", directoryHint: .isDirectory)
    static let engineInfo = engineRoot.appending(path: "engine.json")

    /// The `markitdown` CLI installed by uv.
    static let markitdown = binDir.appending(path: "markitdown")

    /// The `uv` binary copied into the app bundle at build time.
    static var bundledUV: URL? {
        guard let url = Bundle.main.resourceURL?.appending(path: "uv"),
              FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        return url
    }

    /// Where converted Markdown files are written.
    static var outputDirectory: URL {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }
}

/// Versions baked into Info.plist by `scripts/build-app.sh` from `versions.env`.
enum AppInfo {
    static var markitdownVersion: String { string("MarkItDownVersion") ?? "0.1.9" }
    static var pythonVersion: String { string("MarkItDownPythonVersion") ?? "3.12" }

    private static func string(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty, !value.hasPrefix("__") else { return nil }
        return value
    }
}
