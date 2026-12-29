import Foundation

/// What the cat in the notch is up to.
public enum PetMood: Equatable, Sendable {
    case awake, asleep, dancing, tired

    public static func now(hour: Int, isMusicPlaying: Bool, battery: Int?, isPluggedIn: Bool) -> PetMood {
        if let battery, battery <= 20, !isPluggedIn { return .tired }
        if isMusicPlaying { return .dancing }
        return hour >= 22 || hour < 7 ? .asleep : .awake
    }

    public var words: String {
        switch self {
        case .awake: "Your cat is awake"
        case .asleep: "Your cat is asleep"
        case .dancing: "Your cat likes this song"
        case .tired: "Your cat is tired, like the battery"
        }
    }
}
