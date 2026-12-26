import SwiftUI

extension ErrorCategory {
    var color: Color {
        switch self {
        case .reading: return .red
        case .understanding: return .orange
        case .calculation: return .blue
        case .unit: return .green
        case .expression: return .purple
        case .pending: return .gray
        }
    }

    var icon: String {
        switch self {
        case .reading: return "eye"
        case .understanding: return "lightbulb"
        case .calculation: return "plus.forwardslash.minus"
        case .unit: return "ruler"
        case .expression: return "text.bubble"
        case .pending: return "questionmark.circle"
        }
    }
}

extension Confidence {
    var color: Color {
        switch self {
        case .high: return .green
        case .medium: return .orange
        case .low: return .red
        }
    }
}

/// 彩色类型标签
struct CategoryTag: View {
    let category: ErrorCategory
    var subtype: ErrorSubtype? = nil

    var body: some View {
        Text([category.rawValue, subtype?.rawValue].compactMap { $0 }.joined(separator: " · "))
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(category.color)
            .background(category.color.opacity(0.12), in: Capsule())
    }
}

struct ConfidenceBadge: View {
    let confidence: Confidence
    var body: some View {
        Label("置信度 \(confidence.rawValue)", systemImage: "gauge.medium")
            .font(.caption2)
            .foregroundStyle(confidence.color)
    }
}

/// 白色圆角卡片
struct CardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
    }
}

extension View {
    func card() -> some View { modifier(CardModifier()) }

    /// 浅灰页面背景
    func pageBackground() -> some View {
        background(Color(.systemGroupedBackground).ignoresSafeArea())
    }
}

/// 蓝色主按钮
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(.white)
            .background((isEnabled ? Color.blue : Color.gray.opacity(0.5))
                .opacity(configuration.isPressed ? 0.8 : 1),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { .init() }
}

/// 知识点胶囊
struct KnowledgeChips: View {
    let points: [KnowledgePoint]
    var body: some View {
        if !points.isEmpty {
            HStack(spacing: 6) {
                ForEach(points) { kp in
                    Text(kp.rawValue)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color(.secondarySystemBackground), in: Capsule())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// 分类选择器（主分类 + 细分），确认页和详情页共用
struct CategoryPicker: View {
    let category: ErrorCategory
    let subtype: ErrorSubtype?
    /// 一次选择只回调一次（主分类和细分一起），方便调用方只记一条修改记录
    let onSelect: (ErrorCategory, ErrorSubtype?) -> Void

    var body: some View {
        Menu {
            ForEach(ErrorCategory.allCases) { cat in
                if cat.subtypes.isEmpty {
                    Button(cat.rawValue) { onSelect(cat, nil) }
                } else {
                    Menu(cat.rawValue) {
                        Button("\(cat.rawValue)（不细分）") { onSelect(cat, nil) }
                        ForEach(cat.subtypes) { sub in
                            Button(sub.rawValue) { onSelect(cat, sub) }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                CategoryTag(category: category, subtype: subtype)
                Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

/// 知识点多选
struct KnowledgePointEditor: View {
    @Binding var selection: [KnowledgePoint]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(KnowledgePoint.allCases) { kp in
                Button {
                    if let i = selection.firstIndex(of: kp) { selection.remove(at: i) } else { selection.append(kp) }
                } label: {
                    HStack {
                        Text(kp.rawValue).foregroundStyle(.primary)
                        Spacer()
                        if selection.contains(kp) { Image(systemName: "checkmark").foregroundStyle(.blue) }
                    }
                }
            }
            .navigationTitle("知识点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
