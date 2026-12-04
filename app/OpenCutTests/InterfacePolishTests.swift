import Foundation
import Testing
import UIKit
@testable import OpenCut

@Suite("Interface polish")
struct InterfacePolishTests {
    private func bundle(_ language: String) throws -> Bundle {
        let app = Bundle(for: EditorModel.self)
        let path = try #require(app.path(forResource: language, ofType: "lproj"), "\(language).lproj missing")
        return try #require(Bundle(path: path))
    }

    /// Every title passed to a `ToolButton` in the tool bar source.
    private func toolTitles() throws -> [String] {
        let tests = URL(fileURLWithPath: #filePath)
        let source = tests.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("OpenCut/UI/EditorToolbar.swift")
        let text = try String(contentsOf: source, encoding: .utf8)
        let regex = try NSRegularExpression(pattern: #"ToolButton\(title: "([^"]+)""#)
        let range = NSRange(text.startIndex..., in: text)
        let titles = regex.matches(in: text, range: range).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
        return Array(Set(titles)).sorted()
    }

    private func width(_ text: String) -> Double {
        let font = UIFont.systemFont(ofSize: ToolTitle.labelFontSize, weight: .medium)
        return Double((text as NSString).size(withAttributes: [.font: font]).width)
    }

    @Test func everyToolTitleFitsItsTileInBothLanguages() throws {
        let titles = try toolTitles()
        #expect(titles.count > 40, "the scan should find the whole tool bar")
        for language in ["en", "pt-BR"] {
            let strings = try bundle(language)
            for title in titles {
                let label = strings.localizedString(forKey: ToolTitle.labelKey(for: title), value: nil, table: nil)
                #expect(width(label) <= ToolTitle.maximumLabelWidth,
                        "\(language): \"\(label)\" for \(title) is \(Int(width(label))) pt wide, over \(Int(ToolTitle.maximumLabelWidth))")
            }
        }
    }

    @Test func longToolsKeepTheirFullNameForAccessibility() throws {
        let english = try bundle("en")
        #expect(english.localizedString(forKey: ToolTitle.labelKey(for: "Cortar início"), value: nil, table: nil) == "Trim start")
        #expect(english.localizedString(forKey: "Cortar início", value: nil, table: nil) == "Trim start to playhead")
        #expect(ToolTitle.labelKey(for: "Dividir") == "Dividir")
    }

    @Test func fadeHandleSitsAtTheWedgeEndButClearOfTheTrimHandle() {
        // A long fade: the handle is at the wedge end.
        #expect(TimelineLayout.fadeHandleOffset(fade: 2, pps: 60, blockWidth: 600) == 120)
        // No fade or a short one: held 30 pt in, past the trim handle's touch area (15 pt inside the block).
        #expect(TimelineLayout.fadeHandleOffset(fade: 0, pps: 60, blockWidth: 600) == 30)
        #expect(TimelineLayout.fadeHandleOffset(fade: 0.2, pps: 60, blockWidth: 600) == 30)
        // Never past the middle of the block.
        #expect(TimelineLayout.fadeHandleOffset(fade: 5, pps: 60, blockWidth: 400) == 200)
        // Narrow blocks keep the minimum.
        #expect(TimelineLayout.fadeHandleOffset(fade: 5, pps: 60, blockWidth: 40) == 30)
    }
}
