import Foundation
import Testing
@testable import MarkItDownGUI

@Suite struct ConverterTests {
    let desktop = URL(filePath: "/tmp/Desktop", directoryHint: .isDirectory)

    @Test func baseNameDropsExtension() {
        #expect(Converter.baseName(for: URL(filePath: "/a/report.final.pdf")) == "report.final")
        #expect(Converter.baseName(for: URL(filePath: "/a/README")) == "README")
    }

    @Test func outputNameIsPlainWhenFree() {
        let url = Converter.uniqueOutputURL(baseName: "report", in: desktop) { _ in false }
        #expect(url.lastPathComponent == "report.md")
    }

    @Test func outputNameNeverOverwrites() {
        let taken: Set<String> = ["report.md", "report 2.md"]
        let url = Converter.uniqueOutputURL(baseName: "report", in: desktop) { taken.contains($0.lastPathComponent) }
        #expect(url.lastPathComponent == "report 3.md")
    }

    @Test func errorSummaryKeepsFinalException() {
        let stderr = """
        Traceback (most recent call last):
          File "x.py", line 1, in <module>
        markitdown._exceptions.FileConversionException: File conversion failed after 1 attempts:
         - PdfConverter threw PDFSyntaxError with message: No /Root object! - Is this really a PDF?

        """
        #expect(OutputTrimmer.errorSummary(stderr) == """
        File conversion failed after 1 attempts:
        - PdfConverter threw PDFSyntaxError with message: No /Root object! - Is this really a PDF?
        """)
    }

    @Test func errorSummaryFallsBackToLastLines() {
        #expect(OutputTrimmer.errorSummary("a\nb\n\nc\nd\n") == "b\nc\nd")
    }
}
