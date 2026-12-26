import SwiftUI
import SwiftData

/// 错题详情：原图、题目文字、正确解法、错因说明；可改分类（留修改记录）、标记已掌握、删除
struct MistakeDetailView: View {
    @Bindable var mistake: Mistake
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var showPage = false
    @State private var showKnowledge = false
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                imageCard
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        CategoryPicker(category: mistake.category, subtype: mistake.subtype) { recordChange(to: ($0, $1)) }
                        Spacer()
                        ConfidenceBadge(confidence: mistake.confidence)
                    }
                    Text(mistake.questionText).font(.body)
                    Button { showKnowledge = true } label: {
                        HStack { KnowledgeChips(points: mistake.knowledgePoints); Image(systemName: "pencil").font(.caption2) }
                    }
                }
                .card()

                section("错因说明") {
                    Text(mistake.reason)
                    if !mistake.divergence.isEmpty {
                        Text(mistake.divergence).font(.caption).foregroundStyle(.secondary)
                    }
                }
                section("孩子的作答") {
                    Text(mistake.childWork.isEmpty ? "（无过程）" : mistake.childWork).font(.callout)
                    Text("答案：\(mistake.childAnswer)").font(.callout).foregroundStyle(.secondary)
                }
                section("正确解法") {
                    ForEach(Array(mistake.solutionSteps.enumerated()), id: \.offset) { i, step in
                        Text("\(i + 1). \(step)").font(.callout)
                    }
                    Text("答案：\(mistake.correctAnswer)").font(.callout.weight(.semibold))
                    if mistake.answerExpression != nil {
                        Label(mistake.answerVerified ? "程序验算通过" : "程序验算未通过，请人工核对",
                              systemImage: mistake.answerVerified ? "checkmark.seal" : "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(mistake.answerVerified ? .green : .red)
                    }
                }
                if !mistake.edits.isEmpty {
                    section("分类修改记录") {
                        ForEach(mistake.edits.sorted { $0.editedAt < $1.editedAt }) { e in
                            HStack {
                                Text(e.summary).font(.caption)
                                Spacer()
                                Text(e.editedAt, format: .dateTime.month().day().hour().minute())
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Button(mistake.isMastered ? "放回题库" : "标记为已掌握") {
                    mistake.setMastered(!mistake.isMastered)
                    if mistake.isMastered { dismiss() }
                }
                .buttonStyle(.primary)
            }
            .padding()
        }
        .pageBackground()
        .navigationTitle("错题详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
            }
        }
        .confirmationDialog("删除这道错题？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) { delete() }
        }
        .sheet(isPresented: $showKnowledge) {
            KnowledgePointEditor(selection: Binding(
                get: { mistake.knowledgePoints },
                set: { mistake.knowledgePointsRaw = $0.map(\.rawValue) }))
        }
        .fullScreenCover(isPresented: $showPage) {
            ZoomableImage(image: ImageStore.load(mistake.pageImageFile)) { showPage = false }
        }
    }

    private var imageCard: some View {
        let img = ImageStore.load(mistake.questionImageFile) ?? ImageStore.load(mistake.pageImageFile)
        return VStack(alignment: .leading, spacing: 8) {
            if let img {
                Image(uiImage: img).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .onTapGesture { showPage = true }
            }
            Text("点图片查看整页原图").font(.caption2).foregroundStyle(.secondary)
        }
        .card()
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
        .card()
    }

    // 改分类时记录一条 CategoryEdit
    private func recordChange(to: (ErrorCategory, ErrorSubtype?)) {
        let from = (mistake.category, mistake.subtype)
        guard from.0 != to.0 || from.1 != to.1 else { return }
        let edit = CategoryEdit(from: from, to: to, aiConfidence: mistake.confidence,
                                questionSnapshot: mistake.questionText, reasonSnapshot: mistake.reason)
        context.insert(edit)
        edit.mistake = mistake
        mistake.categoryRaw = to.0.rawValue
        mistake.subtypeRaw = to.1?.rawValue
    }

    private func delete() {
        ImageStore.delete(mistake.questionImageFile)
        ImageStore.delete(mistake.figureImageFile)
        // 整页原图可能被同一页的其他题共用，只有没人引用时才删
        let page = mistake.pageImageFile
        let others = (try? context.fetchCount(FetchDescriptor<Mistake>(predicate: #Predicate<Mistake> { $0.pageImageFile == page }))) ?? 0
        if others <= 1 { ImageStore.delete(page) }
        context.delete(mistake)
        dismiss()
    }
}

/// 整页原图查看，支持双指缩放
struct ZoomableImage: View {
    let image: UIImage?
    let onClose: () -> Void
    @State private var scale: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .scaleEffect(scale)
                    .gesture(MagnifyGesture().onChanged { scale = max(1, $0.magnification) })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white.opacity(0.8))
            }
            .padding()
        }
    }
}
