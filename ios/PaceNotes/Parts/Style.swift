import PaceNotesCore
import SwiftUI

struct BigButton: ButtonStyle {
    enum Kind { case main, secondary, plain }

    var kind = Kind.main
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(kind == .main ? .title3.bold() : .body.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: kind == .main ? 56 : kind == .secondary ? 50 : 44)
            .background(
                kind == .main ? Color.signal : kind == .secondary ? .fill : .clear,
                in: .rect(cornerRadius: 14, style: .continuous))
            .foregroundStyle(kind == .main ? Color.coal : .ink)
            .contentShape(.rect)
            .opacity(!isEnabled ? 0.35 : configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == BigButton {
    static var main: BigButton { BigButton() }
    static var secondary: BigButton { BigButton(kind: .secondary) }
    static var quiet: BigButton { BigButton(kind: .plain) }
}

/// For buttons that draw themselves: only fades when touched.
struct PressedButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect).opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == PressedButton {
    static var pressed: PressedButton { PressedButton() }
}

/// Two buttons side by side, or stacked when the text is very large.
struct ButtonPair<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout { content }
    }
}

extension View {
    /// Keeps parked screens readable on a landscape phone.
    func column() -> some View {
        frame(maxWidth: 640).frame(maxWidth: .infinity)
    }

    /// Keeps `room` up to date for the views inside, as the phone turns, folds and unfolds.
    func measuringRoom() -> some View { modifier(RoomMeasure()) }
}

/// What the window has room for.
struct Room: Equatable {
    /// Two things side by side: wider than high, like a phone on its side, unless its text is very large.
    var isWide = false
    /// An open Duo, either way up: a whole screen's worth on each half.
    var isBig = false
}

extension EnvironmentValues {
    @Entry var room = Room()
}

private struct RoomMeasure: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var size = CGSize.zero

    func body(content: Content) -> some View {
        let isBig = min(size.width, size.height) >= 600
        let isWide = size.width > size.height && (isBig || !typeSize.isAccessibilitySize)
        content.environment(\.room, Room(isWide: isWide, isBig: isBig)).background {
            // All of the window: a keyboard must not make it another kind of room.
            Color.clear.onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }.ignoresSafeArea()
        }
    }
}

/// Two things side by side. On an open Duo they meet where it folds, which is not the middle of what the clock's
/// column leaves.
struct Halves<First: View, Second: View>: View {
    /// Points the second needs, if half of a small window is less.
    var least: CGFloat = 0
    @ViewBuilder var first: First
    @ViewBuilder var second: Second

    var body: some View {
        GeometryReader { space in
            HStack(spacing: 0) {
                first.frame(width: space.fold?.midX ?? min(space.size.width / 2, max(0, space.size.width - least)))
                second.frame(maxWidth: .infinity)
            }
        }
    }
}

/// A thin line between things. It stays clear of the clock's column, as they do.
struct Rule: View {
    var body: some View { Divider().overlay(Color.line, ignoresSafeAreaEdges: []) }
}

extension Note {
    /// Its line in a list. A turn's names the road, which is not spoken.
    func listLine(_ wording: Wording) -> String {
        line(wording) + ((self as? Turn)?.road.map { ", \($0)" } ?? "")
    }
}

/// "1 corner", "18 corners".
func counted(_ count: Int, _ word: String) -> String { "\(count) \(word)\(count == 1 ? "" : "s")" }
