import AppKit
import NotchCore
import SwiftUI

/// `NotchHub --gallery <folder>` saves the pictures for the README, made only from invented data, and quits.
@MainActor
enum Gallery {
    static func run(into folder: String) async {
        Hello.pretend = "Good morning, Sam"
        let today = Calendar.current.startOfDay(for: .now), tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today)!
        func hour(_ hour: Double, of day: Date) -> Date { day + hour * 3600 }
        let songs = [("First Snow", "The Lifts"), ("Powder Day", "Early Bus"), ("Last Run", "The Lifts"), ("Hot Chocolate", "Cabin"), ("Blue Hour", "Valley Choir"), ("Slow Chair", "Early Bus")]
            .map { QueueSong(uri: "spotify:track:\($0.0)", title: $0.0, artists: [$0.1], seconds: Double(180 + $0.0.count * 7)) }
        let song = Track(title: songs[0].title, artist: songs[0].artists[0], isPlaying: true, duration: 250, position: 96, readAt: .now, app: "Spotify")
        let meetings = [
            Meeting(id: "1", title: "Design review", start: hour(10, of: tomorrow), end: hour(11, of: tomorrow), isAllDay: false, color: .blue, link: URL(string: "https://zoom.us/j/1")),
            Meeting(id: "2", title: "Lunch with Ann", start: hour(12.5, of: tomorrow), end: hour(13.5, of: tomorrow), isAllDay: false, color: .green, link: nil),
            Meeting(id: "3", title: "Dentist", start: hour(39, of: tomorrow), end: hour(40, of: tomorrow), isAllDay: false, color: .orange, link: nil),
        ]
        let sessions = [
            ClaudeSession(id: "1", project: "website", state: .waiting, since: .now - 40),
            ClaudeSession(id: "2", project: "weather-app", state: .working, since: .now - 400, activity: "Run the tests"),
            ClaudeSession(id: "3", project: "recipes", state: .done, since: .now - 1500),
        ]
        let ask = ClaudeAsk(event: Data(#"{"session_id":"1","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"npm run build\nnpm test","description":"Build the site and run its tests"}}"#.utf8), project: "website", helper: 0, at: .now)!
        let kitchen = PlayingOn.Answer.other(.init(name: "Kitchen", symbol: "hifispeaker.fill"))
        let headphones = Device(name: "AirPods Pro", symbol: "airpodspro", left: 90, right: 85, box: 40)
        let day = DayLog.key(.now)
        var health = HealthReading()
        for (kind, value) in [(HealthPart.Kind.move, "412"), (.exercise, "22"), (.steps, "8,123"), (.heart, "64")] { _ = health.take(HealthPart(kind: kind, now: "\(day) 09:30", days: day, values: value)) }
        _ = health.take(HealthPart(kind: .stand, now: "\(day) 09:30", days: Array(repeating: day, count: 9).joined(separator: "\n"), values: Array(repeating: "Stood", count: 9).joined(separator: "\n")))

        let samples: [(String, (Hub) -> Void)] = [
            ("closed", { $0.player.track = song; $0.player.cover = cover }),
            ("home", { $0.player.track = song; $0.player.cover = cover; $0.agenda.access = .allowed; $0.agenda.meetings = meetings; $0.wellness.reading = health; $0.devices.all = [headphones]
                $0.battery.percent = 85; $0.spotify.pretend(.ready, next: songs, likes: [(songs[0], true)], place: kitchen) }),
            ("devices", { $0.player.track = song; $0.player.cover = cover; $0.showsDevices = true
                $0.spotify.pretend(.ready, next: songs, likes: [(songs[0], true)], place: kitchen, devices: [.init(id: "1", place: kitchen), .init(id: "2", place: .thisMac), .init(id: "3", place: .other(.init(name: "Phone", symbol: "iphone")))]) }),
            ("queue", { $0.player.track = song; $0.player.cover = cover; $0.showsQueue = true; $0.spotify.pretend(.ready, next: Array(songs.dropFirst())) }),
            ("files", { $0.tab = .shelf; $0.shelf.add(["/System/Applications/Music.app", "/Applications", "/System/Library/CoreServices/SystemVersion.plist"].map { URL(fileURLWithPath: $0) }) }),
            ("clipboard", { $0.tab = .clipboard; $0.clipboard.turn(on: true)
                $0.clipboard.items = ["https://github.com/example/project", "See you at the lift at nine", "#5FCFDD", "12 Example Street"].map { .init(text: $0, date: .now) } }),
            ("notes", { $0.tab = .notes; $0.notes.text = "Buy wax\nCall Ann about the logo"
                for (color, height) in [(0, 30.0), (1, 45.0), (3, 60.0)] { $0.notes.color = color; $0.notes.begin(at: CGPoint(x: 24, y: height + 20 + 18 * sin(24.0 / 18)))
                    for x in stride(from: 28.0, to: 220, by: 4) { $0.notes.extend(to: CGPoint(x: x, y: height + 20 + 18 * sin(x / 18))) } } }),
            ("meeting", { $0.showMeetings()
                var said = Transcript()
                said.add(.init(start: 2, end: 6, text: "Shall we start with the logo?", isMine: true))
                said.add(.init(start: 7, end: 14, text: "Yes. I like the second one, but the blue is too dark.", isMine: false))
                $0.notes.recorder.show([], recording: said) }),
            ("claude", { $0.tab = .claude; $0.claude.sessions = sessions
                $0.claude.chats = ["1": ClaudeChat(title: "New landing page", project: "website", ask: "", reply: "Should I also change the colors?"),
                                   "2": ClaudeChat(title: "Fix the rain icon", project: "weather-app", step: "Run the tests"),
                                   "3": ClaudeChat(title: "Sort recipes by season", project: "recipes", reply: "Done. All 40 recipes have a season now.")] }),
            ("claude-ask", { $0.tab = .claude; $0.claude.sessions = sessions; $0.claude.asks = [ask] }),
            ("you", { $0.tab = .you; $0.wellness.setMood(3); $0.wellness.drink(5); $0.wellness.reading = health }),
            ("journal", { $0.tab = .you; $0.wellness.page = .history; $0.wellness.setMood(4); $0.wellness.drink(6)
                $0.wellness.write(Journal.page(Journal.page("", adding: "Coffee on the porch before anyone was up.", at: "7:40 AM"), adding: "Fresh snow all afternoon. Legs are done, head is clear.", at: "5:15 PM"), on: day)
                $0.wellness.write("A quiet day", on: DayLog.key(.now - 86400)) }),
            ("report", { $0.tab = .you; $0.wellness.page = .report; $0.wellness.pretendMonth() }),
            ("batteries", { $0.tab = .battery; $0.battery.percent = 67; $0.battery.minutes = 221
                var phone = Device(name: "iPhone", symbol: "iphone", isSound: false, main: 74); phone.isCharging = true; phone.isPluggedIn = true
                var own = Power(); own.charge = 9; own.minutes = 44; own.health = 91; own.cycles = 310; phone.power = own
                var power = Power(); power.use = 12.4; power.cycles = 120; power.charged = 4210; $0.battery.power = power; $0.battery.health = 96
                $0.phone.last = .init(phone: phone, watch: Device(name: "Apple Watch", symbol: "applewatch", isSound: false, main: 58), at: .now)
                $0.devices.all = [headphones, Device(name: "Magic Keyboard", symbol: "keyboard", isSound: false, main: 18)] }),
            ("launch", { $0.tab = .launch; for text in ["file:///System/Applications/Music.app", "file:///System/Applications/Notes.app", "https://github.com", "file:///System/Applications/Calendar.app", "file:///Applications/", "https://www.apple.com"] { $0.launcher.add(LaunchItem(text)!) } }),
            ("settings", { $0.tab = .settings }),
        ]
        let weather = WeatherReport(temperature: -2, high: 1, low: -7, rain: 20, sunrise: hour(7.35, of: today), sunset: hour(16.53, of: today), code: 2, isDay: true)
        let size = NotchLayout(notch: CGRect(x: 0, y: 0, width: 185, height: 32)).window.size
        let showsReminders = UserDefaults.standard.object(forKey: "showsReminders")
        for (name, prepare) in samples {
            let hub = Hub(shelf: Shelf(key: nil), clipboard: Clipboard(board: NSPasteboard(name: .init("local.notchhub.preview"))), notes: Notes(folder: nil), wellness: Wellness(file: nil), spotify: Spotify(file: nil), launcher: Launcher(items: []))
            hub.showsReminders = false
            hub.weather.report = weather
            hub.isOpen = name != "closed"
            prepare(hub)
            UserDefaults.standard.set(showsReminders, forKey: "showsReminders")
            let back = LinearGradient(colors: [Color(red: 0.36, green: 0.55, blue: 0.86), Color(red: 0.93, green: 0.70, blue: 0.66)], startPoint: .topLeading, endPoint: .bottomTrailing)
            // The question's buttons and the processor need a moment before they are ready.
            await Preview.picture(of: HubView(hub: hub, notch: CGSize(width: 185, height: 32)).background(back), size: name == "closed" ? CGSize(width: size.width, height: 80) : size, to: "\(folder)/\(name).png",
                                  wait: ["claude-ask", "launch"].contains(name) ? 3 : 0.5)
        }
        NSPasteboard(name: .init("local.notchhub.preview")).releaseGlobally()
    }

    /// A made-up album cover: a mountain at sunset.
    private static var cover: NSImage {
        NSImage(size: NSSize(width: 300, height: 300), flipped: false) { box in
            NSGradient(colors: [.systemOrange, .systemPink, .systemIndigo])?.draw(in: box, angle: 90)
            NSColor.white.withAlphaComponent(0.9).setFill()
            NSBezierPath(ovalIn: NSRect(x: 190, y: 190, width: 46, height: 46)).fill()
            for (points, color) in [([(0, 0), (0, 90), (95, 200), (170, 110), (215, 160), (300, 70), (300, 0)], NSColor.systemIndigo.blended(withFraction: 0.4, of: .black)!), ([(0, 0), (0, 40), (120, 105), (300, 25), (300, 0)], NSColor(white: 0.97, alpha: 1))] {
                let hill = NSBezierPath()
                for (index, point) in points.enumerated() { let place = NSPoint(x: point.0, y: point.1); index == 0 ? hill.move(to: place) : hill.line(to: place) }
                hill.close(); color.setFill(); hill.fill()
            }
            return true
        }
    }
}

/// The hello on Home. The pictures for the README put an invented name here.
@MainActor
enum Hello {
    static var pretend: String?
    static var text: String { pretend ?? Greeting.text(at: .now, fullName: NSFullUserName()) }
}
