import SwiftUI
import SwiftData

/// 分析结果确认：逐题展示 AI 判断，家长可改分类、知识点、错因，确认后存入错题集
struct AnalysisReviewView: View {
    let image: UIImage
    let onFinish: () -> Void

    @Environment(\.modelContext) private var context
    @State private var stage: MistakeAnalyzer.Stage? = .reading
    @State private var output: MistakeAnalyzer.Output?
    @State private var errorMessage: String?
    @State private var saveError: String?

    var body: some View {
        Group {
            if let output {
                resultList(output)
            } else if let errorMessage {
                errorView(errorMessage)
            } else {
                progressView
            }
        }
        .pageBackground()
        .navigationTitle("分析结果")
        .navigationBarTitleDisplayMode(.inline)
        .task { if output == nil && errorMessage == nil { await run() } }
        .alert("保存失败", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("好") { saveError = nil }
        } message: { Text(saveError ?? "") }
    }

    @MainActor private func run() async {
        errorMessage = nil
        do {
            output = try await MistakeAnalyzer().analyze(image) { stage = $0 }
        } catch {
            errorMessage = error.localizedDescription
        }
        stage = nil
    }

    private var progressView: some View {
        VStack(spacing: 20) {
            Image(uiImage: image)
                .resizable().scaledToFit()
                .frame(maxHeight: 260)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .opacity(0.6)
            ProgressView()
            Text(stage?.rawValue ?? "").font(.subheadline).foregroundStyle(.secondary)
            Text("先独立解题，再和孩子的作答逐步对比，通常需要 20~60 秒")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(.orange)
            Text(message).multilineTextAlignment(.center)
            Button("重试") { Task { await run() } }.buttonStyle(.primary).frame(width: 160)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func resultList(_ output: MistakeAnalyzer.Output) -> some View {
        let selectedCount = output.drafts.filter(\.include).count
        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 12) {
                    Text("识别到 \(output.drafts.count) 道题，其中 \(output.drafts.filter(\.isWrong).count) 道判断为做错。点类型标签可修改分类。")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(output.drafts) { draft in
                        DraftCard(draft: draft)
                    }
                }
                .padding()
            }
            Button("存入错题集（\(selectedCount) 题）") { save(output) }
                .buttonStyle(.primary)
                .disabled(selectedCount == 0)
                .padding()
                .background(.bar)
        }
    }

    @MainActor private func save(_ output: MistakeAnalyzer.Output) {
        do {
            let pageFile = try ImageStore.save(output.page)
            for d in output.drafts where d.include {
                let m = Mistake(
                    questionText: d.transcription.questionText,
                    questionKind: d.transcription.questionKind ?? "应用题",
                    childWork: d.transcription.childWork ?? "",
                    childAnswer: d.transcription.childAnswer ?? "",
                    hasFigure: d.transcription.hasFigure ?? false,
                    solutionSteps: d.solution?.steps ?? [],
                    correctAnswer: d.solution?.answer ?? "",
                    answerExpression: d.solution?.answerExpression,
                    answerVerified: d.answerVerified,
                    divergence: d.divergence,
                    category: d.category,
                    subtype: d.subtype,
                    reason: d.reason,
                    knowledgePoints: d.knowledgePoints,
                    confidence: d.confidence,
                    aiCategory: d.aiCategory,
                    aiSubtype: d.aiSubtype,
                    pageImageFile: pageFile,
                    questionImageFile: try d.questionImage.map { try ImageStore.save($0) },
                    figureImageFile: try d.figureImage.map { try ImageStore.save($0) })
                context.insert(m)
                if d.aiChanged {
                    let edit = CategoryEdit(from: (d.aiCategory, d.aiSubtype), to: (d.category, d.subtype),
                                            aiConfidence: d.confidence, questionSnapshot: m.questionText,
                                            reasonSnapshot: d.reason)
                    context.insert(edit)
                    edit.mistake = m
                }
            }
            try context.save()
            onFinish()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

/// 确认页上的单题卡片
private struct DraftCard: View {
    @Bindable var draft: DraftMistake
    @State private var showKnowledge = false
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text("第 \(draft.transcription.index) 题").font(.subheadline.weight(.semibold))
                if !draft.isWrong {
                    Text("判断为做对").font(.caption).foregroundStyle(.green)
                }
                Spacer()
                Toggle("收录", isOn: $draft.include).labelsHidden()
            }

            HStack {
                CategoryPicker(category: draft.category, subtype: draft.subtype) { cat, sub in
                    draft.category = cat
                    draft.subtype = sub
                }
                if draft.aiChanged {
                    Text("已修改").font(.caption2).foregroundStyle(.orange)
                }
                Spacer()
                ConfidenceBadge(confidence: draft.confidence)
            }

            if let img = draft.questionImage {
                Image(uiImage: img).resizable().scaledToFit()
                    .frame(maxHeight: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Text(draft.transcription.questionText).font(.body)

            TextField("错因说明", text: $draft.reason, axis: .vertical)
                .font(.subheadline)
                .padding(8)
                .background(draft.category.color.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))

            Button { showKnowledge = true } label: {
                HStack {
                    if draft.knowledgePoints.isEmpty {
                        Text("添加知识点").font(.caption)
                    } else {
                        KnowledgeChips(points: draft.knowledgePoints)
                    }
                    Image(systemName: "pencil").font(.caption2)
                }
            }

            if !draft.answerVerified, draft.solution?.answerValue != nil {
                Label("标准答案程序验算未通过，请核对", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.red)
            }

            DisclosureGroup("查看解题对比", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 6) {
                    labeled("孩子作答", draft.transcription.childWork?.isEmpty == false ? draft.transcription.childWork! : "（无过程）")
                    labeled("孩子答案", draft.transcription.childAnswer ?? "")
                    labeled("标准解法", (draft.solution?.steps ?? []).joined(separator: "\n"))
                    labeled("标准答案", draft.solution?.answer ?? "")
                    if !draft.divergence.isEmpty { labeled("分叉点", draft.divergence) }
                }
                .padding(.top, 6)
            }
            .font(.caption)
        }
        .card()
        .opacity(draft.include ? 1 : 0.55)
        .sheet(isPresented: $showKnowledge) { KnowledgePointEditor(selection: $draft.knowledgePoints) }
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(.secondary)
            Text(value).font(.callout)
        }
    }
}
