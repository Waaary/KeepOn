import SwiftUI

enum Theme {
    static let teal = Color(red: 0.16, green: 0.78, blue: 0.74)
    static let blue = Color(red: 0.18, green: 0.45, blue: 0.93)
    static let warn = Color(red: 0.95, green: 0.66, blue: 0.20)
    static let danger = Color(red: 0.93, green: 0.35, blue: 0.35)

    static let gradient = LinearGradient(
        colors: [teal, blue],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let panelWidth: CGFloat = 328
}

/// 左上角的图标：合上盖子的笔记本，指示灯亮着，两侧还在发信号。
/// 和 App 图标同一套画法，矢量绘制，任何尺寸都清楚。
struct BrandMark: View {
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(Color(red: 0.14, green: 0.14, blue: 0.15))

            VStack(spacing: size * 0.022) {
                RoundedRectangle(cornerRadius: size * 0.045, style: .continuous)
                    .fill(Color.white)
                    .frame(width: size * 0.40, height: size * 0.22)
                RoundedRectangle(cornerRadius: size * 0.02, style: .continuous)
                    .fill(Color.white.opacity(0.82))
                    .frame(width: size * 0.48, height: size * 0.045)
            }
            .offset(y: -size * 0.02)

            Circle()
                .fill(Theme.teal)
                .frame(width: size * 0.05, height: size * 0.05)
                .offset(y: size * 0.101)

            WaveArcs()
                .stroke(Theme.teal, style: StrokeStyle(lineWidth: max(1, size * 0.04), lineCap: .round))
                .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
    }
}

/// 两侧各两道弧形波纹。
/// 不用 addArc（顺/逆时针的语义在不同坐标系里容易画成整圈），直接按角度取点。
private struct WaveArcs: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let unit = min(rect.width, rect.height)
        let halfSpan = 26.0

        for factor in [0.36, 0.44] {
            let radius = unit * factor
            for mid in [0.0, 180.0] {
                var angle = mid - halfSpan
                var started = false
                while angle <= mid + halfSpan {
                    let rad = angle * .pi / 180
                    let point = CGPoint(
                        x: center.x + radius * cos(rad),
                        y: center.y + radius * sin(rad)
                    )
                    if started {
                        path.addLine(to: point)
                    } else {
                        path.move(to: point)
                        started = true
                    }
                    angle += 2
                }
            }
        }
        return path
    }
}

struct StatusPill: View {
    let active: Bool
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(active ? Theme.teal : Color.secondary.opacity(0.5))
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 11, weight: .medium))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule().fill(active ? Theme.teal.opacity(0.16) : Color.primary.opacity(0.06))
        )
        .foregroundStyle(active ? Theme.teal : Color.secondary)
    }
}

struct MetricCell: View {
    let title: String
    let value: String
    var highlight: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(highlight ? Theme.warn : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .tracking(0.6)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var enabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(enabled ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.primary.opacity(0.08)))
            )
            .foregroundStyle(enabled ? Color.white : Color.secondary)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed ? 0.995 : 1)
    }
}

struct DangerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.danger.opacity(configuration.isPressed ? 0.20 : 0.12))
            )
            .foregroundStyle(Theme.danger)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Theme.danger.opacity(0.28), lineWidth: 1)
            )
    }
}

struct GhostButtonStyle: ButtonStyle {
    var tint: Color = .secondary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0.06))
            )
            .foregroundStyle(tint)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            )
    }
}
