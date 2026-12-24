import Foundation

// Turns corners into words. Wording describes the road's shape only; nothing
// here may suggest a speed, grip or hazard.

private let gradeWords = ["very tight", "tight", "medium", "open", "gentle", "very gentle"]
/// Metres of road between corners that run into each other.
let into = 20.0
private let and = 50.0

// Speech estimate, for a brisk synthetic voice. Seconds.
private let speechStart = 0.3
private let speechSyllable = 0.22
private let speechComma = 0.15

private let exits = ["", "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth"]

/// The note for one corner, crest or turn. The brief form is only direction plus the tightest grade, or the shape.
public func noteFor(_ note: any Note, _ wording: Wording, brief: Bool = false) -> String {
    if let turn = note as? Turn { return turnWords(turn, brief: brief) }
    guard let corner = note as? Corner else { return "crest" }
    let descriptive = wording == .descriptive
    func text(_ grade: Int) -> String { descriptive ? gradeWords[grade - 1] : String(grade) }

    var words = [corner.dir == .left ? "left" : "right"]
    if brief { return "\(words[0]) \(corner.shape?.rawValue ?? text(corner.tightGrade))" }

    words.append(corner.shape?.rawValue ?? text(corner.grade))
    if let change = corner.change {
        words.append(change.kind.rawValue)
        if descriptive { words.append("to") }
        words.append(text(change.grade))
    }
    if corner.long { words.append("long") }
    // A crest in the corner belongs to its note, unless a remark typed by hand already says it.
    if hasCrest(corner) && corner.remark?.lowercased().contains("crest") != true { words.append("over crest") }
    let note = words.joined(separator: " ")
    return corner.remark.map { "\(note), \($0)" } ?? note
}

/// What to do at a junction. Its other words are for the screen: names of roads take too long to say.
private func turnWords(_ turn: Turn, brief: Bool = false) -> String {
    let words = turn.roundabout.flatMap { $0 > 0 ? "\(exits[$0]) exit" : nil } ?? turn.way.words
    return turn.roundabout == nil || brief ? words : "roundabout, \(words)"
}

private extension Way {
    var words: String {
        switch self {
        case .left, .right, .sharpLeft, .sharpRight: "turn \(rawValue)"
        case .straight: "straight on"
        case .back: "turn around"
        case .exit: "take the exit"
        default: rawValue
        }
    }
}

/// Early word of a turn, for finding the right lane or the right road.
func warningFor(_ turn: Turn, _ metres: Double) -> String { "in \(roundMetres(metres)), \(turnWords(turn))" }

/// Whether a crest is in the corner. One that hides it comes before it (see joinCrests).
public func hasCrest(_ corner: any Note) -> Bool { (corner.crest ?? -.infinity) >= corner.entry }

/// Several notes in one breath, in the order of the road, linked by the road between them.
public func phraseFor(_ corners: [any Note], _ wording: Wording, brief: Bool = false) -> String {
    var text = ""
    for (i, corner) in corners.enumerated() {
        if i > 0 {
            let previous = corners[i - 1]
            let link = linkFor(corner.entry - previous.exit)
            let pause = !brief && (previous as? Corner)?.remark != nil && !link.hasPrefix(",")
            text += pause ? ",\(link)" : link
        }
        text += noteFor(corner, wording, brief: brief)
    }
    return text
}

/// Distances sit between commas so that a voice cannot run "left 4" and "150"
/// together into one number.
private func linkFor(_ gap: Double) -> String {
    if gap <= into { return " into " }
    if gap <= and { return " and " }
    return ", \(roundMetres(gap)), "
}

/// The one way distances along the road are rounded, spoken or shown.
public func roundMetres(_ metres: Double) -> Int {
    let step = metres < 100 ? 10.0 : 50.0
    return Int((metres / step).rounded() * step)
}

/// Roughly how long a voice takes to say `text`, in seconds.
public func speechSeconds(_ text: String) -> Double {
    var syllables = 0
    var word = ""
    func finishWord() {
        if let first = word.first {
            syllables += isDigit(first) ? numberSyllables(word) : wordSyllables(word)
        }
        word = ""
    }
    for character in text {
        if character.isWhitespace || character == "," {
            finishWord()
        } else {
            if let last = word.last, isDigit(last) != isDigit(character) { finishWord() }
            word.append(character)
        }
    }
    finishWord()
    if syllables == 0 { return 0 }
    let commas = text.filter { $0 == "," }.count
    return speechStart + Double(syllables) * speechSyllable + Double(commas) * speechComma
}

private func isDigit(_ character: Character) -> Bool { ("0"..."9").contains(character) }

private func wordSyllables(_ word: String) -> Int {
    let vowels = Set("aeiouy")
    var letters = Array(word.lowercased())
    // A final e is silent after a consonant.
    if letters.count > 1, letters.last == "e", !vowels.contains(letters[letters.count - 2]),
       letters[letters.count - 2] != "l" {
        letters.removeLast()
    }
    var groups = 0
    var inVowels = false
    for letter in letters {
        let isVowel = vowels.contains(letter)
        if isVowel && !inVowels { groups += 1 }
        inVowels = isVowel
    }
    // Length is the fallback for scripts and abbreviations without these vowels.
    return max(1, groups, word.count / 5)
}

/// "150" is "one hundred fifty": five syllables.
private func numberSyllables(_ digits: String) -> Int {
    guard digits.count <= 4, let n = Int(digits) else { return digits.count }
    if n == 0 { return 2 }
    func has(_ place: Int) -> Bool { (n / place) % 10 != 0 }
    return (has(1000) ? 3 : 0) + (has(100) ? 3 : 0) + (has(10) ? 2 : 0) + (has(1) ? 1 : 0)
}
