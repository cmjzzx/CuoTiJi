import Foundation
import SwiftData

/// 一道错题。枚举一律以字符串存储，避免 SwiftData 在 iOS 17 上对枚举谓词的兼容问题。
@Model
final class Mistake {
    @Attribute(.unique) var id: UUID
    var createdAt: Date

    // 题目内容
    var questionText: String
    var questionKind: String            // 计算题 / 填空题 / 应用题 …
    var childWork: String               // 孩子作答过程的逐字转写
    var childAnswer: String
    var hasFigure: Bool

    // 正确解法（第 1 步：独立解题得到）
    var solutionSteps: [String]
    var correctAnswer: String
    var answerExpression: String?       // 可用程序验算的算式，如 "178*7"
    var answerVerified: Bool            // 程序验算是否通过

    // 归因（第 2、3 步）
    var divergence: String              // 第一个分叉点描述
    var categoryRaw: String
    var subtypeRaw: String?
    var reason: String                  // 错因一句话
    var knowledgePointsRaw: [String]
    var confidenceRaw: String

    // AI 原始判断（家长修改后仍保留，用于对比优化）
    var aiCategoryRaw: String
    var aiSubtypeRaw: String?

    // 图片（App 沙盒内的相对文件名）
    var pageImageFile: String           // 整页原图
    var questionImageFile: String?      // 题目+作答区域裁剪图（详情页展示）
    var figureImageFile: String?        // 只含题干/配图、去掉作答区域（印到试卷上）

    // 掌握状态
    var isMastered: Bool
    var masteredAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \CategoryEdit.mistake)
    var edits: [CategoryEdit] = []

    init(id: UUID = UUID(),
         createdAt: Date = .now,
         questionText: String,
         questionKind: String,
         childWork: String,
         childAnswer: String,
         hasFigure: Bool,
         solutionSteps: [String],
         correctAnswer: String,
         answerExpression: String?,
         answerVerified: Bool,
         divergence: String,
         category: ErrorCategory,
         subtype: ErrorSubtype?,
         reason: String,
         knowledgePoints: [KnowledgePoint],
         confidence: Confidence,
         aiCategory: ErrorCategory,
         aiSubtype: ErrorSubtype?,
         pageImageFile: String,
         questionImageFile: String?,
         figureImageFile: String?) {
        self.id = id
        self.createdAt = createdAt
        self.questionText = questionText
        self.questionKind = questionKind
        self.childWork = childWork
        self.childAnswer = childAnswer
        self.hasFigure = hasFigure
        self.solutionSteps = solutionSteps
        self.correctAnswer = correctAnswer
        self.answerExpression = answerExpression
        self.answerVerified = answerVerified
        self.divergence = divergence
        self.categoryRaw = category.rawValue
        self.subtypeRaw = subtype?.rawValue
        self.reason = reason
        self.knowledgePointsRaw = knowledgePoints.map(\.rawValue)
        self.confidenceRaw = confidence.rawValue
        self.aiCategoryRaw = aiCategory.rawValue
        self.aiSubtypeRaw = aiSubtype?.rawValue
        self.pageImageFile = pageImageFile
        self.questionImageFile = questionImageFile
        self.figureImageFile = figureImageFile
        self.isMastered = false
        self.masteredAt = nil
    }

    var category: ErrorCategory { ErrorCategory(rawValue: categoryRaw) ?? .pending }
    var subtype: ErrorSubtype? { subtypeRaw.flatMap(ErrorSubtype.init(rawValue:)) }
    var confidence: Confidence { Confidence(rawValue: confidenceRaw) ?? .low }
    var knowledgePoints: [KnowledgePoint] { knowledgePointsRaw.compactMap(KnowledgePoint.init(rawValue:)) }

    func setMastered(_ mastered: Bool) {
        isMastered = mastered
        masteredAt = mastered ? .now : nil
    }
}

/// 家长修改分类的记录。留着做后续提示词调优的数据。
@Model
final class CategoryEdit {
    var id: UUID
    var editedAt: Date
    var fromCategoryRaw: String
    var fromSubtypeRaw: String?
    var toCategoryRaw: String
    var toSubtypeRaw: String?
    var aiConfidenceRaw: String
    /// 修改时的题目快照，便于导出后单独分析（题目被删也能留下上下文）
    var questionSnapshot: String
    var reasonSnapshot: String
    var mistake: Mistake?

    init(from: (ErrorCategory, ErrorSubtype?),
         to: (ErrorCategory, ErrorSubtype?),
         aiConfidence: Confidence,
         questionSnapshot: String,
         reasonSnapshot: String,
         editedAt: Date = .now) {
        self.id = UUID()
        self.editedAt = editedAt
        self.fromCategoryRaw = from.0.rawValue
        self.fromSubtypeRaw = from.1?.rawValue
        self.toCategoryRaw = to.0.rawValue
        self.toSubtypeRaw = to.1?.rawValue
        self.aiConfidenceRaw = aiConfidence.rawValue
        self.questionSnapshot = questionSnapshot
        self.reasonSnapshot = reasonSnapshot
    }

    var summary: String {
        let from = [fromCategoryRaw, fromSubtypeRaw].compactMap { $0 }.joined(separator: "·")
        let to = [toCategoryRaw, toSubtypeRaw].compactMap { $0 }.joined(separator: "·")
        return "\(from) → \(to)"
    }
}
