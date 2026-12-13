import SwiftUI

// Change the palette and installed font choices here. No font files ship in the app.
enum Ink {
    static let pink = color(0xFF2B91)
    static let canvas = Color.black
    static let surface = color(0x202023)
    static let tile = color(0x2B2B2F)
    static let control = color(0x424247)
    static let inspected = color(0x50283E)
    static let track = color(0x626269)
    // Reserve the original spacing between sections without a drawn rule.
    static var gap: some View {
        Color.clear.frame(height: 1).allowsHitTesting(false).accessibilityHidden(true)
    }
    static let text = Color.white
    static let muted = color(0xC0BFC5)
    static let onPink = Color.black
    static let warning = color(0xFF91BF)
    static let spacing: CGFloat = 22
    static let wordmarkWidth: CGFloat = 328

    private static func color(_ hex: Int) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 255) / 255,
              green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }

    static let headingFace = firstFace(["Baskerville-Bold", "Baskerville-SemiBold", "Georgia-Bold"])
    static let nameFace = firstFace(["Baskerville-SemiBold", "Baskerville-Bold", "Georgia-Bold"])
    static let bodyFace = firstFace(["Helvetica", "HelveticaNeue"])
    static let labelFace = firstFace(["Helvetica-Bold", "HelveticaNeue-Medium"])

    private static func firstFace(_ names: [String]) -> String? {
        for name in names {
            if let font = NSFont(name: name, size: 14) { return font.fontName }
        }
        return nil
    }

    static func title(_ size: CGFloat) -> Font {
        if let face = headingFace { return .custom(face, fixedSize: size) }
        return .system(size: size, weight: .bold, design: .serif)
    }

    static func name(_ size: CGFloat = 18) -> Font {
        if let face = nameFace { return .custom(face, fixedSize: size) }
        return .system(size: size, weight: .semibold, design: .serif)
    }

    static func info(_ size: CGFloat = 15) -> Font {
        if let face = bodyFace { return .custom(face, fixedSize: size) }
        return .system(size: size)
    }

    static func label(_ size: CGFloat = 14) -> Font {
        if let face = labelFace { return .custom(face, fixedSize: size) }
        return .system(size: size, weight: .semibold)
    }
}

// Motion belongs to the decoration, never to a list row or its hit target.
enum InkMotion {
    static let intensity: CGFloat = 1
    static let buttonIntensity: CGFloat = 1
    static let buttonDuration = 0.46
    static let duration = 0.32
    static let resultSeconds = 0.95
    static var spring: Animation { .spring(duration: duration, bounce: 0.38) }
}

private struct InkStamp: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false

    func body(content: Content) -> some View {
        let lift = settled || reduceMotion ? 0 : InkMotion.intensity
        content
            .scaleEffect(1 - 0.34 * lift)
            .rotationEffect(.degrees(-9 * lift))
            .offset(y: 3 * lift)
            .onAppear { withAnimation(reduceMotion ? nil : InkMotion.spring) { settled = true } }
    }
}

extension View {
    func inkStamp() -> some View { modifier(InkStamp()) }

    func inkTheme() -> some View {
        font(Ink.info()).foregroundStyle(Ink.text).tint(Ink.pink)
            .buttonStyle(InkButton()).environment(\.colorScheme, .dark).preferredColorScheme(.dark)
    }

    func inkPanel(_ fill: Color = Ink.surface) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: 11))
    }

    func prominent() -> some View {
        buttonStyle(InkButton(primary: true)).controlSize(.large)
    }

    func pinkLabel() -> some View {
        foregroundStyle(Ink.onPink)
            .background(Ink.pink, in: RoundedRectangle(cornerRadius: 5))
    }
}

// Use a dark label on solid pink, even when macOS would choose white.
private struct InkButton: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var size

    func makeBody(configuration: Configuration) -> some View {
        let large = size == .large || primary
        let shape = RoundedRectangle(cornerRadius: large ? 8 : 6)
        let fill = primary && enabled
        return configuration.label
            .font(large ? Ink.label(14) : Ink.info(14)).lineLimit(1)
            .foregroundStyle(enabled ? (fill ? Ink.onPink : Ink.text) : Ink.muted.opacity(0.75))
            .frame(minHeight: large ? 18 : 16)
            .padding(.horizontal, large ? 14 : 9).padding(.vertical, large ? 9 : 5)
            .background(fill ? Ink.pink : Ink.control.opacity(enabled ? 1 : 0.5), in: shape)
            .modifier(InkPress(down: configuration.isPressed, surface: large ? .large : .regular))
    }
}

struct Heading: View {
    let text: String
    var size: CGFloat = 30
    init(_ text: String, _ size: CGFloat = 30) { self.text = text; self.size = size }
    var body: some View {
        Text(text).font(Ink.title(size)).foregroundStyle(Ink.text)
            .accessibilityAddTraits(.isHeader)
    }
}

struct Eyebrow: View {
    let label: String
    init(_ label: String) { self.label = label }
    var body: some View {
        Text(label.uppercased()).font(Ink.label(11.5))
            .tracking(0.9).foregroundStyle(Ink.muted)
    }
}

struct InkPlaceholder: View {
    let title: String
    let systemImage: String
    let detail: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage).font(.system(size: 22))
                .frame(width: 46, height: 40).pinkLabel()
            Heading(title, 21)
            Text(detail).font(Ink.info()).foregroundStyle(Ink.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center).padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
