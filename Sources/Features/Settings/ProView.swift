import SwiftUI
import StoreKit

struct ProView: View {
    @EnvironmentObject private var store: RexStore

    private let productIDs = [
        "tv.rexnow.app.rebuild.pro.monthly",
        "tv.rexnow.app.rebuild.pro.yearly",
        "tv.rexnow.app.rebuild.pro.lifetime"
    ]

    @State private var products: [Product] = []
    @State private var isLoading = true
    @State private var isPurchasing = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?

    private struct ProFeature: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let detail: String
    }

    private let features: [ProFeature] = [
        ProFeature(id: "env", symbol: "square.stack.3d.up", title: "无限观影环境", detail: "免费版支持 1 个观影环境，PRO 可创建和复制更多环境。"),
        ProFeature(id: "lib", symbol: "rectangle.stack.badge.plus", title: "无限资源库", detail: "免费版支持 1 个资源库，PRO 可添加任意数量的来源。"),
        ProFeature(id: "ai", symbol: "sparkles", title: "AI 字幕与翻译", detail: "语音转字幕、AI 字幕翻译与不限量 token 用量。"),
        ProFeature(id: "play", symbol: "play.rectangle.on.rectangle", title: "每日播放不限次", detail: "免费版每日 3 次播放上限，PRO 可继续播放。"),
        ProFeature(id: "drivemby", symbol: "crown", title: "Drivemby 赠送", detail: "PRO 用户绑定邮箱可激活 Drivemby VIP。")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                hero
                featureList
                productSection
                if let errorMessage {
                    RexBanner(text: errorMessage, style: .error)
                }
                if let statusMessage {
                    RexBanner(text: statusMessage, style: .success)
                }
                Button("恢复购买") {
                    restorePurchases()
                }
                .buttonStyle(RexSecondaryButtonStyle())
                .frame(maxWidth: .infinity)

                localDebugSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 36)
        }
        .background(RexTheme.background.ignoresSafeArea())
        .navigationTitle("PRO 与授权")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loadProducts()
            await refreshEntitlements()
        }
    }

    private var hero: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(RexTheme.accent.opacity(0.18))
                    .frame(width: 84, height: 84)
                Image(systemName: "crown.fill")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(RexTheme.accent)
            }
            Text(store.settings.isPro ? "PRO 已解锁" : "升级 Rex PRO")
                .font(.system(size: 24, weight: .heavy))
                .foregroundStyle(RexTheme.textPrimary)
            Text(store.settings.isPro ? "感谢支持，所有 PRO 功能已在本机启用。" : "解锁全部观影环境、资源库与 AI 字幕能力。")
                .font(.subheadline)
                .foregroundStyle(RexTheme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .rexCardBackground(cornerRadius: 20)
    }

    private var featureList: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(features) { feature in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: feature.symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(RexTheme.accent)
                        .frame(width: 30, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(RexTheme.accent.opacity(0.14)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(feature.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(RexTheme.textPrimary)
                        Text(feature.detail)
                            .font(.caption)
                            .foregroundStyle(RexTheme.textSecondary)
                    }
                }
            }
        }
        .padding(16)
        .rexCardBackground(cornerRadius: 18)
    }

    @ViewBuilder
    private var productSection: some View {
        if isLoading {
            HStack(spacing: 10) {
                ProgressView()
                Text("正在获取商品信息…")
                    .font(.footnote)
                    .foregroundStyle(RexTheme.textSecondary)
            }
            .padding(.horizontal, 4)
        } else if products.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("StoreKit 商品尚未配置")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(RexTheme.textPrimary)
                Text("当前工程的 StoreKit 商品 ID：\(productIDs.joined(separator: "、"))。在 App Store Connect 或本地 StoreKit Configuration 中配置后即可购买；也可以先在下方用本地调试开关验证 PRO 功能。")
                    .font(.caption)
                    .foregroundStyle(RexTheme.textSecondary)
            }
            .padding(14)
            .rexCardBackground(cornerRadius: 16)
        } else {
            VStack(spacing: 10) {
                ForEach(products, id: \.id) { product in
                    Button {
                        purchase(product)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(product.displayName)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(RexTheme.textPrimary)
                                Text(product.description)
                                    .font(.caption)
                                    .foregroundStyle(RexTheme.textSecondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Text(product.displayPrice)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(RexTheme.accent)
                        }
                        .padding(14)
                        .rexCardBackground(cornerRadius: 14)
                    }
                    .buttonStyle(.plain)
                    .disabled(isPurchasing)
                }
            }
        }
    }

    private var localDebugSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("本地调试")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(RexTheme.textTertiary)
            Toggle("本机调试解锁 PRO", isOn: Binding(
                get: { store.settings.isPro },
                set: { newValue in
                    store.updateSettings { $0.isPro = newValue }
                    statusMessage = newValue ? "已在本机启用 PRO（调试）" : "已关闭本机 PRO（调试）"
                }
            ))
            Text("仅用于没有 StoreKit 配置的开发环境，不会产生真实购买。")
                .font(.caption2)
                .foregroundStyle(RexTheme.textTertiary)
        }
        .padding(14)
        .rexCardBackground(cornerRadius: 14)
    }

    // MARK: - StoreKit

    private func loadProducts() async {
        await MainActor.run {
            isLoading = true
            errorMessage = nil
        }
        do {
            let loaded = try await Product.products(for: productIDs)
            await MainActor.run {
                products = loaded.sorted { a, b in
                    let order = ["monthly", "yearly", "lifetime"]
                    let ai = order.firstIndex { a.id.hasSuffix($0) } ?? 99
                    let bi = order.firstIndex { b.id.hasSuffix($0) } ?? 99
                    return ai < bi
                }
                isLoading = false
            }
        } catch {
            await MainActor.run {
                isLoading = false
                errorMessage = "获取商品失败：\(error.localizedDescription)"
            }
        }
    }

    private func purchase(_ product: Product) {
        guard !isPurchasing else { return }
        isPurchasing = true
        errorMessage = nil
        Task {
            do {
                let result = try await product.purchase()
                switch result {
                case .success(let verification):
                    switch verification {
                    case .verified(let transaction):
                        await transaction.finish()
                        await MainActor.run {
                            isPurchasing = false
                            store.updateSettings { $0.isPro = true }
                            statusMessage = "购买成功，PRO 已解锁"
                            RexHaptics.success()
                        }
                    case .unverified(_, let error):
                        await MainActor.run {
                            isPurchasing = false
                            errorMessage = "交易校验失败：\(error.localizedDescription)"
                        }
                    }
                case .userCancelled:
                    await MainActor.run { isPurchasing = false }
                case .pending:
                    await MainActor.run {
                        isPurchasing = false
                        statusMessage = "购买正在等待确认"
                    }
                @unknown default:
                    await MainActor.run { isPurchasing = false }
                }
            } catch {
                await MainActor.run {
                    isPurchasing = false
                    errorMessage = "购买失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func restorePurchases() {
        Task {
            do {
                try await AppStore.sync()
                await refreshEntitlements()
            } catch {
                await MainActor.run {
                    errorMessage = "恢复购买失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func refreshEntitlements() async {
        var unlocked = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, productIDs.contains(transaction.productID) {
                unlocked = true
            }
        }
        await MainActor.run {
            if unlocked, !store.settings.isPro {
                store.updateSettings { $0.isPro = true }
                statusMessage = "已通过 App Store 恢复 PRO 授权"
            }
        }
    }
}
