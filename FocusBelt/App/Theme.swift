import SwiftUI

/// Same tokens as the Android Focus Belt and the dashboard: ember on warm black.
enum Theme {
    static let ember = Color(red: 1.0, green: 0.478, blue: 0.0)
    static let gold = Color(red: 1.0, green: 0.71, blue: 0.28)
    static let deep = Color(red: 0.55, green: 0.16, blue: 0.0)
    static let bg = Color(red: 0.039, green: 0.035, blue: 0.031)
    static let text = Color(red: 0.95, green: 0.93, blue: 0.9)
    static let dim = Color.white.opacity(0.58)
    static let faint = Color.white.opacity(0.36)
    static let warn = Color(red: 1.0, green: 0.42, blue: 0.38)
    static let ok = Color(red: 0.45, green: 0.85, blue: 0.55)
}

struct Card<Content: View>: View {
    private let content: Content
    private let tint: Color?
    init(tint: Color? = nil, @ViewBuilder _ content: () -> Content) {
        self.tint = tint
        self.content = content()
    }

    var body: some View {
        let base = tint ?? .white
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(base.opacity(tint == nil ? 0.055 : 0.1)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(base.opacity(tint == nil ? 0.085 : 0.4), lineWidth: 1))
    }
}

struct Eyebrow: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .semibold))
            .tracking(1.3)
            .foregroundStyle(Theme.faint)
    }
}

struct EmberButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(
                Capsule().fill(LinearGradient(colors: [Theme.gold, Theme.ember], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .opacity(enabled ? 1 : 0.3)
            )
            .shadow(color: Theme.ember.opacity(enabled ? 0.35 : 0), radius: 18, y: 6)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 16)
            .frame(minHeight: 42)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.16 : 0.09)))
    }
}

struct StepRow: View {
    let done: Bool
    let title: String
    let detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 22))
                .foregroundStyle(done ? Theme.ember : Theme.faint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                Text(detail).font(.system(size: 14)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

enum Fmt {
    static func until(_ d: Date) -> String {
        d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    static func left(_ d: Date, now: Date = Date()) -> String {
        let s = max(0, Int(d.timeIntervalSince(now)))
        let days = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        if days > 0 { return "\(days) d \(h) h left" }
        if h > 0 { return "\(h) h \(m) min left" }
        return "\(max(m, 1)) min left"
    }
}
