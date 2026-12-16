import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: RexStore
    @StateObject private var viewModel = HomeViewModel()

    private var taskKey: String {
        let widgets = store.activeHomeWidgets.map { "\($0.id):\($0.kind.rawValue):\($0.moduleID ?? ""):\($0.functionID ?? ""):\($0.libraryID ?? "")" }.joined(separator: ",")
        return "\(store.activeHome.id)|\(widgets)|\(store.settings.metadataLanguage)|\(store.modules.count)|\(store.libraries.count)"
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "早上好"
        case 12..<18: return "下午好"
        default: return "晚上好"
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                header
                environmentBar
                shelves
            }
            .padding(.top, 6)
            .padding(.bottom, 36)
        }
        .background(RexTheme.background.ignoresSafeArea())
        .navigationBarHidden(true)
        .refreshable {
            viewModel.refreshCalendar(store: store)
            viewModel.reloadIfNeeded(widgets: store.activeHomeWidgets, store: store, force: true)
        }
        .task(id: taskKey) {
            viewModel.refreshCalendar(store: store)
            viewModel.reloadIfNeeded(widgets: store.activeHomeWidgets, store: store)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("发现")
                    .font(.system(size: 32, weight: .heavy))
                    .foregroundStyle(RexTheme.textPrimary)
                Text("\(greeting)，今天看点什么")
                    .font(.footnote)
                    .foregroundStyle(RexTheme.textSecondary)
            }
            Spacer(minLength: 8)
            NavigationLink {
                SearchView()
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(RexTheme.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            NavigationLink {
                HomeEditorView()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(RexTheme.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
    }

    private var environmentBar: some View {
        HStack(spacing: 10) {
            NavigationLink {
                EnvironmentsView()
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(RexTheme.color(hex: store.activeEnvironment?.accentHex ?? "#F2C14E"))
                        .frame(width: 8, height: 8)
                    Text(store.activeEnvironment?.name ?? "我的环境")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(RexTheme.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(RexTheme.textSecondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color.white.opacity(0.07)))
            }
            .buttonStyle(.plain)

            if store.settings.isPro {
                RexChip(text: "PRO")
            } else {
                NavigationLink {
                    ProView()
                } label: {
                    RexChip(text: "升级 PRO")
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var shelves: some View {
        if store.activeHomeWidgets.isEmpty {
            RexEmptyStateView(
                systemImage: "square.grid.2x2",
                title: "首页还没有模块",
                message: "在首页编辑里添加继续观看、资源库横排或脚本模块。"
            )
        } else {
            ForEach(store.activeHomeWidgets) { widget in
                shelfView(widget)
            }
            if store.activeHomeWidgets.allSatisfy({ !hasContent(for: $0) }) {
                RexEmptyStateView(
                    systemImage: "play.rectangle.on.rectangle",
                    title: "这里暂时没有内容",
                    message: "添加资源库，或在首页编辑里选择其他模块。"
                )
            }
        }
    }

    private func hasContent(for widget: HomeWidget) -> Bool {
        switch widget.kind {
        case .continueWatching:
            return !store.continueWatching().isEmpty
        case .recentlyAdded:
            return !store.recentlyAdded().isEmpty
        case .watchlist:
            return !store.watchlist.isEmpty
        case .libraryShelf:
            return !libraryItems(for: widget).isEmpty
        case .scriptFunction:
            return !(viewModel.moduleStates[widget.id]?.items.isEmpty ?? true)
        case .calendar:
            return !store.calendarEntries.isEmpty
        case .aiSearch:
            return true
        }
    }

    private func libraryItems(for widget: HomeWidget) -> [MediaItem] {
        guard let libraryID = widget.libraryID else { return [] }
        return store.items(inLibrary: libraryID)
            .filter { !$0.isFolder && $0.kind != .episode && $0.kind != .folder }
            .sorted { $0.addedAt > $1.addedAt }
            .prefix(16)
            .map { $0 }
    }

    @ViewBuilder
    private func shelfView(_ widget: HomeWidget) -> some View {
        let title = widget.resolvedTitle(store: store)
        switch widget.kind {
        case .continueWatching:
            let entries = store.continueWatching()
            if !entries.isEmpty {
                HomeShelfRowView(
                    title: title,
                    items: entries.map { ShelfItem(item: $0.item, progress: $0.record.progress) }
                )
            }
        case .recentlyAdded:
            let items = store.recentlyAdded()
            if !items.isEmpty {
                HomeShelfRowView(title: title, items: items.map { ShelfItem(item: $0) })
            }
        case .watchlist:
            if !store.watchlist.isEmpty {
                HomeShelfRowView(title: title, items: store.watchlist.map { ShelfItem(item: $0.media) })
            }
        case .libraryShelf:
            let items = libraryItems(for: widget)
            if !items.isEmpty {
                HomeShelfRowView(title: title, items: items.map { ShelfItem(item: $0) })
            }
        case .calendar:
            CalendarShelfView(title: title, entries: store.calendarEntries)
        case .aiSearch:
            AIDiscoverShelfView(title: title)
        case .scriptFunction:
            if let state = viewModel.moduleStates[widget.id] {
                if state.isLoading && state.items.isEmpty {
                    HomeShelfLoadingView(title: title)
                } else if let error = state.error, state.items.isEmpty {
                    HomeShelfErrorView(title: title, message: error) {
                        viewModel.loadModuleShelf(widget: widget, store: store, force: true)
                    }
                } else if !state.items.isEmpty {
                    HomeShelfRowView(title: title, items: state.items.map { ShelfItem(item: $0) })
                }
            } else {
                HomeShelfLoadingView(title: title)
            }
        }
    }
}
