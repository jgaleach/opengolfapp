import SwiftUI

/// What's about to be done. The raw values are written in the recordings.
enum Kind: String, Codable, CaseIterable, Identifiable {
    case putt, twoPutts, markAndPutt, practice, mark, pickUp, walking
    var id: String { rawValue }

    var title: String {
        switch self {
        case .putt: "Holed putt"
        case .twoPutts: "Two putts"
        case .markAndPutt: "Mark, then putt"
        case .practice: "Practice stroke"
        case .mark: "Mark the ball"
        case .pickUp: "Pick out of hole"
        case .walking: "Just moving"
        }
    }

    var steps: String {
        switch self {
        case .putt: "Set up, putt, walk to the hole and pick the ball out."
        case .twoPutts: "Putt, walk to the ball, tap it in, then pick it out."
        case .markAndPutt: "Mark the ball and lift it, put it back, putt, walk up and pick it out."
        case .practice: "Make a practice stroke. Don’t hit a ball."
        case .mark: "Walk to the ball, mark it and lift it. Don’t putt."
        case .pickUp: "Walk to the hole and pick the ball out. Don’t putt."
        case .walking: "Walk about, sit down, pick things up. Anything but golf."
        }
    }

    var hasDistance: Bool { self == .putt || self == .twoPutts || self == .markAndPutt }
}

enum Place: String, Codable, CaseIterable, Identifiable {
    case inside, outside
    var id: String { rawValue }
}

enum Pocket: String, Codable, CaseIterable, Identifiable {
    case frontRight, frontLeft, backRight, backLeft, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .frontRight: "Front right pocket"
        case .frontLeft: "Front left pocket"
        case .backRight: "Back right pocket"
        case .backLeft: "Back left pocket"
        case .other: "Somewhere else"
        }
    }
    var spoken: String { self == .other ? "away" : "in your \(title.lowercased())" }
}

/// The choices for the next recording, remembered between visits.
final class Setup: ObservableObject {
    @AppStorage("kind") var kind: Kind = .putt { willSet { objectWillChange.send() } }
    @AppStorage("feet") var feet = 6 { willSet { objectWillChange.send() } }
    @AppStorage("secondFeet") var secondFeet = 2 { willSet { objectWillChange.send() } }
    @AppStorage("goes") var goes = 5 { willSet { objectWillChange.send() } }
    @AppStorage("seconds") var seconds = 30 { willSet { objectWillChange.send() } }
    @AppStorage("pocket") var pocket: Pocket = .frontRight { willSet { objectWillChange.send() } }
    @AppStorage("place") var place: Place = .inside { willSet { objectWillChange.send() } }
}

/// One putt, stroke or mark inside a recording. Times are seconds from its start.
struct Go: Codable, Identifiable, Hashable {
    var number: Int
    var start: Double
    var end: Double
    var keep = true
    var id: Int { number }
}

/// Something the app itself did: a buzz or a spoken word, so it's never taken for a putt.
struct Cue: Codable, Hashable {
    var t: Double
    var what: String
}

struct Recording: Codable, Identifiable, Hashable {
    var id: String
    var version = 1
    var date: Date
    var kind: Kind
    var feet: Int?
    var secondFeet: Int?
    var pocket: Pocket
    var place: Place
    var length: Double
    var goes: [Go]
    var cues: [Cue]
    /// When the sound file's first sample was heard, from the recording's start.
    var soundStart: Double?
    /// Why it ended early, if something else ended it.
    var cutShort: String?
    var phone: String
    var system: String

    var kept: Int { goes.filter(\.keep).count }
    var name: String { feet.map { "\(kind.title), \($0) ft" } ?? kind.title }
}

/// The first session at home, ticked off as it's recorded.
struct PlanItem: Identifiable {
    let kind: Kind
    let feet: Int?
    let target: Int
    var id: String { "\(kind.rawValue)\(feet ?? 0)" }
    var title: String { feet.map { "\(kind.title), \($0) ft" } ?? kind.title }

    static let first: [PlanItem] = [
        .init(kind: .putt, feet: 3, target: 10),
        .init(kind: .putt, feet: 6, target: 10),
        .init(kind: .putt, feet: 10, target: 10),
        .init(kind: .putt, feet: 15, target: 10),
        .init(kind: .markAndPutt, feet: 6, target: 10),
        .init(kind: .twoPutts, feet: 10, target: 10),
        .init(kind: .practice, feet: nil, target: 10),
        .init(kind: .walking, feet: nil, target: 5),
    ]

    func done(in all: [Recording]) -> Int {
        all.filter { $0.kind == kind && (feet == nil || $0.feet == feet) }.reduce(0) { $0 + $1.kept }
    }
}
