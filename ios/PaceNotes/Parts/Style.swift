import PaceNotesCore
import SwiftUI

extension Color {
    init(_ hex: UInt32) { self.init(uiColor: UIColor(hex)) }

    private init(day: UInt32, night: UInt32) {
        self.init(uiColor: UIColor { UIColor($0.userInterfaceStyle == .dark ? night : day) })
    }

    static let ground = Color(day: 0xF2F2F7, night: 0x000000)
    static let card = Color(day: 0xFFFFFF, night: 0x1C1C1E)
    static let ink = Color(day: 0x121412, night: 0xFFFFFF)
    static let soft = Color(day: 0x5C5C61, night: 0xAEAEB2)
    static let line = Color(day: 0xC6C6C8, night: 0x38383A)
    static let fill = Color(day: 0xE3E3E8, night: 0x2C2C2E)

    // The same day and night.
    static let coal = Color(0x121412)
    /// Junctions, green like the signs over a main road. No grade is green.
    static let guide = Color(uiColor: .guide)
    static let guideNight = Color(0x5FCF92)
    static let signal = Color(0xFFD500)
    static let danger = Color(0xE02B20)
    static let driveLine = Color(0x4B524B)
    static let driveButton = Color(0x2A2F2A)
    static let driveSoft = Color(0xA9B0A9)
    static let driveTrack = Color(0x363C36)

    static func grade(_ grade: Int) -> Color { Color(uiColor: .grade(grade)) }
}

extension UIColor {
    convenience init(_ hex: UInt32) {
        self.init(
            red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    static let guide = UIColor(0x0A623D)

    static func grade(_ grade: Int) -> UIColor {
        UIColor([0xFF6257, 0xFF8F3A, 0xFFCE3D, 0xECF3BD, 0x93D7F2, 0x5F9FF2][grade - 1])
    }
}

extension Corner {
    var color: Color { .grade(tightGrade) }
}

/// How a corner or a turn is signed.
struct SignLook {
    let sign: Sign
    let color: Color
    /// On that colour, and on the dark at night, where a whole bright tile would dazzle.
    let ink, nightInk: Color
    let isFinish: Bool

    init(_ corner: Corner) {
        (sign, color, ink, nightInk, isFinish) = (Sign(corner), corner.color, .coal, corner.color, false)
    }

    init(_ turn: Turn, on path: PaceNotesCore.Path) {
        (sign, color, ink, nightInk) = (Sign(turn, on: path), .guide, .white, .guideNight)
        isFinish = turn.way == .finish
    }

    /// Nil for a crest, which has a mark of its own.
    init?(_ note: any Note, on path: PaceNotesCore.Path) {
        if let corner = note as? Corner { self.init(corner) } else if let turn = note as? Turn {
            self.init(turn, on: path)
        } else { return nil }
    }
}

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
