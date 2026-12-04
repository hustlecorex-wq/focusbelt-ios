import SwiftUI

/// The guardian orb, drawn natively: a slow breathing ember core inside a turning halo. Warm when
/// Focus Belt is holding, grey when it is not.
struct Orb: View {
    var active: Bool
    var size: CGFloat = 200

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            orb(t: t)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func orb(t: Double) -> some View {
        let breathe = 1 + 0.045 * sin(t * 2 * .pi / 5.5)
        let a = active ? Theme.ember : Color(white: 0.45)
        let b = active ? Theme.gold : Color(white: 0.7)
        let c = active ? Theme.deep : Color(white: 0.18)
        let core = size * 0.7
        return ZStack {
            Circle()
                .fill(RadialGradient(colors: [a.opacity(0.5), .clear], center: .center, startRadius: 0, endRadius: size * 0.7))
                .frame(width: size * 1.5, height: size * 1.5)
                .scaleEffect(breathe * 1.05)
                .blur(radius: 24)
            Circle()
                .fill(AngularGradient(colors: [a, b, c, a, b, a], center: .center, angle: .degrees(t * 24)))
                .frame(width: size * 0.92, height: size * 0.92)
                .blur(radius: 16)
                .opacity(0.85)
            Circle()
                .fill(RadialGradient(colors: [Color.white.opacity(0.95), b, a, c],
                                     center: UnitPoint(x: 0.36 + 0.04 * sin(t / 3), y: 0.3),
                                     startRadius: 1, endRadius: size * 0.52))
                .frame(width: core, height: core)
                .scaleEffect(breathe)
                .shadow(color: a.opacity(0.6), radius: 30)
            Circle()
                .stroke(LinearGradient(colors: [Color.white.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom), lineWidth: 1.2)
                .frame(width: core, height: core)
                .scaleEffect(breathe)
        }
    }
}
