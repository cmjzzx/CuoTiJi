import Foundation

// 模型返回的 JSON 结构。字段名与 Prompts.swift 中约定的 JSON 键一一对应。
// 只依赖 Foundation，可以在单元测试里直接喂样例 JSON 验证解析。

// MARK: 第 0 步：读图转写（只转写，不判断）

struct TranscriptionResponse: Codable {
    var questions: [TranscribedQuestion]
}

struct TranscribedQuestion: Codable, Hashable {
    var index: Int
    var questionText: String
    var questionKind: String?
    var hasFigure: Bool?
    var childWork: String?
    var childAnswer: String?
    var hasProcess: Bool?
    /// 题目+作答整体区域，[x, y, w, h]，0~1000 归一化坐标
    var questionBBox: [Double]?
    /// 只含题干和配图（不含作答）的区域
    var stemBBox: [Double]?

    enum CodingKeys: String, CodingKey {
        case index
        case questionText = "question_text"
        case questionKind = "question_kind"
        case hasFigure = "has_figure"
        case childWork = "child_work"
        case childAnswer = "child_answer"
        case hasProcess = "has_process"
        case questionBBox = "question_bbox"
        case stemBBox = "stem_bbox"
    }
}

// MARK: 第 1 步：独立解题（看不到孩子作答）

struct SolutionResponse: Codable {
    var solutions: [Solution]
}

struct Solution: Codable, Hashable {
    var index: Int
    var steps: [String]
    var answer: String
    /// 纯数值答案（如 "1424"、"3/5"、"2.5"），非数值题为 null
    var answerValue: String?
    /// 只含数字和 + - * / ( ) 的算式，程序据此验算
    var answerExpression: String?

    enum CodingKeys: String, CodingKey {
        case index, steps, answer
        case answerValue = "answer_value"
        case answerExpression = "answer_expression"
    }
}

// MARK: 第 2、3 步：对齐找分叉点 + 归因

struct DiagnosisResponse: Codable {
    var results: [Diagnosis]
}

struct Diagnosis: Codable, Hashable {
    var index: Int
    var isWrong: Bool
    var divergence: String?
    var category: String?
    var subtype: String?
    var reason: String?
    var knowledgePoints: [String]?
    var confidence: String?

    enum CodingKeys: String, CodingKey {
        case index
        case isWrong = "is_wrong"
        case divergence, category, subtype, reason
        case knowledgePoints = "knowledge_points"
        case confidence
    }
}

// MARK: 变式题

struct VariantResponse: Codable {
    var variants: [Variant]
}

struct Variant: Codable, Hashable {
    var index: Int
    /// 原题无法脱离配图改编时为 false，组卷时退回原题
    var selfContained: Bool?
    var questionText: String
    var questionKind: String?
    var steps: [String]
    var answer: String
    var answerValue: String?
    var answerExpression: String?

    enum CodingKeys: String, CodingKey {
        case index
        case selfContained = "self_contained"
        case questionText = "question_text"
        case questionKind = "question_kind"
        case steps, answer
        case answerValue = "answer_value"
        case answerExpression = "answer_expression"
    }
}

// MARK: JSON 提取

enum JSONExtraction {
    enum Failure: LocalizedError {
        case noJSON(String)
        var errorDescription: String? {
            switch self {
            case .noJSON(let raw): return "模型没有返回合法 JSON：\(raw.prefix(200))"
            }
        }
    }

    /// 模型有时会包一层 ```json ``` 或在前后加解释文字，这里截取最外层 {...}
    static func extractObject(from raw: String) throws -> Data {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            text = text.replacingOccurrences(of: "```json", with: "")
                .replacingOccurrences(of: "```", with: "")
        }
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else {
            throw Failure.noJSON(raw)
        }
        return Data(text[start...end].utf8)
    }

    static func decode<T: Decodable>(_ type: T.Type, from raw: String) throws -> T {
        let data = try extractObject(from: raw)
        return try JSONDecoder().decode(T.self, from: data)
    }
}
