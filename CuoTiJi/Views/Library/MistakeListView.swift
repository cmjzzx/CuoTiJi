import SwiftUI
import SwiftData

/// 某个错误类型下的错题列表（不含已掌握）
struct MistakeListView: View {
    let category: ErrorCategory
    @Query private var items: [Mistake]
    @State private var subtypeFilter: ErrorSubtype?

    init(category: ErrorCategory) {
        self.category = category
        let raw = category.rawValue
        _items = Query(filter: #Predicate<Mistake> { $0.categoryRaw == raw && !$0.isMastered },
                       sort: \Mistake.createdAt, order: .reverse)
    }

    private var filtered: [Mistake] {
        guard let subtypeFilter else { return items }
        return items.filter { $0.subtype == subtypeFilter }
    }

    var body: some View {
        List {
            if !category.subtypes.isEmpty {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            filterChip(nil, title: "全部 \(items.count)")
                            ForEach(category.subtypes) { sub in
                                filterChip(sub, title: "\(sub.rawValue) \(items.filter { $0.subtype == sub }.count)")
                            }
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if filtered.isEmpty {
                Text("这一类暂时没有错题").foregroundStyle(.secondary)
            }
            ForEach(filtered) { m in
                NavigationLink(value: m) { MistakeRow(mistake: m) }
                    .swipeActions {
                        Button { m.setMastered(true) } label: { Label("已掌握", systemImage: "checkmark") }
                            .tint(.green)
                    }
            }
        }
        .navigationTitle(category.rawValue)
    }

    private func filterChip(_ sub: ErrorSubtype?, title: String) -> some View {
        let selected = subtypeFilter == sub
        return Button(title) { subtypeFilter = sub }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .foregroundStyle(selected ? .white : category.color)
            .background(selected ? category.color : category.color.opacity(0.1), in: Capsule())
            .buttonStyle(.plain)
    }
}

struct MistakeRow: View {
    let mistake: Mistake
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                CategoryTag(category: mistake.category, subtype: mistake.subtype)
                Spacer()
                Text(mistake.createdAt, format: .dateTime.month().day()).font(.caption2).foregroundStyle(.secondary)
            }
            Text(mistake.questionText).lineLimit(2).font(.subheadline)
            Text(mistake.reason).lineLimit(1).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

/// 已掌握列表，可撤销
struct MasteredListView: View {
    @Query(filter: #Predicate<Mistake> { $0.isMastered })
    private var mastered: [Mistake]

    private var items: [Mistake] {
        mastered.sorted { ($0.masteredAt ?? .distantPast) > ($1.masteredAt ?? .distantPast) }
    }

    var body: some View {
        List {
            if items.isEmpty { Text("还没有已掌握的题").foregroundStyle(.secondary) }
            ForEach(items) { m in
                NavigationLink(value: m) {
                    VStack(alignment: .leading) {
                        MistakeRow(mistake: m)
                        if let d = m.masteredAt {
                            Text("掌握于 \(d.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption2).foregroundStyle(.green)
                        }
                    }
                }
                .swipeActions {
                    Button { m.setMastered(false) } label: { Label("放回题库", systemImage: "arrow.uturn.backward") }
                        .tint(.orange)
                }
            }
        }
        .navigationTitle("已掌握")
    }
}
