import SwiftUI

struct HomeEditorView: View {
    @EnvironmentObject private var store: RexStore
    @State private var showAddWidget = false
    @State private var showNewHomeAlert = false
    @State private var newHomeName = ""
    @State private var renameTarget: HomeConfiguration?
    @State private var renameName = ""

    private var activeHome: HomeConfiguration { store.activeHome }

    var body: some View {
        List {
            Section {
                ForEach(store.homeConfigurations) { config in
                    Button {
                        switchHome(config)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: config.id == activeHome.id ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(config.id == activeHome.id ? RexTheme.accent : RexTheme.textTertiary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(config.name)
                                    .foregroundStyle(RexTheme.textPrimary)
                                Text("\(config.widgets.filter(\.isEnabled).count) 个启用模块")
                                    .font(.caption)
                                    .foregroundStyle(RexTheme.textSecondary)
                            }
                            Spacer()
                            if config.isBuiltIn {
                                RexChip(text: "内置")
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if !config.isBuiltIn {
                            Button(role: .destructive) {
                                store.deleteHome(id: config.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                        Button {
                            renameName = config.name
                            renameTarget = config
                        } label: {
                            Label("重命名", systemImage: "pencil")
                        }
                        .tint(.orange)
                    }
                }

                Button {
                    newHomeName = "新首页"
                    showNewHomeAlert = true
                } label: {
                    Label("新建首页", systemImage: "plus.circle")
                        .foregroundStyle(RexTheme.accent)
                }
            } header: {
                Text("首页配置")
            } footer: {
                Text("不同环境可以绑定不同首页；首页只保存布局与模块，不包含资源库账号。")
            }

            Section {
                ForEach(activeHome.widgets) { widget in
                    HomeWidgetRow(widget: widget) {
                        toggle(widget)
                    }
                }
                .onMove(perform: moveWidgets)
                .onDelete(perform: deleteWidgets)

                Button {
                    showAddWidget = true
                } label: {
                    Label("添加模块", systemImage: "plus")
                        .foregroundStyle(RexTheme.accent)
                }
            } header: {
                HStack {
                    Text("「\(activeHome.name)」的模块")
                    Spacer()
                    if activeHome.isBuiltIn {
                        Text("内置首页仅本机可编辑")
                            .font(.caption2)
                            .foregroundStyle(RexTheme.textTertiary)
                    }
                }
            } footer: {
                Text("点右上角「编辑」可拖动排序或删除；关闭开关可临时隐藏模块。")
            }

            Section("分享") {
                NavigationLink {
                    HomeShareExportView()
                } label: {
                    RexSettingRow(systemImage: "square.and.arrow.up", title: "分享当前首页", subtitle: "通过局域网把首页布局发送到附近设备")
                }
                NavigationLink {
                    HomeSharingImportView()
                } label: {
                    RexSettingRow(systemImage: "square.and.arrow.down", title: "从附近设备导入", subtitle: "发现同一 Wi-Fi 下正在分享的 Rex 设备")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(RexTheme.background)
        .navigationTitle("首页编辑")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                EditButton()
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAddWidget = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showAddWidget) {
            AddHomeWidgetView()
        }
        .alert("新建首页", isPresented: $showNewHomeAlert) {
            TextField("首页名称", text: $newHomeName)
            Button("创建") {
                let config = store.createHome(name: newHomeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "新首页" : newHomeName)
                switchHome(config)
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("新首页会从基础模块开始，可自由增删。")
        }
        .alert("重命名首页", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("首页名称", text: $renameName)
            Button("保存") {
                if var target = renameTarget {
                    target.name = renameName.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.updateHome(target)
                }
                renameTarget = nil
            }
            Button("取消", role: .cancel) { renameTarget = nil }
        }
    }

    private func switchHome(_ config: HomeConfiguration) {
        guard var env = store.activeEnvironment else { return }
        env.homeID = config.id
        store.updateEnvironment(env)
        RexHaptics.selection()
    }

    private func toggle(_ widget: HomeWidget) {
        var config = activeHome
        guard let idx = config.widgets.firstIndex(where: { $0.id == widget.id }) else { return }
        config.widgets[idx].isEnabled.toggle()
        store.updateHome(config)
    }

    private func moveWidgets(from offsets: IndexSet, to destination: Int) {
        var config = activeHome
        config.widgets.move(fromOffsets: offsets, toOffset: destination)
        store.updateHome(config)
    }

    private func deleteWidgets(at offsets: IndexSet) {
        var config = activeHome
        config.widgets.remove(atOffsets: offsets)
        store.updateHome(config)
    }
}

private struct HomeWidgetRow: View {
    let widget: HomeWidget
    let onToggle: () -> Void
    @EnvironmentObject private var store: RexStore

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: widget.kind.symbolName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(RexTheme.accent)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(RexTheme.accent.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(widget.resolvedTitle(store: store))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(RexTheme.textPrimary)
                Text(detailText)
                    .font(.caption)
                    .foregroundStyle(RexTheme.textSecondary)
            }
            Spacer(minLength: 8)
            Button(action: onToggle) {
                Image(systemName: widget.isEnabled ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(widget.isEnabled ? RexTheme.accent : RexTheme.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .listRowBackground(RexTheme.cardBackground.opacity(0.6))
    }

    private var detailText: String {
        switch widget.kind {
        case .scriptFunction:
            return "脚本模块 · \(widget.moduleID ?? "")"
        case .libraryShelf:
            return "资源库 · \(store.library(id: widget.libraryID)?.name ?? "未选择")"
        default:
            return widget.kind.label
        }
    }
}

struct AddHomeWidgetView: View {
    @EnvironmentObject private var store: RexStore
    @Environment(\.dismiss) private var dismiss

    @State private var kind: HomeWidgetKind = .continueWatching
    @State private var title = ""
    @State private var selectedLibraryID: String?
    @State private var selectedModuleID: String?
    @State private var selectedFunctionID: String?

    private var enabledModules: [InstalledModule] {
        store.modules.filter { $0.enabled && !$0.isDanmuModule }
    }

    private var functions: [ModuleFunction] {
        guard let module = store.module(id: selectedModuleID) else { return [] }
        return module.metadata?.modules ?? []
    }

    private var canAdd: Bool {
        switch kind {
        case .libraryShelf: return selectedLibraryID != nil
        case .scriptFunction: return selectedModuleID != nil && selectedFunctionID != nil
        default: return true
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("类型") {
                    Picker("模块类型", selection: $kind) {
                        ForEach(HomeWidgetKind.allCases) { item in
                            Label(item.label, systemImage: item.symbolName).tag(item)
                        }
                    }
                }

                if kind == .libraryShelf {
                    Section("选择资源库") {
                        if store.libraries.isEmpty {
                            Text("还没有资源库，请先在「资源库」中添加。")
                                .foregroundStyle(RexTheme.textSecondary)
                        } else {
                            Picker("资源库", selection: $selectedLibraryID) {
                                ForEach(store.libraries) { library in
                                    Text(library.name).tag(Optional(library.id))
                                }
                            }
                        }
                    }
                }

                if kind == .scriptFunction {
                    Section("脚本模块") {
                        if enabledModules.isEmpty {
                            Text("暂无可用模块，请先在「我的 → 模块」里安装或启用模块。")
                                .foregroundStyle(RexTheme.textSecondary)
                        } else {
                            Picker("模块", selection: $selectedModuleID) {
                                Text("选择模块").tag(String?.none)
                                ForEach(enabledModules) { module in
                                    Text(module.title).tag(Optional(module.id))
                                }
                            }
                            .onChange(of: selectedModuleID) { _ in
                                selectedFunctionID = functions.first?.id
                            }

                            if !functions.isEmpty {
                                Picker("内容", selection: $selectedFunctionID) {
                                    Text("选择内容").tag(String?.none)
                                    ForEach(functions, id: \.id) { fn in
                                        Text(fn.title ?? fn.functionName).tag(Optional(fn.id))
                                    }
                                }
                            }
                        }
                    }
                }

                Section("显示标题") {
                    TextField("留空则使用默认标题", text: $title)
                }
            }
            .navigationTitle("添加首页模块")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        addWidget()
                        dismiss()
                    }
                    .disabled(!canAdd)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func addWidget() {
        var widget = HomeWidget(kind: kind, title: title.trimmingCharacters(in: .whitespacesAndNewlines))
        switch kind {
        case .libraryShelf:
            widget.libraryID = selectedLibraryID
        case .scriptFunction:
            widget.moduleID = selectedModuleID
            widget.functionID = selectedFunctionID
        default:
            break
        }
        var config = store.activeHome
        config.widgets.append(widget)
        store.updateHome(config)
        RexHaptics.success()
    }
}
