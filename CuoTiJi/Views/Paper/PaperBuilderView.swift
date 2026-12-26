import SwiftUI
import SwiftData
import PDFKit

/// 组卷打印：选范围、题量、题目形式 → 生成变式题并验算 → A4 PDF 预览 → 分享 / AirPrint
struct PaperBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Mistake> { !$0.isMastered }, sort: \Mistake.createdAt, order: .reverse)
    private var active: [Mistake]

    @State private var scope: ErrorCategory?          // nil = 全部
    @State private var count = 10
    @State private var mode: PaperMode = .variant
    @State private var status: String?
    @State private var errorMessage: String?
    @State private var pdfURL: URL?

    private var pool: [Mistake] {
        guard let scope else { return active }
        return active.filter { $0.category == scope }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("出题范围") {
                    Picker("错误类型", selection: $scope) {
                        Text("全部（\(active.count)）").tag(ErrorCategory?.none)
                        ForEach(ErrorCategory.allCases) { c in
                            let n = active.filter { $0.category == c }.count
                            if n > 0 { Text("\(c.rawValue)（\(n)）").tag(Optional(c)) }
                        }
                    }
                    Stepper("题量：\(min(count, pool.count)) 题", value: $count, in: 1...max(1, min(30, pool.count)))
                }
                Section {
                    Picker("题目形式", selection: $mode) {
                        ForEach(PaperMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } header: { Text("题目形式") } footer: {
                    Text(modeFooter)
                }
                Section {
                    Button(status == nil ? "生成试卷" : "生成中…") { Task { await generate() } }
                        .buttonStyle(.primary)
                        .disabled(pool.isEmpty || status != nil)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    if let status {
                        HStack { ProgressView(); Text(status).font(.footnote).foregroundStyle(.secondary) }
                    }
                    if let errorMessage {
                        Text(errorMessage).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("组卷打印")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .navigationDestination(item: $pdfURL) { PDFPreviewScreen(url: $0) }
            .onChange(of: scope) { _, _ in count = min(max(count, 1), max(pool.count, 1)) }
        }
    }

    private var modeFooter: String {
        switch mode {
        case .variant: return "同知识点、同错误类型，换数字换情境重新出题。答案经程序验算和独立复核双重校验，不通过的自动改用原题。"
        case .original: return "原题文字重新排版，带图的题只印题干图，不印孩子的作答。"
        case .mixed: return "一半变式题、一半原题，交替排列。"
        }
    }

    @MainActor private func generate() async {
        errorMessage = nil
        status = "准备题目…"
        defer { status = nil }
        // 从范围内随机抽题
        let chosen = Array(pool.shuffled().prefix(min(count, pool.count)))
        let snapshots = chosen.map(MistakeSnapshot.init)
        do {
            let questions = try await VariantGenerator().build(from: snapshots, mode: mode) { status = $0 }
            status = "正在排版 PDF…"
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmm"
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("错题重练-\(formatter.string(from: .now)).pdf")
            try PaperPDFRenderer().render(questions, to: url)
            pdfURL = url
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// PDF 预览 + 分享 + AirPrint
struct PDFPreviewScreen: View {
    let url: URL

    var body: some View {
        PDFKitView(url: url)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("试卷预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { printPDF() } label: { Image(systemName: "printer") }
                    ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                }
            }
    }

    private func printPDF() {
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .grayscale
        info.jobName = url.deletingPathExtension().lastPathComponent
        controller.printInfo = info
        controller.printingItem = url
        controller.present(animated: true)
    }
}

struct PDFKitView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.backgroundColor = .systemGroupedBackground
        v.document = PDFDocument(url: url)
        return v
    }
    func updateUIView(_ uiView: PDFView, context: Context) {}
}
