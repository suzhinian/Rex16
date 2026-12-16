import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var store: RexStore
    @State private var showAddLibrary = false

    private var libraries: [Library] {
        store.librariesInActiveEnvironment()
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                header
                if libraries.isEmpty {
                    RexEmptyStateView(
                        systemImage: "rectangle.stack.badge.plus",
                        title: "还没有资源库",
                        message: "添加 Emby、WebDAV、SMB、网盘或本地文件夹，开始建立你的媒体库。",
                        actionTitle: "添加资源库"
                    ) {
                        showAddLibrary = true
                    }
                    .padding(.top, 40)
                } else {
                    ForEach(libraries) { library in
                        LibraryCard(library: library)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 32)
        }
        .background(RexTheme.background.ignoresSafeArea())
        .navigationBarHidden(true)
        .sheet(isPresented: $showAddLibrary) {
            AddLibraryView()
        }
        .onReceive(NotificationCenter.default.publisher(for: .rexOpenSearch)) { _ in
            // 搜索入口由根视图切换 Tab，这里无需额外处理。
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("资源库")
                    .font(.system(size: 32, weight: .heavy))
                    .foregroundStyle(RexTheme.textPrimary)
                Text("\(libraries.count) 个来源 · \(libraries.reduce(0) { $0 + $1.itemCount }) 部作品")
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
            Button {
                showAddLibrary = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(RexTheme.accent))
            }
            .buttonStyle(.plain)
        }
    }
}

private struct LibraryCard: View {
    @EnvironmentObject private var store: RexStore
    let library: Library
    @State private var showEdit = false
    @State private var showDeleteConfirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink {
                LibraryDetailView(library: library, parentID: library.id, folderTitle: library.name)
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(RexTheme.accent.opacity(0.15))
                            .frame(width: 52, height: 52)
                        Image(systemName: library.kind.symbolName)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(RexTheme.accent)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(library.name)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(RexTheme.textPrimary)
                        Text(library.addressLabel)
                            .font(.caption)
                            .foregroundStyle(RexTheme.textSecondary)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Text("\(library.itemCount) 部作品")
                            Text("·")
                            Text(library.status.label)
                                .foregroundStyle(statusColor)
                        }
                        .font(.caption2)
                        .foregroundStyle(RexTheme.textTertiary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(RexTheme.textTertiary)
                }
            }
            .buttonStyle(.plain)

            if let error = library.lastError, !error.isEmpty {
                RexBanner(text: error, style: .error)
            }

            HStack(spacing: 10) {
                Button {
                    Task { @MainActor in
                        await LibraryActions.scan(library: library, store: store)
                    }
                } label: {
                    if library.status == .scanning {
                        HStack(spacing: 6) {
                            ProgressView().scaleEffect(0.8)
                            Text("扫描中")
                        }
                    } else {
                        Label("重新扫描", systemImage: "arrow.clockwise")
                    }
                }
                .buttonStyle(RexSecondaryButtonStyle())
                .disabled(library.status == .scanning)

                Button {
                    showEdit = true
                } label: {
                    Label("编辑", systemImage: "pencil")
                }
                .buttonStyle(RexSecondaryButtonStyle())

                Spacer(minLength: 0)

                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(RexTheme.danger)
                        .frame(width: 36, height: 36)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(RexTheme.danger.opacity(0.12)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .rexCardBackground(cornerRadius: 18)
        .sheet(isPresented: $showEdit) {
            AddLibraryView(editingLibrary: library)
        }
        .confirmationDialog("删除资源库「\(library.name)」？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除资源库及本地索引", role: .destructive) {
                LibraryActions.deleteLibrary(library, store: store)
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("只会删除本机连接配置与扫描索引，不会删除网盘或服务器上的文件。")
        }
    }

    private var statusColor: Color {
        switch library.status {
        case .ready: return RexTheme.success
        case .failed, .needsAuth: return RexTheme.danger
        case .scanning: return RexTheme.accent
        case .idle: return RexTheme.textTertiary
        }
    }
}
