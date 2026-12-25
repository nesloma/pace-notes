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

/// How urgent a message to the driver looks.
enum Tone: String, Codable {
    case plain, signal, danger

    var background: Color { self == .plain ? .coal : self == .signal ? .signal : .danger }
    var ink: Color { self == .signal ? .coal : .white }
}
