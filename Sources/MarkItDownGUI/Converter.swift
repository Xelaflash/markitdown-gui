import Foundation

enum ConversionError: LocalizedError, Equatable {
    case isFolder
    case engineMissing
    case failed(String)
    case emptyOutput
    case timedOut(minutes: Int)

    var errorDescription: String? {
        switch self {
        case .timedOut(let minutes): "Stopped after \(minutes) minutes. The file may be too large or malformed."
        case .isFolder: "Folders can't be converted. Drop the files inside it instead."
        case .engineMissing: "The MarkItDown engine is not installed."
        case .failed(let message): message
        case .emptyOutput: "MarkItDown found no text to convert in this file."
        }
    }
}

/// Runs the `markitdown` CLI for one file and places the result in the output folder.
enum Converter {
    /// A single conversion is stopped after this long, so a malformed or huge
    /// file can't hang the queue forever.
    static let timeoutMinutes = 5

    /// Converts `input` and returns the URL of the new `.md` file.
    ///
    /// MarkItDown writes to a temporary file first; it is moved into place only
    /// when the conversion succeeded and produced text, so a failed conversion
    /// never leaves an empty or partial `.md` behind, and nothing is overwritten.
    static func convert(_ input: URL, into outputDirectory: URL = Paths.outputDirectory) async throws -> URL {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: input.path, isDirectory: &isDirectory), isDirectory.boolValue,
           !isPackage(input) {
            throw ConversionError.isFolder
        }
        guard FileManager.default.isExecutableFile(atPath: Paths.markitdown.path) else {
            throw ConversionError.engineMissing
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "markitdown-gui-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let tempOutput = tempDir.appending(path: "output.md")

        let result: ProcessResult
        do {
            result = try await ProcessRunner.run(
                Paths.markitdown,
                arguments: [input.path, "-o", tempOutput.path],
                environment: ProcessRunner.baseEnvironment(),
                currentDirectory: tempDir,
                timeout: .seconds(timeoutMinutes * 60)
            )
        } catch ProcessError.timedOut {
            throw ConversionError.timedOut(minutes: timeoutMinutes)
        }
        try Task.checkCancellation()

        guard result.succeeded else {
            let message = OutputTrimmer.errorSummary(result.stderr)
            throw ConversionError.failed(message.isEmpty ? "MarkItDown failed (exit code \(result.status))." : message)
        }

        let size = (try? FileManager.default.attributesOfItem(atPath: tempOutput.path)[.size] as? Int) ?? 0
        let text = (try? String(contentsOf: tempOutput, encoding: .utf8)) ?? ""
        guard size > 0, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConversionError.emptyOutput
        }

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        return try moveToUniqueDestination(tempOutput, baseName: baseName(for: input), in: outputDirectory)
    }

    /// `report.pdf` → `report`
    static func baseName(for input: URL) -> String {
        let name = input.deletingPathExtension().lastPathComponent
        return name.isEmpty ? input.lastPathComponent : name
    }

    /// `name.md`, or `name 2.md`, `name 3.md`, … if taken.
    static func uniqueOutputURL(baseName: String, in directory: URL, fileExists: (URL) -> Bool) -> URL {
        var candidate = directory.appending(path: "\(baseName).md")
        var counter = 2
        while fileExists(candidate) {
            candidate = directory.appending(path: "\(baseName) \(counter).md")
            counter += 1
        }
        return candidate
    }

    /// Moves without ever overwriting: if another file grabs the name between the
    /// check and the move, try the next number.
    private static func moveToUniqueDestination(_ source: URL, baseName: String, in directory: URL) throws -> URL {
        let fm = FileManager.default
        for _ in 0..<1000 {
            let destination = uniqueOutputURL(baseName: baseName, in: directory) { fm.fileExists(atPath: $0.path) }
            do {
                try fm.moveItem(at: source, to: destination)
                return destination
            } catch CocoaError.fileWriteFileExists {
                continue
            }
        }
        throw ConversionError.failed("Could not find a free file name on the Desktop.")
    }

    /// Packages such as `.pages` or `.key` look like folders but are documents.
    private static func isPackage(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
    }
}

/// Turns raw process output into a short, readable message.
enum OutputTrimmer {
    /// The last `count` non-empty lines.
    static func lastLines(_ text: String, count: Int) -> String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .suffix(count)
            .joined(separator: "\n")
    }

    /// For a Python traceback, keep the final exception (without the module path)
    /// and what follows it; otherwise the last 3 lines.
    static func errorSummary(_ stderr: String) -> String {
        let lines = stderr.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let exceptionPattern = /^([A-Za-z_][\w.]*\.)?([A-Za-z_]\w*(Exception|Error)): ?(.*)$/
        if let index = lines.lastIndex(where: { $0.wholeMatch(of: exceptionPattern) != nil }),
           let match = lines[index].wholeMatch(of: exceptionPattern) {
            var summary: [String] = []
            let head = String(match.4)
            summary.append(head.isEmpty ? String(match.2) : head)
            summary.append(contentsOf: lines[(index + 1)...])
            return summary.prefix(3).joined(separator: "\n")
        }
        return lines.suffix(3).joined(separator: "\n")
    }
}
