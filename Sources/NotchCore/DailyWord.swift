import Foundation

/// A short line of encouragement for each day. Written for this app, so nobody is quoted.
public enum DailyWord {
    public static let all = [
        "Small steps still move you forward.",
        "Start before you feel ready.",
        "You have figured out hard things before.",
        "Done today beats perfect someday.",
        "One good hour can change the whole day.",
        "Fresh snow, fresh start.",
        "Be proud of how far you have come.",
        "Pick one thing. Give it your best.",
        "Curious people always find a way.",
        "Rest is part of the work.",
        "Every expert was new at this once.",
        "Make something today that you are glad exists.",
        "Slow progress is still progress.",
        "Your ideas are worth building.",
        "Look up. Breathe. Drop in.",
        "Mistakes mean you are trying something real.",
        "Keep going. It adds up.",
        "Do the hard part first and enjoy the rest.",
        "You do not need the whole map, just the next turn.",
        "Be kind to yourself today.",
        "Good things grow from plain, steady days.",
        "Trust the work you have already put in.",
        "A no today can lead to a better yes.",
        "Bring your own weather.",
        "The first version only has to exist.",
        "Ask the question. That is how you learn.",
        "You are closer than you think.",
        "Leave room for a little fun.",
        "Energy follows action. Just begin.",
        "What you build today helps you tomorrow.",
        "Fall, laugh, get up, go again.",
        "Let today be simple and good.",
        "Your pace is a fine pace.",
        "Say thanks to someone today.",
        "Big mountains are climbed in small steps.",
        "Finish one thing and feel the lift.",
        "Courage can be quiet.",
        "Someone will love what you are making.",
        "You can begin again at any hour.",
        "Focus on what you can move.",
        "Try it. You can always change it later.",
        "The best line is the one you enjoy.",
        "Your effort counts, even when nobody sees it.",
        "Today is a good day to be bold.",
        "Clear one small thing. Your head will follow.",
        "Learning feels slow until it suddenly clicks.",
        "Make it work, then make it lovely.",
        "You bring something nobody else does.",
        "Hard days pass. You stay.",
        "Celebrate the little wins.",
        "Go gently, but go.",
        "Leave it a bit better than you found it.",
        "A walk can solve more than an hour of worry.",
        "Dream big. Start small. Start now.",
        "You are allowed to be both new and good.",
        "Show up. The rest gets easier.",
        "There is still time to make today count.",
        "Keep your eyes on where you want to go.",
        "Joy is a good reason to do it.",
        "Look how much you know now that you did not last year.",
    ]

    /// The same line all day, the next one tomorrow.
    public static func line(on date: Date, calendar: Calendar = .current) -> String {
        let first = calendar.startOfDay(for: Date(timeIntervalSince1970: 0))
        let days = calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: date)).day ?? 0
        return all[((days % all.count) + all.count) % all.count]
    }
}
