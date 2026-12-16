import SwiftUI

struct DanmuOverlayView: View {
    let comments: [DanmuComment]
    let currentTime: TimeInterval
    var opacity: Double = 0.9
    var fontSize: Double = 16

    private struct ActiveDanmu: Identifiable {
        let id: String
        let offset: Int
        let comment: DanmuComment
    }

    private var activeItems: [ActiveDanmu] {
        var result: [ActiveDanmu] = []
        for (index, comment) in comments.enumerated() {
            if comment.time <= currentTime && currentTime - comment.time < 7.0 {
                result.append(ActiveDanmu(id: comment.id, offset: index, comment: comment))
                if result.count >= 36 { break }
            }
        }
        return result
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(activeItems) { entry in
                    Text(entry.comment.text)
                        .font(.system(size: fontSize, weight: .semibold))
                        .foregroundStyle(RexTheme.color(hex: entry.comment.colorHex))
                        .shadow(color: .black.opacity(0.85), radius: 2, x: 0, y: 1)
                        .lineLimit(1)
                        .fixedSize()
                        .offset(
                            x: xOffset(for: entry.comment, width: geo.size.width),
                            y: yOffset(for: entry.offset, height: geo.size.height)
                        )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
        }
        .opacity(opacity)
        .allowsHitTesting(false)
    }

    private func xOffset(for comment: DanmuComment, width: CGFloat) -> CGFloat {
        let elapsed = max(0, currentTime - comment.time)
        let speed = width / 6.0
        return width - CGFloat(elapsed) * speed
    }

    private func yOffset(for index: Int, height: CGFloat) -> CGFloat {
        let laneCount = 7
        let lane = index % laneCount
        let usableHeight = max(120, min(height * 0.55, 320))
        let step = usableHeight / CGFloat(laneCount)
        return 16 + CGFloat(lane) * step
    }
}

struct SubtitleTextOverlay: View {
    let text: String
    let fontSize: Double
    let colorHex: String
    let outline: Bool
    let backgroundOpacity: Double

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(RexTheme.color(hex: colorHex))
            .multilineTextAlignment(.center)
            .shadow(color: outline ? .black.opacity(0.95) : .clear, radius: 2, x: 0, y: 1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.black.opacity(backgroundOpacity))
            )
            .padding(.horizontal, 24)
    }
}
