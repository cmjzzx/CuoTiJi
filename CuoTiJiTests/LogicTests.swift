import XCTest
@testable import CuoTiJi

/// 纯逻辑测试：验算器、JSON 解析、分类解析。不需要网络和 API Key。
final class AnswerVerifierTests: XCTestCase {
    func testEvaluateBasics() throws {
        XCTAssertEqual(try ExpressionEvaluator.evaluate("178*7"), try Rational(1246))
        XCTAssertEqual(try ExpressionEvaluator.evaluate("178×7+178"), try Rational(1424))
        XCTAssertEqual(try ExpressionEvaluator.evaluate("（420-60）÷6"), try Rational(60))
        XCTAssertEqual(try ExpressionEvaluator.evaluate("0.1+0.2"), try Rational(3, 10))
        XCTAssertEqual(try ExpressionEvaluator.evaluate("1/5+2/5"), try Rational(3, 5))
        XCTAssertEqual(try ExpressionEvaluator.evaluate("2*(3+4)*5"), try Rational(70))
    }

    func testEvaluateRejectsJunk() {
        XCTAssertThrowsError(try ExpressionEvaluator.evaluate("178棵*7"))
        XCTAssertThrowsError(try ExpressionEvaluator.evaluate("1+"))
        XCTAssertThrowsError(try ExpressionEvaluator.evaluate("5/0"))
        XCTAssertThrowsError(try ExpressionEvaluator.evaluate("(1+2"))
    }

    func testCheck() {
        XCTAssertEqual(AnswerVerifier.check(expression: "156*6", value: "936"), .verified)
        XCTAssertEqual(AnswerVerifier.check(expression: "156*6", value: "938"), .mismatch)
        XCTAssertEqual(AnswerVerifier.check(expression: nil, value: "东北方向"), .notNumeric)
        XCTAssertEqual(AnswerVerifier.check(expression: "3/5", value: "0.6"), .verified)
    }

    func testNumericValue() {
        XCTAssertEqual(AnswerVerifier.numericValue("1424棵"), try? Rational(1424))
        XCTAssertEqual(AnswerVerifier.numericValue("2.5元"), try? Rational(5, 2))
        XCTAssertNil(AnswerVerifier.numericValue("2时15分"))
        XCTAssertNil(AnswerVerifier.numericValue("东北"))
    }

    func testAnswersMatch() {
        XCTAssertTrue(AnswerVerifier.answersMatch("936本", valueA: "936", "答：一共936本。", valueB: "936"))
        XCTAssertFalse(AnswerVerifier.answersMatch("2时15分", valueA: nil, "2时30分", valueB: nil))
        XCTAssertTrue(AnswerVerifier.answersMatch("东北方向", valueA: nil, "东北方向。", valueB: nil))
    }
}

final class ParsingTests: XCTestCase {
    func testExtractFencedJSON() throws {
        let raw = """
        好的，结果如下：
        ```json
        {"results":[{"index":1,"is_wrong":true,"divergence":"第1步","category":"计算","subtype":"进位退位","reason":"漏进位","knowledge_points":["万以内加减法"],"confidence":"高"}]}
        ```
        """
        let r = try JSONExtraction.decode(DiagnosisResponse.self, from: raw)
        XCTAssertEqual(r.results.first?.subtype, "进位退位")
        XCTAssertEqual(ErrorCategory.parse(r.results.first?.category), .calculation)
    }

    func testTranscriptionNulls() throws {
        let raw = #"{"questions":[{"index":1,"question_text":"3/5 ○ 2/5","question_kind":"填空题","has_figure":false,"child_work":"","child_answer":"<","has_process":false,"question_bbox":[10,20,980,100],"stem_bbox":null}]}"#
        let r = try JSONExtraction.decode(TranscriptionResponse.self, from: raw)
        XCTAssertEqual(r.questions.first?.hasProcess, false)
        XCTAssertNil(r.questions.first?.stemBBox)
    }

    func testTaxonomyParsing() {
        XCTAssertEqual(ErrorSubtype.parse("看错数字")?.category, .reading)
        XCTAssertEqual(KnowledgePoint.parse("周长"), .perimeter)
        XCTAssertEqual(KnowledgePoint.parse("归一问题"), .problemSolving)
        XCTAssertNil(KnowledgePoint.parse("方程"))
        XCTAssertEqual(KnowledgePoint.parse("长方形的面积"), .area)
        XCTAssertEqual(KnowledgePoint.parse("解决问题"), .problemSolving)
        XCTAssertEqual(Confidence.parse("中等"), .medium)
    }
}
