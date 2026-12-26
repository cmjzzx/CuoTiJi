import UIKit

enum PaperMode: String, CaseIterable, Identifiable {
    case variant = "变式题"
    case original = "原题重做"
    case mixed = "变式+原题"
    var id: String { rawValue }
}

/// 试卷上的一道题
struct PaperQuestion: Identifiable {
    let id = UUID()
    var text: String
    var kind: String
    var figure: UIImage?        // 只在原题重做且原题带图时使用（去掉作答区域的裁剪图）
    var answer: String
    var steps: [String]
    var isVariant: Bool
    var note: String?           // 例如"变式题未通过验算，已改用原题"
    // 来源错题的错因（家长版答案页使用）
    var category: ErrorCategory
    var subtype: ErrorSubtype?
    var reason: String
    var originalQuestion: String
}

/// 错题的值类型快照。SwiftData 模型对象不能跨线程使用，组卷前在主线程拍一份快照。
struct MistakeSnapshot {
    let questionText: String
    let questionKind: String
    let correctAnswer: String
    let solutionSteps: [String]
    let category: ErrorCategory
    let subtype: ErrorSubtype?
    let reason: String
    let knowledgePoints: [String]
    let figure: UIImage?

    @MainActor init(_ m: Mistake) {
        questionText = m.questionText
        questionKind = m.questionKind
        correctAnswer = m.correctAnswer
        solutionSteps = m.solutionSteps
        category = m.category
        subtype = m.subtype
        reason = m.reason
        knowledgePoints = m.knowledgePointsRaw
        figure = m.hasFigure ? ImageStore.load(m.figureImageFile) : nil
    }
}

/// 生成试卷题目。变式题的答案要过两道关：
///   1. 程序验算：模型给的算式 answer_expression 用 ExpressionEvaluator 求值，必须等于 answer_value；
///   2. 独立复核：把变式题文字单独交给"解题"提示词重新解一遍，答案必须与出题时一致。
/// 任何一关不过就重新出题，最多 3 轮；仍不过就退回原题，保证印出去的答案不出错。
struct VariantGenerator {
    var client: LLMClient = AISettings.client
    var maxRounds = 3

    func build(from mistakes: [MistakeSnapshot], mode: PaperMode, progress: @MainActor (String) -> Void) async throws -> [PaperQuestion] {
        // 决定哪些题要出变式
        let wantsVariant: [Bool] = mistakes.indices.map { i in
            switch mode {
            case .variant: return true
            case .original: return false
            case .mixed: return i % 2 == 0
            }
        }

        var result: [PaperQuestion?] = mistakes.map { _ in nil }
        var pending: [Int] = []
        for (i, m) in mistakes.enumerated() {
            if wantsVariant[i] { pending.append(i) } else { result[i] = original(m, note: nil) }
        }

        var round = 0
        while !pending.isEmpty && round < maxRounds {
            round += 1
            await progress("正在生成变式题（第 \(round) 轮，\(pending.count) 道）…")
            let accepted = try await generateRound(pending.map { mistakes[$0] })
            var stillPending: [Int] = []
            for (local, globalIndex) in pending.enumerated() {
                switch accepted[local] {
                case .accepted(let q): result[globalIndex] = q
                case .needsOriginal: result[globalIndex] = original(mistakes[globalIndex], note: "原题依赖配图，无法改编，使用原题")
                case .failed: stillPending.append(globalIndex)
                }
            }
            pending = stillPending
        }
        for i in pending {
            result[i] = original(mistakes[i], note: "变式题未通过验算，已改用原题")
        }
        return result.compactMap { $0 }
    }

    private enum RoundOutcome {
        case accepted(PaperQuestion)
        case needsOriginal
        case failed
    }

    private func generateRound(_ batch: [MistakeSnapshot]) async throws -> [RoundOutcome] {
        let items = batch.enumerated().map { offset, m in
            (index: offset + 1, question: m.questionText, answer: m.correctAnswer,
             category: m.category.rawValue, subtype: m.subtype?.rawValue, reason: m.reason,
             knowledgePoints: m.knowledgePoints)
        }
        // 出题用较高温度保证换数字换情境；复核解题用温度 0
        let response = try await client.completeJSON(VariantResponse.self,
                                                     system: Prompts.variantSystem,
                                                     user: [.text(Prompts.variantUser(items: items))],
                                                     temperature: 0.8)
        let byIndex = Dictionary(response.variants.map { ($0.index, $0) }, uniquingKeysWith: { a, _ in a })

        var outcomes: [RoundOutcome] = Array(repeating: .failed, count: batch.count)
        var toRecheck: [(local: Int, variant: Variant)] = []
        for local in batch.indices {
            guard let v = byIndex[local + 1], !v.questionText.isEmpty else { continue }
            if v.selfContained == false { outcomes[local] = .needsOriginal; continue }
            // 第一关：程序验算
            if AnswerVerifier.check(expression: v.answerExpression, value: v.answerValue) == .mismatch { continue }
            // 防止模型把原题原样抄回来
            if AnswerVerifier.normalize(v.questionText) == AnswerVerifier.normalize(batch[local].questionText) { continue }
            toRecheck.append((local, v))
        }
        guard !toRecheck.isEmpty else { return outcomes }

        // 第二关：独立复核
        let solveText = Prompts.solveUser(questions: toRecheck.enumerated().map {
            (index: $0.offset + 1, text: $0.element.variant.questionText, hasImage: false)
        })
        let recheck = try await client.completeJSON(SolutionResponse.self,
                                                    system: Prompts.solveSystem,
                                                    user: [.text(solveText)])
        let recheckByIndex = Dictionary(recheck.solutions.map { ($0.index, $0) }, uniquingKeysWith: { a, _ in a })

        for (n, item) in toRecheck.enumerated() {
            guard let s = recheckByIndex[n + 1] else { continue }
            let v = item.variant
            guard AnswerVerifier.answersMatch(v.answer, valueA: v.answerValue, s.answer, valueB: s.answerValue) else { continue }
            let m = batch[item.local]
            outcomes[item.local] = .accepted(PaperQuestion(
                text: v.questionText,
                kind: v.questionKind ?? m.questionKind,
                figure: nil,
                answer: v.answer,
                steps: v.steps,
                isVariant: true,
                note: nil,
                category: m.category, subtype: m.subtype, reason: m.reason,
                originalQuestion: m.questionText))
        }
        return outcomes
    }

    private func original(_ m: MistakeSnapshot, note: String?) -> PaperQuestion {
        PaperQuestion(text: m.questionText,
                      kind: m.questionKind,
                      figure: m.figure,
                      answer: m.correctAnswer,
                      steps: m.solutionSteps,
                      isVariant: false,
                      note: note,
                      category: m.category, subtype: m.subtype, reason: m.reason,
                      originalQuestion: m.questionText)
    }
}
