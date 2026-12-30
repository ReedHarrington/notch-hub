import AppKit
import NotchCore
import SwiftUI

/// Developer check: `NotchHub --preview <folder>` saves pictures of the panel with made-up songs, and quits.
@MainActor
enum Preview {
    static func run(into folder: String) async {
        let song = Track(title: "A Song With Quite a Long Name to Fit", artist: "Someone", isPlaying: true, duration: 214, position: 83, readAt: .now, app: "Safari")
        let meetings = [
            Meeting(id: "1", title: "Design review with the whole team", start: .now - 600, end: .now + 1800, isAllDay: false, color: .blue, link: URL(string: "https://zoom.us/j/1")),
            Meeting(id: "2", title: "Lunch", start: .now + 7200, end: .now + 9000, isAllDay: false, color: .green, link: nil),
            Meeting(id: "3", title: "Dentist", start: .now + 180_000, end: .now + 183_600, isAllDay: false, color: .orange, link: nil),
        ]
        let sessions = [
            ClaudeSession(id: "1", project: "notch-hub", state: .waiting, since: .now - 40),
            ClaudeSession(id: "2", project: "mac-monitor", state: .working, since: .now - 400, activity: "Run the checks and build the app again"),
            ClaudeSession(id: "3", project: "a-folder-with-a-long-name-for-an-experiment", state: .done, since: .now - 9000),
            ClaudeSession(id: "4", project: "playground", state: .failed, since: .now - 90_000),
        ]
        let ask = ClaudeAsk(event: Data(#"{"session_id":"1","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"rm -rf .build dist\nswift build -c release --product NotchHub\ncp -R dist/App /Applications\nopen /Applications/App","description":"Build again from the start"}}"#.utf8),
                            project: "notch-hub", helper: 0, at: .now)!
        let weather = WeatherReport(temperature: 23.4, high: 31, low: 18, rain: 20, sunrise: Calendar.current.date(bySettingHour: 7, minute: 21, second: 0, of: .now)!,
                                    sunset: Calendar.current.date(bySettingHour: 16, minute: 32, second: 0, of: .now)!, code: 2, isDay: true)
        let songs = [("First Snow", "The Lifts"), ("A Very Long Song Name That Goes On and On Until It Does Not Fit", "Somebody Else"), ("Powder", "Early Bus"), ("Last Run", "The Lifts"), ("Hot Chocolate", "Cabin")]
            .map { QueueSong(uri: "spotify:track:\($0.0)", title: $0.0, artists: [$0.1], seconds: 201) }
        let nowParts = Calendar.current.dateComponents([.hour, .minute], from: .now), clock = String(format: " %02d:%02d", nowParts.hour!, nowParts.minute!)
        let samples: [(String, (Hub) -> Void)] = [
            ("closed-song", { $0.player.track = song }),
            ("claude-working", { $0.claude.sessions = [sessions[1]]; $0.player.track = song }),
            ("claude-alone", { $0.claude.sessions = [sessions[1]] }),
            ("claude-done", { $0.show(Notice(symbol: "checkmark", isGood: true, isQuiet: true), for: 9) }),
            ("claude-waiting", { $0.claude.sessions = sessions }),
            ("claude-ask", { $0.isOpen = true; $0.tab = .claude; $0.claude.sessions = sessions; $0.claude.asks = [ask, ask] }),
            ("claude-list", { $0.isOpen = true; $0.tab = .claude; $0.claude.sessions = sessions
                $0.claude.chats = ["1": ClaudeChat(title: "Mac Notch", project: "notch-hub", ask: "make it better", reply: "Should I also change the colors?"),
                                   "2": ClaudeChat(title: "Mac activity monitor", project: "scratch-2026-12-26-a946ba", step: "Read App.swift"),
                                   "3": ClaudeChat(title: "A chat with a very long name that goes on and on until it cannot fit in the row", project: "a-folder-with-a-long-name", reply: "Done. Every turn now starts with a timer, and the page was tested on the phone too, with all the rest of it.")] }),
            ("claude-empty", { $0.isOpen = true; $0.tab = .claude }),
            ("closed-volume", { $0.show(Notice(symbol: "speaker.wave.2.fill", level: 0.6), for: 9) }),
            ("closed-charging", { $0.show(Notice(symbol: "bolt.fill", isGood: true, text: "100%"), for: 9) }),
            ("open-empty", { $0.isOpen = true; $0.battery.percent = 18 }),
            ("open-song", { $0.isOpen = true; var health = HealthReading(); _ = health.take(HealthPart(kind: .steps, now: DayLog.key(.now) + " 22:50", days: DayLog.key(.now), values: "4,742")); _ = health.take(HealthPart(kind: .battery, now: DayLog.key(.now) + clock, days: DayLog.key(.now), values: "74")); $0.devices.all = [Device(name: "AirPods Pro", symbol: "airpodspro", left: 90, right: 85, box: 40)]; $0.wellness.reading = health; $0.player.track = song; $0.agenda.access = .allowed; $0.agenda.meetings = meetings
                $0.battery.percent = 85; $0.battery.isPluggedIn = true; $0.spotify.pretend(.ready, isLiked: true, place: .thisMac); $0.output.now = .output("Sam’s AirPods Pro", isBuiltIn: false, isWireless: true, isScreen: false); $0.player.track?.app = "Spotify" }),
            ("open-due", { $0.isOpen = true; $0.player.track = song; $0.agenda.access = .allowed; $0.agenda.meetings = meetings
                $0.notes.due = [ListLine(.open, "2026-01-02: Pay the rent for the shop"), ListLine(.done, "\(Date.now.formatted(.iso8601.year().month().day())) 15:00: Call Sam"), ListLine(.open, "2026-01-03: x")] }),
            ("open-due-one", { $0.isOpen = true; $0.agenda.access = .allowed; $0.agenda.meetings = meetings; $0.notes.due = [ListLine(.open, "2026-01-02: Pay the rent")] }),
            ("open-blocked", { $0.isOpen = true; $0.agenda.access = .denied }),
            ("open-reminders", { $0.isOpen = true; $0.player.track = song; $0.showsReminders = true; $0.reminders.access = .allowed
                $0.reminders.tasks = [Todo(id: "1", title: "Pay the rent", due: .now - 90_000, hasTime: true, color: .red), Todo(id: "2", title: "Buy wax for the skis and a new scraper", due: .now + 90_000, hasTime: false, color: .blue),
                                      Todo(id: "3", title: "Call Sam", due: nil, hasTime: false, color: .green)] }),
            ("clipboard-off", { $0.isOpen = true; $0.tab = .clipboard }),
            ("clipboard-items", { hub in hub.isOpen = true; hub.tab = .clipboard; hub.clipboard.turn(on: true)
                hub.clipboard.items = ["https://github.com/example/project", "A longer text\nwith two lines that goes on and on and does not fit in one row of the panel at all", "42", "Four"].map { .init(text: $0, date: .now) } }),
            ("notes-empty", { $0.isOpen = true; $0.tab = .notes }),
            ("notes", { $0.isOpen = true; $0.tab = .notes; $0.notes.text = "Buy wax\nCall Sam about the logo"
                for (color, height) in [(0, 30.0), (1, 45.0), (3, 60.0)] { $0.notes.color = color; $0.notes.begin(at: CGPoint(x: 20, y: height + 20))
                    for x in stride(from: 24.0, to: 220, by: 4) { $0.notes.extend(to: CGPoint(x: x, y: height + 20 + 18 * sin(x / 18))) } } }),
            ("notes-shot", { hub in hub.isOpen = true; hub.tab = .notes; hub.notes.text = "Make this button bigger"
                _ = hub.notes.attach(URL(fileURLWithPath: "\(folder)/open-song.png"))
                hub.notes.begin(at: CGPoint(x: 60, y: 60)); for x in stride(from: 60.0, to: 160, by: 4) { hub.notes.extend(to: CGPoint(x: x, y: 60 + 10 * sin(x / 9))) } }),
            ("meetings", { hub in hub.isOpen = true; hub.showMeetings()
                hub.notes.recorder.show([Recording(folder: URL(fileURLWithPath: "/a"), date: .now, text: "Meeting\n\n[0:00] Me: Shall we start with the logo?", isSent: false),
                                         Recording(folder: URL(fileURLWithPath: "/b"), date: .now.addingTimeInterval(-90000), text: "Meeting\n\n[0:04] Others: The boards ship on Friday, and the new site goes live after that", isSent: true)]) }),
            ("meeting-live", { hub in hub.isOpen = true; hub.showMeetings()
                var said = Transcript()
                said.add(.init(start: 2, end: 6, text: "Shall we start with the logo?", isMine: true))
                said.add(.init(start: 7, end: 14, text: "Yes. I like the second one, but the blue is too dark.", isMine: false))
                hub.notes.recorder.show([], recording: said) }),
            ("meeting-beside", { hub in hub.notes.recorder.show([], recording: Transcript()) }),
            ("notes-sent", { $0.isOpen = true; $0.tab = .notes; $0.notes.delivery = .savedOnly }),
            ("notes-shot-sent", { $0.isOpen = true; $0.tab = .notes; _ = $0.notes.attach(URL(fileURLWithPath: "\(folder)/open-song.png")); $0.notes.delivery = .savedOnly }),
            ("you", { $0.isOpen = true; $0.tab = .you; $0.wellness.setMood(3); $0.wellness.drink(5)
                let day = DayLog.key(.now)
                var health = HealthReading()
                for (kind, value) in [(HealthPart.Kind.move, "412.4"), (.exercise, "22"), (.steps, "8,123"), (.heart, "64")] { _ = health.take(HealthPart(kind: kind, now: "\(day) 22:50", days: day, values: value)) }
                _ = health.take(HealthPart(kind: .stand, now: "\(day) 22:50", days: Array(repeating: day, count: 9).joined(separator: "\n"), values: Array(repeating: "Stood", count: 9).joined(separator: "\n")))
                $0.wellness.reading = health }),
            ("you-journal", { $0.isOpen = true; $0.tab = .you; $0.wellness.page = .history; $0.wellness.setMood(4); $0.wellness.drink(6)
                $0.wellness.write(Journal.page(Journal.page("Before the log button", adding: "Built a journal into my notch.", at: "9:12 AM"), adding: "Skied in my head all day. Tomorrow for real, if the snow holds and the van starts in the cold.", at: "10:42 PM"), on: DayLog.key(.now))
                $0.wellness.write("Old one", on: DayLog.key(.now - 86400)); $0.wellness.write("Older one", on: DayLog.key(.now - 5 * 86400)) }),
            ("battery", { $0.isOpen = true; $0.tab = .battery; $0.battery.percent = 67; $0.battery.minutes = 221
                var phone = Device(name: "iPhone", symbol: "iphone", isSound: false, main: 74); phone.isCharging = true; phone.isPluggedIn = true
                var own = Power(); own.charge = 9; own.minutes = 104; own.health = 74; own.cycles = 1682; phone.power = own
                var power = Power(); power.use = 25.6; power.cycles = 636; power.charged = 2544; $0.battery.power = power; $0.battery.health = 86
                $0.phone.last = .init(phone: phone, watch: Device(name: "Apple Watch", symbol: "applewatch", isSound: false, main: 58), at: .now)
                $0.devices.all = [Device(name: "AirPods Pro", symbol: "airpodspro", left: 90, right: 85, box: 40), Device(name: "Magic Keyboard", symbol: "keyboard", isSound: false, main: 18), Device(name: "Magic Trackpad", symbol: "rectangle.and.hand.point.up.left", isSound: false, main: 71)] }),
            ("battery-alone", { $0.isOpen = true; $0.tab = .battery; $0.battery.percent = 85; $0.battery.isPluggedIn = true; $0.battery.isCharging = true; $0.battery.minutes = 65; var power = Power(); power.use = 18.2; power.charge = 61; power.charger = 96; power.cycles = 636; $0.battery.power = power; $0.battery.health = 86 }),
            ("report-week", { $0.isOpen = true; $0.tab = .you; $0.wellness.page = .report; $0.wellness.pretendMonth() }),
            ("devices", { $0.isOpen = true; $0.player.track = song; $0.player.track?.app = "Spotify"; $0.showsDevices = true
                let kitchen = PlayingOn.Answer.other(.init(name: "Kitchen", symbol: "hifispeaker.fill"))
                $0.spotify.pretend(.ready, place: kitchen, devices: [.init(id: "1", place: .other(.init(name: "Echo Dot", symbol: "hifispeaker.fill"))), .init(id: "2", place: kitchen), .init(id: "3", place: .thisMac),
                                                                     .init(id: "4", place: .other(.init(name: "[LG] webOS TV with a long name", symbol: "tv"))), .init(id: "5", place: .other(.init(name: "Phone", symbol: "iphone")))]) }),
            ("queue", { $0.isOpen = true; $0.player.track = song; $0.showsQueue = true; $0.spotify.pretend(.ready, next: songs) }),
            ("queue-search", { $0.isOpen = true; $0.player.track = song; $0.showsQueue = true; $0.spotify.pretend(.ready, next: songs, found: songs.reversed(), words: "snow") }),
            ("queue-setup", { $0.isOpen = true; $0.player.track = song; $0.showsQueue = true }),
            ("queue-signin", { $0.isOpen = true; $0.player.track = song; $0.showsQueue = true; $0.spotify.pretend(.signedOut) }),
            ("settings-general", { $0.isOpen = true; $0.tab = .settings }),
            ("settings-beside", { $0.isOpen = true; $0.tab = .settings; $0.settingsPage = .beside }),
            ("settings-home", { $0.isOpen = true; $0.tab = .settings; $0.settingsPage = .home; $0.spotify.pretend(.ready, next: songs) }),
            ("settings-files", { $0.isOpen = true; $0.tab = .settings; $0.settingsPage = .files }),
            ("settings-health", { $0.isOpen = true; $0.tab = .settings; $0.settingsPage = .health }),
            ("settings-checkin", { $0.isOpen = true; $0.tab = .settings; $0.settingsPage = .checkIn }),
            ("settings-permissions", { $0.isOpen = true; $0.tab = .settings; $0.settingsPage = .permissions }),
            ("launch", { $0.isOpen = true; $0.tab = .launch; for text in ["file:///System/Applications/Music.app", "file:///System/Applications/Notes.app", "https://github.com", "example.com", "file:///Applications/", "file:///System/Applications/Calendar.app", "https://www.apple.com"] { $0.launcher.add(LaunchItem(text)!) } }),
            ("launch-empty", { $0.isOpen = true; $0.tab = .launch }),
            ("you-empty", { $0.isOpen = true; $0.tab = .you }),
            ("nudge-beside", { $0.notice = Notice(symbol: "", text: CheckIn.Step.mood.question, step: .mood) }),
            ("nudge-journal", { $0.notice = Notice(symbol: "", text: CheckIn.Step.journal.question, step: .journal) }),
            ("airpods-beside", { $0.notice = Notice(symbol: "airpodspro", isGood: true, text: "85%") }),
            ("wifi-beside", { $0.notice = Notice(symbol: "iphone.gen3", text: "New Wi-Fi", isHealth: true) }),
            ("stand-beside", { $0.notice = Notice(symbol: "figure.stand", text: "Stand") }),
            ("shot-new", { $0.isOpen = true; $0.tab = .shelf; $0.shot = Hub.Shot(file: URL(fileURLWithPath: "\(folder)/open-song.png"), isCopied: true) }),
            ("shelf-shots", { $0.isOpen = true; $0.tab = .shelf; $0.shelf.addShot(URL(fileURLWithPath: "\(folder)/open-song.png")); $0.shelf.addShot(URL(fileURLWithPath: "\(folder)/claude-list.png")) }),
            ("shelf-empty", { $0.isOpen = true; $0.tab = .shelf }),
            ("shelf-files", { $0.isOpen = true; $0.tab = .shelf
                $0.shelf.add(["/System/Applications/Music.app", "/etc/hosts", "/Applications", "/System/Library/CoreServices/SystemVersion.plist"].map { URL(fileURLWithPath: $0) }) }),
            ("hint", { $0.isOpen = true; $0.player.track = song; Hint.shared.show("The name of a button", at: CGRect(x: 576, y: 2, width: 28, height: 28)) }),
        ]
        let size = NotchLayout(notch: CGRect(x: 0, y: 0, width: 185, height: 32)).window.size
        for (name, prepare) in samples {
            let hub = Hub(shelf: Shelf(key: nil), clipboard: Clipboard(board: NSPasteboard(name: .init("local.notchhub.preview"))), notes: Notes(folder: nil), wellness: Wellness(file: nil), spotify: Spotify(file: nil), launcher: Launcher(items: []))
            let showsReminders = UserDefaults.standard.object(forKey: "showsReminders")
            hub.showsReminders = false
            if name != "open-empty" { hub.weather.report = weather }
            if let text = Hint.shared.text { Hint.shared.hide(text) }
            prepare(hub)
            UserDefaults.standard.set(showsReminders, forKey: "showsReminders")
            await picture(of: HubView(hub: hub, notch: CGSize(width: 185, height: 32)).background(Color.teal), size: size, to: "\(folder)/\(name).png")
        }

        let skipping = Hub(shelf: Shelf(key: nil), clipboard: Clipboard(board: NSPasteboard(name: .init("local.notchhub.preview"))), notes: Notes(folder: nil), wellness: Wellness(file: nil), spotify: Spotify(file: nil))
        skipping.spotify.pretend(.ready, next: songs)
        skipping.spotify.remove(at: 1)
        let removed = Track(title: songs[1].title, artist: songs[1].artists[0], isPlaying: true, duration: 0, position: 0, readAt: .now, app: "Spotify")
        skipping.player.onSong(removed) // uses up the skip, so asking again says no
        print("queue check:", skipping.spotify.next.count == songs.count - 1 && !skipping.spotify.skips(removed) ? "pass" : "FAIL")

        let short = Spotify(file: nil), likedSongs = (0..<40).map { QueueSong(uri: "spotify:track:liked\($0)", title: "Liked \($0)", artists: ["Ann"]) }
        short.pretend(.ready, next: Array(songs.prefix(3)), liked: likedSongs)
        let isFull = short.next.count == 20 && short.own == 3
        short.remove(at: 5); short.remove(at: 0)
        print("20 songs check:", isFull && short.next.count == 20 && short.own == 2 && !short.next.contains(likedSongs[2]) ? "pass" : "FAIL")

        // The heart has to be there in the same moment as the song.
        skipping.spotify.pretend(.ready, next: songs, likes: [(songs[0], true), (songs[2], false)])
        let hearts = [0, 2, 3].map { index in
            skipping.player.onSong(Track(title: songs[index].title, artist: songs[index].artists[0], isPlaying: true, duration: 0, position: 0, readAt: .now, app: "Spotify"))
            return skipping.spotify.isLiked
        }
        print("heart check:", hearts == [true, false, nil] ? "pass" : "FAIL \(hearts)")

        // The history, from a made-up notes project.
        let sample = FileManager.default.temporaryDirectory.appending(path: "notch-history-\(getpid())"), outbox = Outbox(project: sample)
        for name in ["inbox", "archive"] { try? FileManager.default.createDirectory(at: sample.appending(path: name), withIntermediateDirectories: true) }
        let wave = Notes.picture(of: [.init(color: 1, points: stride(from: 0.0, to: 160, by: 4).map { CGPoint(x: $0, y: 30 + 20 * sin($0 / 15)) })])
        try? outbox.write(text: "Sort me later\nwith a second line", picture: nil, at: .now - 86_400 * 3)
        for file in (try? FileManager.default.contentsOfDirectory(at: sample.appending(path: "inbox"), includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.moveItem(at: file, to: sample.appending(path: "archive/\(file.lastPathComponent)")) }
        try? outbox.write(text: "Buy wax by Friday\nLogo idea: a wave", picture: wave)
        try? outbox.write(text: "", picture: wave, at: .now - 60)
        try? Data("# To do\n- [ ] Buy wax ([note](archive/a.md))\n- [x] Call Sam\n".utf8).write(to: sample.appending(path: "todo.md"))
        try? Data("# Ideas\n\n## Ski club\n- Logo with a wave\n".utf8).write(to: sample.appending(path: "ideas.md"))
        let keeper = Notes(folder: nil, outbox: outbox), past = await keeper.history()
        func at(_ page: NotesHistoryView.Page) -> Notes { let notes = Notes(folder: nil, outbox: outbox); notes.historyPage = page; return notes }
        for (name, view) in [("history-sent", AnyView(NotesHistoryView(notes: keeper) {})), ("history-todo", AnyView(NotesHistoryView(notes: at(.todo)) {})),
                             ("history-ideas", AnyView(NotesHistoryView(notes: at(.ideas)) {})), ("history-empty", AnyView(NotesHistoryView(notes: at(.reminders)) {})),
                             ("history-note", AnyView(NoteDetail(note: past!.sent[0]) {} save: { _ in } delete: {}))] {
            await picture(of: view.frame(width: 580, height: 160).padding(20).background(.black).environment(\.colorScheme, .dark), size: CGSize(width: 620, height: 200), to: "\(folder)/\(name).png")
        }
        print("history check: \(past?.sent.map(\.isSorted) == [false, false, true] && past?.sent[0].text == "Buy wax by Friday\nLogo idea: a wave" && past?.todo.count == 2 ? "pass" : "FAIL")")
        // A sorted note that is changed goes back to the inbox, with its title and drawing.
        let old = past!.sent[2], editor = Outbox(project: sample)
        try? editor.change(old, to: "New words")
        try? editor.change(past!.sent[1], to: "Now with words")
        let edited = await keeper.history()
        print("edit check: \(edited?.sent.map(\.id) == past!.sent.map(\.id) && edited?.sent[2].text == "New words" && edited?.sent[2].isSorted == false && edited?.sent[1].text == "Now with words" && edited?.sent[1].picture != nil ? "pass" : "FAIL")")
        // Deleting moves the files away and takes only this note's points off the lists.
        let gone = past!.sent[0], bin = sample.appending(path: "bin")
        try? FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try? Data("# To do\n- [ ] One ([note](archive/\(gone.id).md))\n- [ ] Two\n- [ ] Three\n".utf8).write(to: sample.appending(path: "todo.md"))
        let remover = Outbox(project: sample, trash: { try FileManager.default.moveItem(at: $0, to: bin.appending(path: $0.lastPathComponent)) })
        try? remover.delete(gone)
        try? remover.delete(ListLine(.open, "Three"), from: "todo.md")
        let left = await keeper.history()
        print("delete check: \(left?.sent.map(\.id) == past!.sent.dropFirst().map(\.id) && left?.todo == [ListLine(.open, "Two")] && (try? FileManager.default.contentsOfDirectory(atPath: bin.path))?.count == 2 ? "pass" : "FAIL")")
        try? FileManager.default.removeItem(at: sample)

        let place = FileManager.default.temporaryDirectory.appending(path: "notch-notes-\(getpid())")
        let notes = Notes(folder: place)
        notes.text = "one"; notes.begin(at: .zero); notes.extend(to: CGPoint(x: 9, y: 9)); notes.clearDrawing(); notes.undo(); notes.save()
        let again = Notes(folder: place)
        print("notes check: \(again.text == "one" && again.strokes == notes.strokes && again.strokes.first?.points.count == 2 ? "pass" : "FAIL")")
        // A pretend notes project that is not on GitHub: a note is kept while the project is missing, then written, and the page cleared.
        let project = place.appending(path: "project"), inbox = project.appending(path: "inbox")
        let sender = Notes(folder: place, outbox: Outbox(project: project))
        await sender.send()
        let isKept = sender.delivery == .noProject && sender.text == "one" && !sender.strokes.isEmpty
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        await sender.send()
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: inbox.path)) ?? []).sorted()
        let written = files.first.flatMap { try? String(contentsOf: inbox.appending(path: $0), encoding: .utf8) } ?? ""
        let isWritten = files.count == 2 && written.contains("\n\none\n\n![Drawing](\(files[1]))") && sender.delivery == .savedOnly
        print("send check: \(isKept && isWritten && sender.text.isEmpty && sender.strokes.isEmpty && !sender.canSend ? "pass" : "FAIL")")
        try? FileManager.default.removeItem(at: place)
        let board = NSPasteboard(name: .init("local.notchhub.preview")), clipboard = Clipboard(board: board)
        func put(_ text: String, _ type: String? = nil) {
            board.clearContents()
            board.setString(text, forType: .string)
            if let type { board.setString("", forType: .init(type)) }
            clipboard.look()
        }
        put("before")
        clipboard.turn(on: true)
        clipboard.look()
        for text in ["one", "two", "one"] { put(text) }
        put("password", "org.nspasteboard.ConcealedType")
        clipboard.copy(clipboard.items[1])
        print("clipboard check: \(clipboard.items.map(\.text) == ["two", "one"] && board.string(forType: .string) == "two" ? "pass" : "FAIL")")
        board.releaseGlobally()
    }

    static func picture(of view: some View, size: CGSize, to file: String, wait: Double = 0.4) async {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        try? await Task.sleep(for: .seconds(wait))
        if let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: picture)
            try? picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
        }
        window.close()
    }
}
