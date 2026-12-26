import Foundation

/// 错误类型主分类。rawValue 就是提示词里要求模型输出的中文名称，修改时要同步改 Prompts.swift。
enum ErrorCategory: String, CaseIterable, Codable, Identifiable, Hashable {
    case reading = "审题错误"
    case understanding = "理解错误"
    case calculation = "计算错误"
    case unit = "单位错误"
    case expression = "表达错误"
    case pending = "待确认"

    var id: String { rawValue }

    var subtypes: [ErrorSubtype] {
        ErrorSubtype.allCases.filter { $0.category == self }
    }

    /// 只看最终答案就能判断的类型（没有作答过程时也允许归入）
    var detectableWithoutProcess: Bool {
        self == .unit || self == .expression
    }

    /// 宽松解析模型输出：先精确匹配，再按前两个字匹配（如「计算」→ 计算错误）
    static func parse(_ text: String?) -> ErrorCategory? {
        guard let s = text?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        if let exact = ErrorCategory(rawValue: s) { return exact }
        return allCases.first { s.hasPrefix(String($0.rawValue.prefix(2))) }
    }
}

/// 细分小类
enum ErrorSubtype: String, CaseIterable, Codable, Identifiable, Hashable {
    // 审题错误
    case misreadNumber = "看错数字"
    case miscopyNumber = "抄错数字"
    case missedCondition = "漏看条件"
    // 理解错误
    case conceptUnclear = "概念不清"
    case positionRelation = "位置关系"
    case estimationLogic = "估算逻辑"
    // 计算错误
    case carryBorrow = "进位退位"
    case multiplicationTable = "乘法口诀"
    case verticalForm = "竖式错误"
    // 单位错误
    case missedConversion = "漏换算"
    case wrongUnit = "单位写错"
    // 表达错误
    case conclusionReversed = "结论写反"
    case incompleteAnswer = "答句不完整"

    var id: String { rawValue }

    var category: ErrorCategory {
        switch self {
        case .misreadNumber, .miscopyNumber, .missedCondition: return .reading
        case .conceptUnclear, .positionRelation, .estimationLogic: return .understanding
        case .carryBorrow, .multiplicationTable, .verticalForm: return .calculation
        case .missedConversion, .wrongUnit: return .unit
        case .conclusionReversed, .incompleteAnswer: return .expression
        }
    }

    static func parse(_ text: String?) -> ErrorSubtype? {
        guard let s = text?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        if let exact = ErrorSubtype(rawValue: s) { return exact }
        return allCases.first { s.contains($0.rawValue) || $0.rawValue.contains(s) }
    }
}

enum Confidence: String, CaseIterable, Codable, Identifiable {
    case high = "高"
    case medium = "中"
    case low = "低"

    var id: String { rawValue }

    static func parse(_ text: String?) -> Confidence {
        guard let s = text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return .low }
        if s.hasPrefix("高") || s.lowercased() == "high" { return .high }
        if s.hasPrefix("中") || s.lowercased() == "medium" { return .medium }
        return .low
    }
}

/// 三年级数学（人教版）知识点
enum KnowledgePoint: String, CaseIterable, Codable, Identifiable, Hashable {
    case addSubWithin10000 = "万以内加减法"
    case multiDigitTimesOne = "多位数乘一位数"
    case twoDigitTimesTwo = "两位数乘两位数"
    case divisionByOneDigit = "除数是一位数的除法"
    case times = "倍的认识"
    case fractions = "分数的初步认识"
    case decimals = "小数的初步认识"
    case perimeter = "长方形和正方形（周长）"
    case area = "面积"
    case position = "位置与方向"
    case time = "时分秒"
    case measurement = "测量"
    case calendar = "年月日"
    case problemSolving = "解决问题（归一/归总/搭配）"

    var id: String { rawValue }

    /// 去掉括号说明的核心名称，用于宽松匹配
    private var core: String {
        String(rawValue.split(separator: "（").first ?? Substring(rawValue))
    }

    static func parse(_ text: String) -> KnowledgePoint? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if let exact = KnowledgePoint(rawValue: s) { return exact }
        // 常见别称，按顺序匹配（"长方形的面积"应归面积，所以面积排在周长前面）
        let aliases: [(String, KnowledgePoint)] = [
            ("归一", .problemSolving), ("归总", .problemSolving), ("搭配", .problemSolving),
            ("面积", .area), ("周长", .perimeter), ("长方形", .perimeter), ("正方形", .perimeter),
            ("分数", .fractions), ("小数", .decimals), ("方向", .position), ("时间", .time),
        ]
        if let hit = aliases.first(where: { s.contains($0.0) }) { return hit.1 }
        return allCases.first { s.contains($0.core) || $0.core.contains(s) }
    }

    static func parseList(_ list: [String]) -> [KnowledgePoint] {
        var result: [KnowledgePoint] = []
        for item in list {
            if let kp = parse(item), !result.contains(kp) { result.append(kp) }
        }
        return result
    }
}

/// 题型。决定试卷上留多大的答题空白。
enum QuestionKind {
    static let all = ["计算题", "填空题", "选择题", "判断题", "应用题", "操作题"]
}
