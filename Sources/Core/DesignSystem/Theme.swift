import SwiftUI
import UIKit

enum RexTheme {
    static let accent = Color(red: 0.95, green: 0.76, blue: 0.30)
    static let accentSoft = Color(red: 0.95, green: 0.76, blue: 0.30).opacity(0.18)
    static let background = Color(red: 0.055, green: 0.060, blue: 0.075)
    static let elevatedBackground = Color(red: 0.085, green: 0.090, blue: 0.110)
    static let cardBackground = Color(red: 0.11, green: 0.115, blue: 0.14)
    static let separator = Color.white.opacity(0.08)
    static let textPrimary = Color.white.opacity(0.95)
    static let textSecondary = Color.white.opacity(0.62)
    static let textTertiary = Color.white.opacity(0.38)
    static let danger = Color(red: 0.95, green: 0.35, blue: 0.35)
    static let success = Color(red: 0.35, green: 0.82, blue: 0.55)

    static func color(hex: String) -> Color {
        Color(uiColor: uiColor(hex: hex) ?? .white)
    }

    static func uiColor(hex: String) -> UIColor? {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let rgb = UInt32(value, radix: 16) else { return nil }
        return UIColor(
            red: CGFloat((rgb >> 16) & 0xFF) / 255.0,
            green: CGFloat((rgb >> 8) & 0xFF) / 255.0,
            blue: CGFloat(rgb & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}

struct RexPrimaryButtonStyle: ButtonStyle {
    var isEnabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color.black.opacity(isEnabled ? 1 : 0.5))
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(RexTheme.accent.opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4))
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct RexSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(RexTheme.textPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.16 : 0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct RexPlainRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.white.opacity(0.06) : Color.clear)
    }
}

// MARK: - 通用组件

struct RexSectionHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    init(title: String, subtitle: String? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(RexTheme.textPrimary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(RexTheme.textSecondary)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 16)
    }
}

extension RexSectionHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

struct RexChip: View {
    let text: String
    var tint: Color = RexTheme.accent

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous).fill(tint.opacity(0.16))
            )
    }
}

struct RexProgressBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18))
                Capsule()
                    .fill(RexTheme.accent)
                    .frame(width: max(0, min(1, progress)) * geo.size.width)
            }
        }
        .frame(height: 3)
    }
}

struct RexRemoteImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill

    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: .easeInOut(duration: 0.18))) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            case .failure:
                placeholder(systemImage: "photo")
            case .empty:
                ZStack {
                    placeholderBackground
                    ProgressView().tint(.white.opacity(0.6))
                }
            @unknown default:
                placeholder(systemImage: "photo")
            }
        }
    }

    private var placeholderBackground: some View {
        Color.white.opacity(0.06)
    }

    private func placeholder(systemImage: String) -> some View {
        ZStack {
            placeholderBackground
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(RexTheme.textTertiary)
        }
    }
}

struct PosterCard: View {
    let title: String
    var subtitle: String = ""
    let imageURL: URL?
    var progress: Double? = nil
    var width: CGFloat = 128
    var badge: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                RexRemoteImage(url: imageURL, contentMode: .fill)
                    .frame(width: width, height: width * 1.5)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                if let badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(RexTheme.accent))
                        .padding(6)
                }
                if let progress, progress > 0.01 {
                    RexProgressBar(progress: progress)
                        .padding(.horizontal, 6)
                        .padding(.bottom, 6)
                }
            }
            .frame(width: width, height: width * 1.5)

            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(RexTheme.textPrimary)
                .lineLimit(2)
                .frame(width: width, alignment: .leading)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(RexTheme.textSecondary)
                    .lineLimit(1)
                    .frame(width: width, alignment: .leading)
            }
        }
        .contentShape(Rectangle())
    }
}

struct PosterCardLink: View {
    let item: MediaItem
    var progress: Double? = nil
    var width: CGFloat = 128

    @EnvironmentObject private var store: RexStore

    var body: some View {
        NavigationLink {
            DetailsView(item: item)
        } label: {
            PosterCard(
                title: item.title,
                subtitle: cardSubtitle,
                imageURL: store.posterURL(for: item),
                progress: progress,
                width: width,
                badge: badge
            )
        }
        .buttonStyle(.plain)
    }

    private var cardSubtitle: String {
        var parts: [String] = []
        if !item.displayYear.isEmpty { parts.append(item.displayYear) }
        if !item.ratingText.isEmpty { parts.append("★ \(item.ratingText)") }
        if let season = item.seasonNumber, let episode = item.episodeNumber {
            parts.append("S\(season) E\(episode)")
        }
        return parts.joined(separator: " · ")
    }

    private var badge: String? {
        if let hdr = item.hdrLabel, !hdr.isEmpty { return hdr }
        if let res = item.resolutionLabel, !res.isEmpty { return res }
        return nil
    }
}

struct RexSettingRow: View {
    let systemImage: String
    let title: String
    var subtitle: String? = nil
    var tint: Color = RexTheme.accent

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(RexTheme.textPrimary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(RexTheme.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 4)
    }
}

struct RexBanner: View {
    enum Style { case info, error, success }
    let text: String
    var style: Style = .info

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: style == .error ? "exclamationmark.triangle.fill" : (style == .success ? "checkmark.circle.fill" : "info.circle.fill"))
                .foregroundStyle(color)
            Text(text)
                .font(.footnote)
                .foregroundStyle(RexTheme.textPrimary)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.12)))
    }

    private var color: Color {
        switch style {
        case .info: return RexTheme.accent
        case .error: return RexTheme.danger
        case .success: return RexTheme.success
        }
    }
}

struct RexTextInput: View {
    let title: String
    @Binding var text: String
    var placeholder: String = ""
    var isSecure: Bool = false
    var keyboard: UIKeyboardType = .default
    var autocapitalization: TextInputAutocapitalization = .never

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(RexTheme.textSecondary)
            Group {
                if isSecure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .textInputAutocapitalization(autocapitalization)
            .autocorrectionDisabled(true)
            .keyboardType(keyboard)
            .foregroundStyle(RexTheme.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
            )
        }
    }
}

struct RexSearchField: View {
    @Binding var text: String
    var placeholder: String = "搜索影片、剧集、演员"

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(RexTheme.textSecondary)
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .foregroundStyle(RexTheme.textPrimary)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(RexTheme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.07))
        )
    }
}

struct RexTagFlow: View {
    let tags: [String]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    RexChip(text: tag, tint: RexTheme.textSecondary)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}
