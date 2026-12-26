import UIKit
import Observation

/// 分析结果确认页上一道待确认的题。家长可以直接改其中的分类字段。
@Observable
final class DraftMistake: Identifiable {
    let id = UUID()
    let transcription: TranscribedQuestion
    let solution: Solution?
    let isWrong: Bool
    let divergence: String
    let answerVerified: Bool
    let aiCategory: ErrorCategory
    let aiSubtype: ErrorSubtype?
    let questionImage: UIImage?
    let figureImage: UIImage?

    var include: Bool
    var category: ErrorCategory
    var subtype: ErrorSubtype?
    var reason: String
    var knowledgePoints: [KnowledgePoint]
    var confidence: Confidence

    init(transcription: TranscribedQuestion, solution: Solution?, diagnosis: Diagnosis?,
         questionImage: UIImage?, figureImage: UIImage?) {
        self.transcription = transcription
        self.solution = solution
        self.questionImage = questionImage
        self.figureImage = figureImage

        let wrong = diagnosis?.isWrong ?? true
        self.isWrong = wrong
        self.include = wrong
        self.divergence = diagnosis?.divergence ?? ""

        var cat = ErrorCategory.parse(diagnosis?.category) ?? .pending
        var sub = ErrorSubtype.parse(diagnosis?.subtype)
        // 细分小类必须属于主分类；不一致时以主分类为准
        if let s = sub, s.category != cat { sub = nil }
        // 没有作答过程又不是"只看答案就能判断"的类型，强制待确认，不硬猜
        if transcription.hasProcess == false, !cat.detectableWithoutProcess {
            cat = .pending
            sub = nil
        }
        if cat == .pending { sub = nil }
        self.aiCategory = cat
        self.aiSubtype = sub
        self.category = cat
        self.subtype = sub

        var reasonText = diagnosis?.reason ?? ""
        if cat == .pending && reasonText.isEmpty { reasonText = "待确认：没有作答过程，无法判断错因" }
        self.reason = reasonText
        self.knowledgePoints = KnowledgePoint.parseList(diagnosis?.knowledgePoints ?? [])

        var conf = Confidence.parse(diagnosis?.confidence)
        let check = AnswerVerifier.check(expression: solution?.answerExpression, value: solution?.answerValue)
        self.answerVerified = check == .verified
        if check == .mismatch { conf = .low }   // 标准答案自己都没验算过，归因也不可信
        self.confidence = conf
    }

    var aiChanged: Bool { category != aiCategory || subtype != aiSubtype }
}

/// 拍照分析流水线：① 转写 → ② 独立解题 → ③ 对齐归因
struct MistakeAnalyzer {
    enum Stage: String {
        case reading = "正在识别题目…"
        case solving = "正在独立解题…"
        case diagnosing = "正在对比孩子的作答，分析错因…"
    }

    struct Output {
        let page: UIImage
        let drafts: [DraftMistake]
    }

    enum AnalyzerError: LocalizedError {
        case imageEncoding, noQuestions
        var errorDescription: String? {
            switch self {
            case .imageEncoding: return "图片处理失败。"
            case .noQuestions: return "没有在照片里找到题目，请把题目和作答过程拍清楚后重试。"
            }
        }
    }

    var client: LLMClient = AISettings.client

    func analyze(_ image: UIImage, progress: @MainActor (Stage) -> Void) async throws -> Output {
        let page = image.normalized()
        guard let pageJPEG = page.jpegForModel() else { throw AnalyzerError.imageEncoding }

        // ① 读图转写
        await progress(.reading)
        let transcription = try await client.completeJSON(
            TranscriptionResponse.self,
            system: Prompts.transcribeSystem,
            user: [.text(Prompts.transcribeUser), .jpeg(pageJPEG)])
        // 模型偶尔会给重复题号，这里按顺序重新编号，保证后续按题号对应不出错
        let questions = transcription.questions
            .filter { !$0.questionText.trimmingCharacters(in: .whitespaces).isEmpty }
            .enumerated()
            .map { offset, q -> TranscribedQuestion in
                var q = q
                q.index = offset + 1
                return q
            }
        guard !questions.isEmpty else { throw AnalyzerError.noQuestions }

        let questionCrops = Dictionary(uniqueKeysWithValues: questions.map { ($0.index, page.crop(normalizedBox: $0.questionBBox)) })
        let figureCrops = Dictionary(uniqueKeysWithValues: questions.map { q in
            (q.index, q.hasFigure == true ? page.crop(normalizedBox: q.stemBBox) : nil)
        })

        // ② 独立解题：只发题干文字和"去掉作答区域"的题干图，模型看不到孩子写了什么
        await progress(.solving)
        var solveParts: [LLMClient.Part] = [.text(Prompts.solveUser(questions: questions.map {
            (index: $0.index, text: $0.questionText, hasImage: (figureCrops[$0.index] ?? nil) != nil)
        }))]
        for q in questions {
            if let fig = figureCrops[q.index] ?? nil, let data = fig.jpegForModel(maxDimension: 1024) {
                solveParts.append(.text("第\(q.index)题配图："))
                solveParts.append(.jpeg(data))
            }
        }
        let solutions = try await client.completeJSON(SolutionResponse.self,
                                                      system: Prompts.solveSystem,
                                                      user: solveParts)
        let solutionByIndex = Dictionary(solutions.solutions.map { ($0.index, $0) }, uniquingKeysWith: { a, _ in a })

        // ③ 对齐归因：此时标准答案已固定，可以附上题目裁剪图帮助核对孩子作答的转写
        await progress(.diagnosing)
        let pairs = questions.compactMap { q in solutionByIndex[q.index].map { (q: q, s: $0) } }
        var diagnosisByIndex: [Int: Diagnosis] = [:]
        if !pairs.isEmpty {
            var parts: [LLMClient.Part] = [.text(Prompts.diagnoseUser(items: pairs))]
            for p in pairs {
                if let crop = questionCrops[p.q.index] ?? nil, let data = crop.jpegForModel(maxDimension: 1024) {
                    parts.append(.text("第\(p.q.index)题原图（用于核对孩子作答）："))
                    parts.append(.jpeg(data))
                }
            }
            let diagnosis = try await client.completeJSON(DiagnosisResponse.self,
                                                          system: Prompts.diagnoseSystem,
                                                          user: parts)
            diagnosisByIndex = Dictionary(diagnosis.results.map { ($0.index, $0) }, uniquingKeysWith: { a, _ in a })
        }

        let drafts = questions.map { q in
            DraftMistake(transcription: q,
                         solution: solutionByIndex[q.index],
                         diagnosis: diagnosisByIndex[q.index],
                         questionImage: questionCrops[q.index] ?? nil,
                         figureImage: figureCrops[q.index] ?? nil)
        }
        return Output(page: page, drafts: drafts)
    }
}
