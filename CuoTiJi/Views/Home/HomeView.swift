import SwiftUI
import SwiftData

struct HomeView: View {
    @Query(filter: #Predicate<Mistake> { !$0.isMastered }, sort: \Mistake.createdAt, order: .reverse)
    private var active: [Mistake]
    @Query(filter: #Predicate<Mistake> { $0.isMastered })
    private var mastered: [Mistake]

    @State private var showCapture = false
    @State private var showPaper = false
    @State private var showSettings = false

    private struct Summary: Identifiable {
        let category: ErrorCategory
        let items: [Mistake]
        var id: ErrorCategory { category }
    }

    private var summaries: [Summary] {
        let grouped = Dictionary(grouping: active, by: { $0.category })
        return ErrorCategory.allCases
            .map { Summary(category: $0, items: grouped[$0] ?? []) }
            .filter { !$0.items.isEmpty || $0.category != .pending }
            .sorted { $0.items.count > $1.items.count }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    overviewCard
                    actionButtons
                    if active.isEmpty {
                        emptyState
                    } else {
                        Text("错误类型分布")
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                        ForEach(summaries) { s in
                            NavigationLink(value: s.category) {
                                CategorySummaryCard(category: s.category, items: s.items, total: active.count)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding()
            }
            .pageBackground()
            .navigationTitle("电子错题集")
            .navigationDestination(for: ErrorCategory.self) { MistakeListView(category: $0) }
            .navigationDestination(for: Mistake.self) { MistakeDetailView(mistake: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { MasteredListView() } label: { Label("已掌握", systemImage: "checkmark.seal") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .fullScreenCover(isPresented: $showCapture) { CaptureView() }
            .sheet(isPresented: $showPaper) { PaperBuilderView() }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }

    private var overviewCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("待练错题").font(.subheadline).foregroundStyle(.secondary)
                Text("\(active.count)").font(.system(size: 40, weight: .bold, design: .rounded))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("已掌握").font(.subheadline).foregroundStyle(.secondary)
                Text("\(mastered.count)").font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundStyle(.green)
            }
        }
        .card()
    }

    private var actionButtons: some View {
        HStack(spacing: 12) {
            Button { showCapture = true } label: {
                Label("拍照录入", systemImage: "camera.fill")
            }
            .buttonStyle(.primary)

            Button { showPaper = true } label: {
                Label("组卷打印", systemImage: "printer.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(.blue)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.blue.opacity(0.3)))
            }
            .disabled(active.isEmpty)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray").font(.largeTitle).foregroundStyle(.secondary)
            Text("还没有错题").font(.headline)
            Text("点「拍照录入」，把题目和孩子的作答过程一起拍进来。")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(.vertical, 40)
        .card()
    }
}

/// 首页上每个错误类型的汇总卡片：数量、占比进度条、细分小类计数
struct CategorySummaryCard: View {
    let category: ErrorCategory
    let items: [Mistake]
    let total: Int

    private var ratio: Double { total == 0 ? 0 : Double(items.count) / Double(total) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: category.icon).foregroundStyle(category.color)
                Text(category.rawValue).font(.headline)
                Spacer()
                Text("\(items.count) 题").font(.headline).foregroundStyle(category.color)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            ProgressView(value: ratio)
                .tint(category.color)
            if !category.subtypes.isEmpty {
                HStack(spacing: 8) {
                    ForEach(category.subtypes) { sub in
                        let n = items.filter { $0.subtype == sub }.count
                        Text("\(sub.rawValue) \(n)")
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(category.color.opacity(n > 0 ? 0.12 : 0.04), in: Capsule())
                            .foregroundStyle(n > 0 ? category.color : .secondary)
                    }
                }
            } else {
                Text("没有作答过程、暂时无法归因的题").font(.caption).foregroundStyle(.secondary)
            }
        }
        .card()
    }
}
