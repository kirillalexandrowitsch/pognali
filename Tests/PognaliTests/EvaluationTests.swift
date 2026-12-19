import AppKit
import ChessCore
@testable import Pognali
import XCTest

final class EvaluationTests: XCTestCase {
    func testEvaluationAlwaysUsesWhitePerspective() {
        let white = PositionEvaluation(.centipawns(42), turn: .white)
        XCTAssertEqual(white, PositionEvaluation(.centipawns(-42), turn: .black))
        XCTAssertEqual(white.title, "White slightly better")
        XCTAssertGreaterThan(white.whiteShare, 0.5)
        let black = PositionEvaluation(.centipawns(136), turn: .black)
        XCTAssertEqual(black.title, "Black better")
        XCTAssertLessThan(black.whiteShare, 0.5)
        XCTAssertEqual(PositionEvaluation(.centipawns(0), turn: .black).whiteShare, 0.5)
        XCTAssertEqual(PositionEvaluation(.mate(3), turn: .black).whiteShare, 0)
        XCTAssertEqual(PositionEvaluation(.mate(-3), turn: .black).title, "White mates in 3")
    }

    @MainActor
    func testEvaluationStaysVisibleBetweenHints() throws {
        _ = NSApplication.shared
        let model = PanelModel()
        let original = model.showEvaluation
        defer { model.showEvaluation = original }
        model.showEvaluation = true
        model.analysisEnabled = true
        model.canAnalyze = true
        let panel = PanelView(model: model)
        let height = panel.contentHeight
        XCTAssertEqual(height, panel.collapsedHeight)
        model.evaluation = PositionEvaluation(.centipawns(42), turn: .white)
        model.evaluationPending = false
        panel.update()
        let stack = try XCTUnwrap(panel.subviews.first as? NSStackView)
        let evaluation = try XCTUnwrap(stack.arrangedSubviews.compactMap { $0 as? EvaluationView }.first)
        XCTAssertTrue(evaluation.accessibilityLabel()?.contains("White slightly better") == true)
        model.hint = DisplayedHint(move: "g1 → f3", continuation: "")
        panel.update()
        XCTAssertEqual(panel.contentHeight, height)
        model.evaluationPending = true
        panel.update()
        XCTAssertTrue(evaluation.accessibilityLabel()?.contains("Last evaluation") == true)
        model.hint = nil
        model.canAnalyze = false
        panel.update()
        XCTAssertEqual(panel.contentHeight, height)
        XCTAssertTrue(evaluation.accessibilityLabel()?.contains("Last evaluation") == true)
        model.showEvaluation = false
        panel.update()
        XCTAssertEqual(panel.contentHeight, height - EvaluationView.height)
    }
}
