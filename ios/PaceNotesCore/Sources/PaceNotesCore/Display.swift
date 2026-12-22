import Foundation

// Words and numbers for the screen.

/// A distance along the road: metres to the nearest ten, then miles.
public func roadDistance(_ metres: Double) -> (value: String, unit: String) {
    let tens = Int((metres / 10).rounded()) * 10
    return tens < 1000 ? (String(tens), "m") : (String(format: "%.1f", metres / 1609.344), "mi")
}

public func roadText(_ metres: Double) -> String {
    let (value, unit) = roadDistance(metres)
    return "\(value) \(unit)"
}

/// A trip's length.
public func milesText(_ metres: Double) -> String {
    let miles = metres / 1609.344
    return String(format: miles < 99.95 ? "%.1f mi" : "%.0f mi", miles)
}

/// The road leading to a corner from the one before it.
public func linkText(from previous: Corner?, to corner: Corner) -> String {
    let gap = corner.entry - (previous?.exit ?? 0)
    return previous != nil && gap <= into ? "into" : roadText(gap)
}

public func durationText(_ seconds: Double?) -> String {
    guard let seconds else { return "–" }
    let minutes = max(1, Int((seconds / 60).rounded()))
    return minutes < 60 ? "\(minutes) min" : String(format: "%d h %02d", minutes / 60, minutes % 60)
}

public func clockText(_ seconds: Double) -> String {
    let s = Int(seconds)
    return s < 3600
        ? String(format: "%d:%02d", s / 60, s % 60)
        : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
}

extension Corner {
    /// What the big sign says.
    public var mark: String { shape.map { $0.rawValue.capitalized } ?? numberMark }

    /// The same without words.
    public var numberMark: String {
        if shape != nil { return String(tightGrade) }
        if let change, change.kind == .tightens { return "\(grade)›\(change.grade)" }
        return String(grade)
    }

    /// The whole note, as a line of text.
    public func line(_ wording: Wording) -> String {
        let note = noteFor(self, wording)
        return note.prefix(1).uppercased() + note.dropFirst()
    }

    /// What the big sign leaves out. In words, that is everything: the voice does not say the number.
    public func rest(_ wording: Wording) -> String {
        if wording == .descriptive { return line(wording) }
        let spoken = "\(dir == .left ? "left" : "right") \(shape?.rawValue ?? String(grade))"
        return String(noteFor(self, wording).dropFirst(spoken.count).drop { $0 == "," || $0 == " " })
    }

    public var isTight: Bool { tightGrade <= 3 }

    /// An example of a grade, for explaining the scale.
    public static func example(grade: Int) -> Corner {
        Corner(
            id: "example\(grade)", dir: .right, grade: grade, tightGrade: grade,
            shape: grade == 1 ? .hairpin : nil, change: nil, long: false,
            angle: [178, 105, 80, 58, 40, 26][grade - 1], radius: gradeRadii[grade - 1],
            entry: 0, apex: 0, exit: 0, at: Point(longitude: 0, latitude: 0), heading: 0)
    }
}
