import SwiftUI

// The large navigation tiles already supply their own background and padding.
struct InkChoice: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(InkPress(down: configuration.isPressed, surface: .tile))
    }
}

struct InkPress: ViewModifier {
    enum Surface { case regular, large, tile }
    let down: Bool
    let surface: Surface
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burst: UUID?

    func body(content: Content) -> some View {
        let pressed = down && enabled
        let amount: CGFloat = reduceMotion ? 0 : InkMotion.buttonIntensity
        let travel: CGFloat = pressed ? amount : 0
        let tile = surface == .tile
        let small = surface == .regular
        let shape = RoundedRectangle(cornerRadius: tile ? 11 : small ? 6 : 8)
        let response: Animation = pressed ? .easeOut(duration: 0.055)
            : .spring(duration: InkMotion.buttonDuration, bounce: 0.56)
        let scaleX: CGFloat = 1 - travel * (tile ? 0.045 : 0.085)
        let scaleY: CGFloat = 1 - travel * (tile ? 0.09 : small ? 0.16 : 0.22)
        let drop: CGFloat = travel * (small ? 2 : 3.5)

        // Keep the hit region still. AppKit owns tracking, cancellation and activation.
        content
            .overlay { if pressed { shape.fill(Ink.text.opacity(tile ? 0.09 : 0.22)) } }
            .animation(reduceMotion ? nil : response) { face in
                face.scaleEffect(x: scaleX, y: scaleY).offset(y: drop)
            }
            .overlay {
                if let burst, enabled, amount > 0 {
                    ClickBurst(surface: surface, amount: amount) {
                        if self.burst == burst { self.burst = nil }
                    }
                    .id(burst)
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .contentShape(shape)
            .onChange(of: pressed) { _, pressed in
                // Start on contact so even a button that opens a new screen responds.
                if pressed && amount > 0 { burst = UUID() }
            }
    }
}

private struct ClickBurst: View {
    let surface: InkPress.Surface
    let amount: CGFloat
    let finish: () -> Void
    @State private var progress: CGFloat = 0

    var body: some View {
        Sparks(progress: progress, surface: surface, amount: amount)
            .onAppear {
                withAnimation(.linear(duration: InkMotion.buttonDuration * (surface == .regular ? 0.8 : 1))) {
                    progress = 1
                } completion: {
                    finish()
                }
            }
    }
}

// Draw only during the burst. Its expanded canvas is an overlay, so controls
// in a list can neither change their spacing nor push their neighbours around.
private struct Sparks: View, Animatable {
    var progress: CGFloat
    let surface: InkPress.Surface
    let amount: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let bleed: CGFloat = 32
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: bleed, dy: bleed)
            let t = progress
            let distance = 1 - pow(1 - t, 3)
            let small = surface == .regular
            let power = amount * (small ? 0.66 : 1)
            let radius = power * min(1, 0.45 + t * 4) * (1 - t * t)
            if !small && t < 0.6 {
                let spread = 9 * distance * power
                let ring = RoundedRectangle(cornerRadius: (surface == .tile ? 11 : 8) + spread)
                context.stroke(ring.path(in: rect.insetBy(dx: -spread, dy: -spread)),
                               with: .color(Ink.pink.opacity(0.85 * (1 - Double(t) / 0.6))), lineWidth: 2 * power)
            }
            context.opacity = min(1, (1 - t) * 2.2)
            // Each corner has a different little constellation.
            for side: CGFloat in [-1, 1] {
                let right = side > 0
                let x = right ? rect.maxX : rect.minX
                let y = right ? rect.minY : rect.maxY
                let travel = distance * power
                let star = CGPoint(x: x + side * (small ? 4 * travel - 6 : 10 * travel - 3),
                                   y: y - side * (15 * travel + 2))
                let r = (right ? 9 : 6.5) * radius
                var local = context
                local.translateBy(x: star.x, y: star.y)
                local.rotate(by: .degrees(side * (52 * t - 8)))
                var sparkle = Path()
                sparkle.move(to: CGPoint(x: 0, y: -r))
                for p in [CGPoint(x: r * 0.8, y: 0), CGPoint(x: 0, y: r),
                          CGPoint(x: -r * 0.8, y: 0), CGPoint(x: 0, y: -r)] {
                    sparkle.addQuadCurve(to: p, control: .zero)
                }
                local.fill(sparkle, with: .color(right ? Ink.text : Ink.pink))

                let dash = CGPoint(x: x - side * min(rect.width * 0.33, 16),
                                   y: y - side * (4 + 11 * travel))
                let length = radius * 4.5
                var ray = Path()
                ray.move(to: CGPoint(x: dash.x - length * 0.4, y: dash.y + length))
                ray.addLine(to: CGPoint(x: dash.x + length * 0.4, y: dash.y - length))
                context.stroke(ray, with: .color(right ? Ink.pink : Ink.text),
                               style: StrokeStyle(lineWidth: 3 * radius, lineCap: .round))
                if !small {
                    let dot = CGPoint(x: x + side * (3 + 10 * travel), y: y + side * 3)
                    let d = 2.7 * radius
                    context.fill(Path(ellipseIn: CGRect(x: dot.x - d, y: dot.y - d, width: d * 2, height: d * 2)),
                                 with: .color(Ink.pink))
                }
            }
        }
        .padding(-bleed)
    }
}
