import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var store: RexStore
    @Environment(\.dismiss) private var dismiss

    let initialQuery: String
    let preferAIModule: Bool

    enum Scope: String, CaseIterable, Identifiable {
        case all = "全部"
        case library = "资源库"
        case modules = "模块"
        var id: String { rawValue }
    }

    @State private var query = ""
    @State private var scope: Scope = .all
    @State private var results: [MediaItem] = []
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var didSearchInitial = false

    init(initialQuery: String = "", preferAIModule: Bool = false) {
        self.initialQuery = initialQuery
        self.preferAIModule = preferAIModule
    }

    private var suggestions: [String] {
        ["诺兰的电影", "去年高分科幻片", "最近热门美剧", "适合周末看的喜剧", "吉卜力动画"]
    }

    private var libraryIDs: Set<String> {
        Set(store.librariesInActiveEnvironment().map(\.id))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                searchBar
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    discoveryContent
                } else if isSearching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在搜索…")
                            .font(.footnote)
                            .foregroundStyle(RexTheme.textSecondary)
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 8)
                } else if let errorMessage {
                    RexBanner(text: errorMessage, style: .error)
                        .padding(.horizontal, 16)
                } else if results.isEmpty {
                    RexEmptyStateView(
                        systemImage: "magnifyingglass",
                        title: "没有找到「\(query)」",
                        message: "换个关键词，或切换到「模块」使用 AI 搜索。"
                    )
                    .padding(.top, 30)
                } else {
                    resultGrid
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(RexTheme.background.ignoresSafeArea())
        .navigationTitle("搜索")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if query.isEmpty && !initialQuery.isEmpty {
                query = initialQuery
                if preferAIModule { scope = .modules }
            }
        }
        .task {
            guard !didSearchInitial else { return }
            if preferAIModule && !initialQuery.isEmpty {
                didSearchInitial = true
                await performSearch()
            }
        }
    }

    private var searchBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                RexSearchField(text: $query, placeholder: "搜索影片、剧集、演员")
                Button {
                    Task { await performSearch() }
                } label: {
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(RexTheme.accent)
                }
                .buttonStyle(.plain)
                .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Picker("搜索范围", selection: $scope) {
                ForEach(Scope.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, 16)
    }

    private var discoveryContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !store.recentSearches.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("最近搜索")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(RexTheme.textPrimary)
                        Spacer()
                        Button("清除") {
                            store.clearRecentSearches()
                        }
                        .font(.footnote)
                        .foregroundStyle(RexTheme.textSecondary)
                    }
                    WrapChips(strings: store.recentSearches) { value in
                        query = value
                        Task { await performSearch() }
                    }
                }
                .padding(.horizontal, 16)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("试试搜索")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(RexTheme.textPrimary)
                WrapChips(strings: suggestions) { value in
                    query = value
                    Task { await performSearch() }
                }
            }
            .padding(.horizontal, 16)

            if store.modules.contains(where: { $0.enabled && $0.metadata?.search != nil }) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("AI 发现")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(RexTheme.textPrimary)
                    Text("在「模块」搜索范围下，可用自然语言描述想看的影片。")
                        .font(.footnote)
                        .foregroundStyle(RexTheme.textSecondary)
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var resultGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 118), spacing: 12, alignment: .top)],
            alignment: .leading,
            spacing: 16
        ) {
            ForEach(results) { item in
                PosterCardLink(item: item, width: 118)
            }
        }
        .padding(.horizontal, 16)
    }

    @MainActor
    private func performSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.addRecentSearch(trimmed)
        isSearching = true
        errorMessage = nil

        var combined: [MediaItem] = []
        if scope != .modules {
            combined.append(contentsOf: store.searchIndex(query: trimmed, libraryIDs: libraryIDs))
        }
        if scope != .library {
            let moduleItems = await ModuleManager.shared.searchAcrossModules(
                query: trimmed,
                language: store.settings.metadataLanguage
            )
            combined.append(contentsOf: moduleItems)
        }

        var seen = Set<String>()
        results = combined.filter { item in
            if seen.contains(item.id) { return false }
            seen.insert(item.id)
            return true
        }
        isSearching = false
    }
}

struct WrapChips: View {
    let strings: [String]
    let onTap: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(strings, id: \.self) { value in
                    Button {
                        onTap(value)
                    } label: {
                        Text(value)
                            .font(.system(size: 13))
                            .foregroundStyle(RexTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
