import SwiftUI

enum JunkTheme {
    static let ink = Color(red: 0.035, green: 0.055, blue: 0.075)
    static let surface = Color(red: 0.075, green: 0.105, blue: 0.125)
    static let raised = Color(red: 0.105, green: 0.14, blue: 0.16)
    static let mint = Color(red: 0.33, green: 0.9, blue: 0.72)
    static let coral = Color(red: 1, green: 0.43, blue: 0.36)
    static let sky = Color(red: 0.37, green: 0.72, blue: 1)
    /// Missing details, not an error (Brand: Amber #E3B341).
    static let amber = Color(red: 0.89, green: 0.70, blue: 0.25)
    static let text = Color.white
    static let secondaryText = Color.white.opacity(0.64)
    static let line = Color.white.opacity(0.1)

    static let background = LinearGradient(
        colors: [ink, Color(red: 0.025, green: 0.075, blue: 0.085), ink],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

struct JunkBackground: View {
    var body: some View {
        ZStack {
            JunkTheme.background
            Circle()
                .fill(JunkTheme.mint.opacity(0.09))
                .frame(width: 280, height: 280)
                .blur(radius: 2)
                .offset(x: 170, y: -330)
            Circle()
                .fill(JunkTheme.sky.opacity(0.06))
                .frame(width: 220, height: 220)
                .offset(x: -160, y: 310)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct JunkCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(JunkTheme.surface.opacity(0.94))
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(JunkTheme.line, lineWidth: 1)
                    }
            )
    }
}

struct JunkHeroArtwork: View {
    var compact = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(JunkTheme.mint.opacity(0.12), lineWidth: 18)
            Circle()
                .stroke(JunkTheme.mint.opacity(0.25), lineWidth: 2)
                .padding(16)
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: compact ? 42 : 58, weight: .semibold))
                .foregroundStyle(JunkTheme.mint)
                .shadow(color: JunkTheme.mint.opacity(0.35), radius: 18)
            messageBubble(symbol: "phone.down.fill", color: JunkTheme.coral)
                .offset(x: compact ? -47 : -67, y: compact ? -32 : -44)
            messageBubble(symbol: "message.fill", color: JunkTheme.sky)
                .offset(x: compact ? 49 : 70, y: compact ? 31 : 45)
        }
        .frame(width: compact ? 118 : 168, height: compact ? 118 : 168)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A shield protecting you from unwanted calls and messages")
    }

    private func messageBubble(symbol: String, color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: compact ? 13 : 17, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: compact ? 33 : 42, height: compact ? 33 : 42)
            .background(Circle().fill(color))
            .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 1))
            .shadow(color: color.opacity(0.35), radius: 10, y: 5)
    }
}

struct Eyebrow: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.bold))
            .tracking(1.6)
            .foregroundStyle(JunkTheme.mint)
    }
}

struct PrimaryButtonLabel: View {
    let title: String
    let icon: String

    var body: some View {
        Label(title, systemImage: icon)
            .font(.headline)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .foregroundStyle(JunkTheme.ink)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(JunkTheme.mint)
                    .shadow(color: JunkTheme.mint.opacity(0.24), radius: 16, y: 8)
            )
    }
}

struct StatusPill: View {
    let text: String
    var color = JunkTheme.mint

    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.bold))
            .tracking(0.8)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(color.opacity(0.12)))
    }
}

struct FeatureRow: View {
    let number: String
    let title: String
    let detail: String
    let icon: String
    var color = JunkTheme.mint

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(color.opacity(0.13))
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(color)
            }
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(number)
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(color)
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(JunkTheme.text)
                }
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct LabeledInput<Content: View>: View {
    let title: String
    let icon: String
    let content: Content

    init(_ title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(JunkTheme.secondaryText)
            content
                .font(.body)
                .foregroundStyle(JunkTheme.text)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(JunkTheme.raised)
                        .overlay {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .stroke(JunkTheme.line, lineWidth: 1)
                        }
                )
        }
    }
}

struct SiteKingsMark: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "crown.fill")
            Text("BY SITEKINGS")
        }
        .font(.caption2.weight(.bold))
        .tracking(1.2)
        .foregroundStyle(JunkTheme.secondaryText)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityLabel("By SITEKINGS")
    }
}

extension View {
    func junkNavigationStyle() -> some View {
        self
            .toolbarBackground(JunkTheme.ink.opacity(0.96), for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}
