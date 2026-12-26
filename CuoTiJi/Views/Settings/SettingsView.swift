import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AISettings.baseURLKey) private var baseURL = AISettings.defaultBaseURL
    @AppStorage(AISettings.modelKey) private var model = AISettings.defaultModel
    @State private var apiKey = ""
    @State private var testResult: String?
    @State private var testing = false
    @Query private var edits: [CategoryEdit]
    @State private var exportURL: URL?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("API Key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: { Text("API Key") } footer: {
                    Text("只保存在本机钥匙串（Keychain）里。")
                }
                Section {
                    TextField("接口地址", text: $baseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("模型名称", text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("恢复默认（DeepSeek）") {
                        baseURL = AISettings.defaultBaseURL
                        model = AISettings.defaultModel
                    }
                } header: { Text("模型服务") } footer: {
                    Text("需要 OpenAI 兼容接口且模型支持图片输入。默认 DeepSeek V4.1 Flash（deepseek-flash）。")
                }
                Section {
                    Button(testing ? "测试中…" : "测试连接") { Task { await test() } }
                        .disabled(testing || apiKey.isEmpty)
                    if let testResult { Text(testResult).font(.footnote) }
                }
                Section {
                    Text("家长修改分类 \(edits.count) 次")
                    if let exportURL {
                        ShareLink("导出修改记录（JSON）", item: exportURL)
                    } else {
                        Button("准备导出修改记录") { exportEdits() }.disabled(edits.isEmpty)
                    }
                } header: { Text("调优数据") } footer: {
                    Text("修改记录包含 AI 原判断和家长改后的分类，可用来调整 Prompts.swift。")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { AISettings.apiKey = apiKey; dismiss() }
                }
            }
            .onAppear { apiKey = AISettings.apiKey }
        }
    }

    @MainActor private func test() async {
        AISettings.apiKey = apiKey
        testing = true
        defer { testing = false }
        do {
            let reply = try await AISettings.client.complete(system: "你是测试助手。",
                                                              user: [.text("请只回复：连接成功")],
                                                              jsonMode: false)
            testResult = "✅ \(reply.prefix(40))"
        } catch {
            testResult = "❌ \(error.localizedDescription)"
        }
    }

    private func exportEdits() {
        let rows: [[String: String]] = edits.sorted { $0.editedAt < $1.editedAt }.map { e in
            [
                "time": e.editedAt.ISO8601Format(),
                "question": e.questionSnapshot,
                "reason": e.reasonSnapshot,
                "ai_confidence": e.aiConfidenceRaw,
                "from": [e.fromCategoryRaw, e.fromSubtypeRaw].compactMap { $0 }.joined(separator: "·"),
                "to": [e.toCategoryRaw, e.toSubtypeRaw].compactMap { $0 }.joined(separator: "·"),
            ]
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("分类修改记录.json")
        if let data = try? JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys]),
           (try? data.write(to: url)) != nil {
            exportURL = url
        }
    }
}
