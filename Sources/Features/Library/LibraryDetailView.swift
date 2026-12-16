import SwiftUI

struct LibraryDetailView: View {
    @EnvironmentObject private var store: RexStore
    let library: Library
    let parentID: String?
    let folderTitle: String?

    @State private var sort: SortOption = .recent
    @State private var filter: FilterOption = .all

    enum SortOption: String, CaseIterable, Identifiable {
        case recent = "最近添加"
        case name = "名称"
        case rating = "评分"
        var id: String { rawValue }
    }

    enum FilterOption: String, CaseIterable, Identifiable {
        case all = "全部"
        case movie = "电影"
        case series = "剧集"
        var id: String { rawValue }
    }

    private var currentLibrary: Library {
        store.library(id: library.id) ?? library
    }

    private var children: [MediaItem] {
        store.children(of: parentID ?? library.id, libraryID: library.id)
    }

    private var displayedItems: [MediaItem] {
        var list = children
        switch filter {
        case .movie: list = list.filter { $0.kind == .movie || $0.isFolder }
        case .series: list = list.filter { $0.kind == .series || $0.isFolder }
        case .all: break
        }
        let folders = list.filter { $0.isFolder }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        var media = list.filter { !$0.isFolder }
        switch sort {
        case .recent: media.sort { $0.addedAt > $1.addedAt }
        case .name: media.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .rating: media.sort { ($0.rating ?? 0) > ($1.rating ?? 0) }
        }
        return folders + media
    }

    var body: some View {
        ScrollView {
            if children.isEmpty {
                emptyState
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 118), spacing: 12, alignment: .top)],
                    alignment: .leading,
                    spacing: 16
                ) {
                    ForEach(displayedItems) { item in
                        cell(for: item)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
        }
        .background(RexTheme.background.ignoresSafeArea())
        .navigationTitle(folderTitle ?? library.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Picker("排序", selection: $sort) {
                        ForEach(SortOption.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    Picker("筛选", selection: $filter) {
                        ForEach(FilterOption.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    scan()
                } label: {
                    if currentLibrary.status == .scanning {
                        ProgressView().scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(currentLibrary.status == .scanning)
            }
        }
        .onAppear {
            if children.isEmpty && currentLibrary.status == .idle && currentLibrary.lastScanAt == nil {
                scan()
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if currentLibrary.status == .scanning {
            VStack(spacing: 12) {
                ProgressView()
                Text("正在扫描资源库…")
                    .font(.footnote)
                    .foregroundStyle(RexTheme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 80)
        } else if let error = currentLibrary.lastError, !error.isEmpty {
            RexEmptyStateView(
                systemImage: "exclamationmark.triangle",
                title: "扫描失败",
                message: error,
                actionTitle: "重试"
            ) {
                scan()
            }
            .padding(.top, 40)
        } else {
            RexEmptyStateView(
                systemImage: "film.stack",
                title: currentLibrary.lastScanAt == nil ? "尚未扫描" : "这里没有内容",
                message: currentLibrary.lastScanAt == nil ? "点击下方按钮开始扫描资源库。" : "该目录下没有找到视频文件。",
                actionTitle: "扫描资源库"
            ) {
                scan()
            }
            .padding(.top, 40)
        }
    }

    @ViewBuilder
    private func cell(for item: MediaItem) -> some View {
        if item.isFolder {
            NavigationLink {
                LibraryDetailView(library: library, parentID: item.id, folderTitle: item.title)
            } label: {
                FolderCard(title: item.title)
            }
            .buttonStyle(.plain)
        } else {
            PosterCardLink(item: item, progress: store.playbackRecord(for: item.id)?.progress, width: 118)
        }
    }

    private func scan() {
        Task { @MainActor in
            await LibraryActions.scan(library: currentLibrary, store: store)
        }
    }
}

private struct FolderCard: View {
    let title: String

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(RexTheme.accent.opacity(0.12))
                Image(systemName: "folder.fill")
                    .font(.system(size: 40, weight: .medium))
                    .foregroundStyle(RexTheme.accent)
            }
            .frame(width: 118, height: 118 * 1.5)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(RexTheme.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }
}
