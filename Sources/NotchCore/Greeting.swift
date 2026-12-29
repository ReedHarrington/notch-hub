import Foundation

/// A hello that fits the time of day.
public enum Greeting {
    /// `fullName` is the name of the Mac account. Only its first word is used; without one the hello stands alone.
    public static func text(at date: Date, fullName: String, calendar: Calendar = .current) -> String {
        let hello = switch calendar.component(.hour, from: date) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        case 17..<23: "Good evening"
        default: "Up late"
        }
        guard let name = fullName.split(separator: " ").first else { return hello }
        return "\(hello), \(name)"
    }
}
