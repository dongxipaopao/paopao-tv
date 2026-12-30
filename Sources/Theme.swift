import SwiftUI

/// Design tokens taken from APL TV's television surface (app/css/tv.css, 1920x1080):
/// white focus that grows, dark radial backdrop, Liquid Glass sheets, SF Pro Display.
enum T {
    static let focusBG = Color(red: 0.961, green: 0.961, blue: 0.969)   // #f5f5f7
    static let focusFG = Color(red: 0.110, green: 0.110, blue: 0.118)   // #1c1c1e
    static let dim = Color.white.opacity(0.62)
    static let faint = Color.white.opacity(0.42)
    static let blue = Color(red: 0.039, green: 0.518, blue: 1.0)        // #0a84ff
    static let live = Color(red: 1.0, green: 0.271, blue: 0.227)        // #ff453a
    static let imdb = Color(red: 0.961, green: 0.773, blue: 0.094)      // #f5c518
    static let glassFill = Color(red: 26/255, green: 28/255, blue: 36/255).opacity(0.72)
    static let cardBG = Color(red: 28/255, green: 31/255, blue: 40/255)
    static let backdrop = RadialGradient(
        colors: [Color(red: 0.106, green: 0.133, blue: 0.200),
                 Color(red: 0.047, green: 0.059, blue: 0.090),
                 Color(red: 0.024, green: 0.027, blue: 0.043)],
        center: UnitPoint(x: 0.20, y: 0.0), startRadius: 0, endRadius: 1200)
}

/// Liquid Glass: layered white gradients over a dark translucent fill, with a lit rim.
struct Glass: ViewModifier {
    var radius: CGFloat = 30
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(T.glassFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.02), Color.white.opacity(0.05)],
                                                 startPoint: .top, endPoint: .bottom))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.42), Color.white.opacity(0.10),
                                                                  Color.white.opacity(0.02), Color.white.opacity(0.24)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing),
                                          lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.24), radius: 16, y: 12)
            )
    }
}

extension View {
    func glass(_ radius: CGFloat = 30) -> some View { modifier(Glass(radius: radius)) }
}

/// Focus state handed down by FocusableCard, so a card can draw its own focus
/// without depending on the system's `isFocused` value.
private struct CardFocusKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var cardFocused: Bool {
        get { self[CardFocusKey.self] }
        set { self[CardFocusKey.self] = newValue }
    }
}

/// A card that takes focus without tvOS drawing its pale focus platter: the content
/// receives the focus state and draws the ring itself, the way the capsules do.
struct FocusableCard<Content: View>: View {
    var action: () -> Void
    /// Take focus as soon as the card appears. Used by the demo-only screenshot pages.
    var autoFocus: Bool = false
    var content: (Bool) -> Content
    @FocusState private var focused: Bool

    var body: some View {
        // A real Button, not `.focusable()` + `.onTapGesture`: the Siri Remote's select press
        // reliably runs a Button's action, while a tap gesture on a bare focusable view can be
        // swallowed. `focusEffectDisabled` keeps tvOS from drawing its pale platter, so the card
        // still draws its own ring from `focused`.
        Button(action: action) {
            content(focused)
                .environment(\.cardFocused, focused)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .focused($focused)
        .onAppear {
            guard autoFocus else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { focused = true }
        }
    }
}

/// A capsule tab / button that turns white and grows when focused, like .chip.is-focused.
struct CapsuleButton: View {
    let title: String
    var icon: String? = nil
    var current: Bool = false
    /// Primary action: always solid white with dark type (the play button of a hero or detail page).
    var primary: Bool = false
    var action: () -> Void
    @FocusState private var focused: Bool

    private var solid: Bool { focused || primary }

    var body: some View {
        // Same reason as FocusableCard: a Button runs its action on the remote's select press,
        // a bare `.focusable()` + `.onTapGesture` view is not guaranteed to. tvOS 17's
        // `focusEffectDisabled` lets the capsule keep drawing its own white focused look.
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon { Image(systemName: icon).font(.system(size: 22, weight: .semibold)) }
                Text(title).font(.system(size: 24, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 28)
            .frame(height: 58)
            .foregroundColor(solid ? T.focusFG : Color.white.opacity(0.92))
            .background(
                Capsule().fill(solid ? T.focusBG : (current ? Color.white.opacity(0.22) : T.glassFill))
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(solid ? 0 : 0.12), lineWidth: 1))
            .scaleEffect(focused ? 1.04 : 1.0)
            .shadow(color: .black.opacity(focused ? 0.35 : 0.15), radius: focused ? 18 : 8, y: focused ? 10 : 4)
            .animation(.easeOut(duration: 0.16), value: focused)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .focused($focused)
    }
}

/// Glass row used by the live categories column (.lrow: 64 high, radius 32, 25/500).
struct GlassRow: View {
    let title: String
    var count: Int? = nil
    var current: Bool = false
    @Environment(\.isFocused) private var focused

    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 25, weight: .medium)).lineLimit(1)
            if let count {
                Text("\(count)").font(.system(size: 20, weight: .medium)).foregroundColor(focused ? T.focusFG.opacity(0.55) : T.faint)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .frame(height: 64)
        .foregroundColor(focused ? T.focusFG : Color.white.opacity(0.86))
        .background(
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(focused ? T.focusBG : (current ? Color.white.opacity(0.16) : Color.white.opacity(0.06)))
        )
        .scaleEffect(focused ? 1.03 : 1.0)
        .animation(.spring(response: 0.26, dampingFraction: 0.68), value: focused)
    }
}

/// Poster / wide / channel card (.card: focus scale 1.1, radius 18, soft shadow).
struct ArtCard<Label: View>: View {
    var width: CGFloat
    var height: CGFloat
    var radius: CGFloat = 18
    var fill: Color = T.cardBG
    @ViewBuilder var content: () -> Label
    @Environment(\.isFocused) private var envFocused
    @Environment(\.cardFocused) private var cardFocused
    private var focused: Bool { envFocused || cardFocused }

    var body: some View {
        content()
            .frame(width: width, height: height)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(focused ? 0.0 : 0.06), lineWidth: 1)
            )
            .overlay(
                LinearGradient(colors: [Color.white.opacity(0.30), Color.white.opacity(0.06), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .opacity(focused ? 0.55 : 0)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            )
            .scaleEffect(focused ? 1.1 : 1.0)
            .shadow(color: .black.opacity(focused ? 0.7 : 0.35), radius: focused ? 30 : 10, y: focused ? 22 : 8)
            .animation(.spring(response: 0.30, dampingFraction: 0.62), value: focused)
    }
}

/// Remote artwork with a graceful fallback: the title over a coloured gradient.
struct Art: View {
    var url: String?
    var title: String
    var seed: Int = 0

    private var hue: Double { Double(abs(seed) % 360) / 360.0 }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hue: hue, saturation: 0.35, brightness: 0.42),
                                    Color(hue: hue, saturation: 0.42, brightness: 0.18)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if let url, let u = URL(string: url), !url.isEmpty {
                AsyncImage(url: u, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                    switch phase {
                    case .success(let img): img.resizable().aspectRatio(contentMode: .fill)
                    default: Color.clear
                    }
                }
            } else {
                Text(title)
                    .font(.system(size: 26, weight: .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .padding(18)
                    .foregroundColor(.white.opacity(0.9))
            }
        }
    }
}
