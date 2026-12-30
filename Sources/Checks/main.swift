import Foundation
import NotchCore

var failures = 0
func check(_ name: String, _ condition: Bool) {
    print(condition ? "pass  \(name)" : "FAIL  \(name)")
    if !condition { failures += 1 }
}

let now = Date(timeIntervalSince1970: 1_000_000)

check("clock", clock(245) == "4:05" && clock(3723) == "1:02:03" && clock(-3) == "0:00")

let song = Track(report: ["title": "A", "artist": "B", "playing": true, "duration": 200.0, "elapsed": 12.5, "timestamp": now.timeIntervalSince1970 - 5, "app": "Safari"], at: now)
check("song is read", song?.title == "A" && song?.artist == "B" && song?.app == "Safari")
check("playing song moves on", song?.position(at: now + 10) == 27.5)
check("song stops at its end", song?.position(at: now + 900) == 200)
let paused = Track(report: ["title": "A", "elapsed": 12.5], at: now)
check("paused song stays", paused?.position(at: now + 10) == 12.5)
check("no song", Track(report: [:], at: now) == nil)

check("keys are read", MediaKey.read(0x20A00).map { $0 == (.brightnessUp, true) } == true && MediaKey.read(0x70B00).map { $0 == (.mute, false) } == true && MediaKey.read(0x100A00) == nil)
check("steps", MediaKey.step(0.5, up: true, fine: false) == 0.5625 && MediaKey.step(0.51, up: false, fine: false) == 0.5 && MediaKey.step(0.5, up: true, fine: true) == 0.515625)
check("steps end at both ends", MediaKey.step(1, up: true, fine: false) == 1 && MediaKey.step(0, up: false, fine: false) == 0 && MediaKey.step(Double(Float(0.0625)), up: false, fine: false) == 0)

let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
let layout = NotchLayout(screen: screen, left: CGRect(x: 0, y: 950, width: 663.5, height: 32), right: CGRect(x: 848.5, y: 950, width: 663.5, height: 32))
check("notch is found", layout?.notch == CGRect(x: 663.5, y: 950, width: 185, height: 32))
check("no notch, no panel", NotchLayout(screen: screen, left: nil, right: nil) == nil)
check("pointer at the very top opens", layout?.opens(at: CGPoint(x: 756, y: 982)) == true)
check("pointer in the menu bar does not", layout?.opens(at: CGPoint(x: 600, y: 970)) == false)
check("panel keeps open inside only", layout?.keepsOpen(at: CGPoint(x: 600, y: 850)) == true && layout?.keepsOpen(at: CGPoint(x: 756, y: 700)) == false)

check("strips beside the notch open too", layout?.opens(at: CGPoint(x: 640, y: 970), left: 40) == true && layout?.opens(at: CGPoint(x: 640, y: 970)) == false)
check("a file opens it from near by", layout?.catchesFile(at: CGPoint(x: 620, y: 930)) == true && layout?.catchesFile(at: CGPoint(x: 400, y: 930)) == false)

let noteFile = URL(fileURLWithPath: "/n/archive/2026-12-26-212505.md")
let sentNote = SentNote(file: noteFile, contents: "# Note from Saturday 2026-12-26 21:25\n\nBuy wax\n# Mine\n\n![Drawing](2026-12-26-212505.png)\n", isSorted: true)
check("sent note", sentNote?.text == "Buy wax\n# Mine" && sentNote?.picture?.path == "/n/archive/2026-12-26-212505.png")
check("sent note with a picture elsewhere", SentNote(file: noteFile, contents: "![Drawing](../../secret.png)", isSorted: true)?.picture == nil)
check("other files are not notes", SentNote(file: URL(fileURLWithPath: "/n/inbox/readme.md"), contents: "x", isSorted: false) == nil)
let ticks = "# T\n- [ ] A ([note](archive/a.md))\n- [x] B\n- C"
check("tick a line", ListLine(.open, "A").toggled(in: ticks) == ticks.replacingOccurrences(of: "[ ]", with: "[x]") && ListLine(.done, "B").toggled(in: ticks) == ticks.replacingOccurrences(of: "[x]", with: "[ ]"))
check("an idea has no tick", ListLine(.plain, "C").toggled(in: ticks) == ticks)
let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 12))!
check("due reminders", ListLine.due(in: "- [ ] 2026-12-30 15:00: Call\n- [ ] 2026-12-31: Later\n- [x] 2026-12-30: Ticked\n- [ ] 2026-12-29: Late\n- [ ] No date\n- [ ] 2026-12-30: Rent", at: noon).map { $0.due!.text } == ["Late", "Rent", "Call"])
check("list lines", ListLine.all(in: "# To do\n\n## Shop\n- [ ] Buy wax (2) ([note](archive/a.md))\n- [x] Call\n- An idea\nother") == [.init(.heading, "Shop"), .init(.open, "Buy wax (2)"), .init(.done, "Call"), .init(.plain, "An idea")])
check("a deleted note takes its points along", ListLine.removing(note: "a", from: "# T\n- [ ] 1 ([note](archive/a.md))\n- 2 ([note](archive/a.md), [note](archive/b.md))\n- 3\n") == "# T\n- 2 ([note](archive/a.md), [note](archive/b.md))\n- 3\n")
check("one line leaves a list", ListLine(.open, "Same").removed(from: "- [ ] Same ([note](archive/a.md))\n- [ ] Same\n- [ ] Else") == "- [ ] Same\n- [ ] Else")
let record = #"""
{"type":"custom-title","customTitle":"Mac Notch","sessionId":"x"}
{"type":"last-prompt","lastPrompt":"\nmake it **better**\nplease"}
{"type":"call-started","name":"Read","input":{"file_path":"/a/App.swift"}}
{"parentUuid":"1","isSidechain":false,"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"## Done.\nMore"}]}}
{"parentUuid":"1","isSidechain":true,"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"helper"}]}}
{"type":"relocated","relocatedCwd":"/a/notch-hub"}
{"type":"custom-title","custom
"""#
let chat = ClaudeChat(record: Data(record.utf8))
check("chat record", chat == ClaudeChat(title: "Mac Notch", project: "notch-hub", ask: "make it better", step: ClaudeActivity.describe(tool: "Read", input: ["file_path": "/a/App.swift"]), reply: "Done."))
check("unknown chat record", ClaudeChat(record: Data("[]\nnot json\n{}".utf8)) == ClaudeChat())
check("call link in notes", joinLink(in: [nil, "Room 4", "Join: https://us02web.zoom.us/j/123?pwd=a then talk"])?.absoluteString == "https://us02web.zoom.us/j/123?pwd=a")
check("look-alike link is refused", joinLink(in: ["https://zoom.us.example.com/j/1", "https://notzoom.us/j/1", "http://zoom.us/j/1"]) == nil)

func event(_ name: String, _ id: String = "s-1", _ folder: String = "/Users/me/app") -> Data {
    Data(#"{"session_id":"\#(id)","hook_event_name":"\#(name)","cwd":"\#(folder)","prompt":"secret"}"#.utf8)
}
let folder = ClaudeFolder(url: FileManager.default.temporaryDirectory.appending(path: "notch-hub-checks-\(getpid())"))
func send(_ data: Data, after seconds: TimeInterval, process: Int32? = 7) {
    try? folder.apply(ClaudeSession.change(event: data, process: process, app: "x", at: now + seconds, old: folder.read))
}
func known() -> [ClaudeSession] { folder.sessions(at: now + 100) { $0 == 7 } }
send(event("UserPromptSubmit"), after: 0)
send(event("PostToolBatch", "s-1", "/Users/me/app/deeper"), after: 5)
check("Claude works", known() == [ClaudeSession(id: "s-1", project: "app", state: .working, since: now, process: 7, app: "x", heardAt: now + 5)])
send(event("UserPromptSubmit", "s-2"), after: 6)
send(event("PermissionRequest"), after: 9)
check("Claude that waits comes first", known().map(\.id) == ["s-1", "s-2"] && known().first?.state == .waiting && known().first?.since == now + 9)
send(event("PostToolBatch"), after: 10); send(event("Stop"), after: 20)
check("Claude is done", folder.read("s-1")?.state == .done)
send(event("SubagentStop"), after: 21); send(event("Stop", "../evil"), after: 21); send(Data("junk".utf8), after: 21)
check("other events and bad ids change nothing", folder.read("s-1")?.state == .done && known().count == 2)
check("prompts are not kept", (try? String(contentsOf: folder.url.appending(path: "s-1.json"), encoding: .utf8))?.contains("secret") == false)
send(event("SessionEnd"), after: 30)
check("an ended session goes", known().map(\.id) == ["s-2"])
send(event("UserPromptSubmit", "s-3"), after: 31, process: 8)
check("a crashed session goes", known().map(\.id) == ["s-2"] && folder.read("s-3") == nil)

func tool(_ name: String, _ input: String) -> Data {
    Data(#"{"session_id":"s-9","hook_event_name":"PreToolUse","cwd":"/x/app","tool_name":"\#(name)","tool_input":\#(input)}"#.utf8)
}
send(tool("Bash", #"{"command":"swift test --secret","description":"Run the tests"}"#), after: 40)
check("the step is shown, not the command", folder.read("s-9")?.activity == "Run the tests" && folder.read("s-9")?.state == .working)
send(tool("Edit", #"{"file_path":"/x/app/Main.swift"}"#), after: 41)
check("edited file", folder.read("s-9")?.activity == "Editing Main.swift" && folder.read("s-9")?.since == now + 40 && folder.read("s-9")?.heardAt == now + 41)
send(tool("AskUserQuestion", "{}"), after: 42); send(tool("Read", "{}"), after: 43)
check("a question stays open while a helper reads", folder.read("s-9")?.state == .waiting)
send(event("Stop", "s-9"), after: 44)
check("the step goes at the end", folder.read("s-9")?.activity == nil && folder.read("s-9")?.state == .done)
send(event("SessionEnd", "s-9"), after: 45)
check("long steps are cut", ClaudeActivity.describe(tool: "Bash", input: ["description": String(repeating: "a", count: 200)]).count == 80)

let sky = WeatherReport(json: Data(#"{"current":{"temperature_2m":5.8,"weather_code":0,"is_day":0},"daily":{"temperature_2m_max":[11.0],"temperature_2m_min":[5.6],"sunrise":[1798358743],"sunset":[1798387036],"precipitation_probability_max":[null]}}"#.utf8))
check("weather is read", sky?.high == 11 && sky?.rain == nil && sky?.look.text == "Clear" && sky?.sunset == Date(timeIntervalSince1970: 1798387036))
check("no weather", WeatherReport(json: Data("{}".utf8)) == nil)
let place = WeatherReport.address(latitude: 12.3456, longitude: -65.4321, inFahrenheit: true).absoluteString
check("only the rough position is sent", place.contains("latitude=12.3&longitude=-65.4&") && !place.contains("12.34") && place.hasSuffix("fahrenheit"))

func question(_ input: String, tool: String = "Bash", extra: String = "") -> Data {
    Data(#"{"session_id":"s-2","hook_event_name":"PermissionRequest","tool_name":"\#(tool)","tool_input":\#(input)\#(extra)}"#.utf8)
}
func makeAsk(_ data: Data) -> ClaudeAsk? { ClaudeAsk(event: data, project: "app", helper: 7, at: now) }
check("question shows command and the rest", makeAsk(question(#"{"command":"ls -l","timeout":5,"description":"List"}"#))?.detail == "ls -l\ndescription: List\ntimeout: 5")
check("hidden characters are shown", makeAsk(question(#"{"command":"ls \u202Egnp"}"#))?.detail == "ls ⟨U+202E⟩gnp")
check("too long or not a yes-no question is left to Claude", makeAsk(question(#"{"command":"\#(String(repeating: "x", count: 20_001))"}"#)) == nil
    && makeAsk(question("{}", tool: "AskUserQuestion")) == nil && makeAsk(event("Stop")) == nil)
let first = makeAsk(question(#"{"command":"one"}"#))!, second = makeAsk(question(#"{"command":"two"}"#, extra: #","agent_id":"a"}"#.dropLast().description))!
send(event("PermissionRequest", "s-2"), after: 40)
try folder.ask(first); try folder.ask(second)
check("no answer at first", folder.answer(to: first) == nil && folder.asks { $0 == 7 }.count == 2)
try folder.answer(first, .deny)
check("answer goes to its own question", folder.answer(to: first) == .deny && folder.answer(to: second) == nil)
folder.close(first)
check("still waits for the other question", folder.read("s-2")?.state == .waiting && !folder.isOpen(first))
folder.settleAsks(event: event("PostToolBatch", "s-2"))
check("another agent's step does not settle it", folder.isOpen(second))
folder.settleAsks(event: event("PostToolBatch", "s-1")); folder.settleAsks(event: event("Stop", "s-2"))
check("the end of the turn does", !folder.isOpen(second) && folder.read("s-2")?.state == .working)
try folder.ask(first)
check("question of a stopped helper goes", folder.asks { _ in false }.isEmpty && !folder.isOpen(first))
check("replies", String(decoding: ClaudeAsk.reply(.allow), as: UTF8.self) == #"{"hookSpecificOutput":{"decision":{"behavior":"allow"},"hookEventName":"PermissionRequest"}}"#)
try? FileManager.default.removeItem(at: folder.url)

var newYork = Calendar(identifier: .gregorian)
newYork.timeZone = TimeZone(identifier: "America/New_York")!
let midday = newYork.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12))!
let year = (0..<DailyWord.all.count).map { DailyWord.line(on: newYork.date(byAdding: .day, value: $0, to: midday)!, calendar: newYork) }
check("a new line each day, none twice in a round", Set(year).count == DailyWord.all.count)
check("the same line all day", DailyWord.line(on: midday.addingTimeInterval(-11.9 * 3600), calendar: newYork) == year[0] && DailyWord.line(on: midday.addingTimeInterval(11.9 * 3600), calendar: newYork) == year[0])
check("lines are short", DailyWord.all.allSatisfy { $0.count <= 60 })

func hello(_ hour: Int, _ name: String = "Sam Example") -> String { Greeting.text(at: newYork.date(bySettingHour: hour, minute: 0, second: 0, of: midday)!, fullName: name, calendar: newYork) }
check("hello fits the time of day", hello(5) == "Good morning, Sam" && hello(12) == "Good afternoon, Sam" && hello(17) == "Good evening, Sam" && hello(23) == "Up late, Sam" && hello(4) == "Up late, Sam")
check("hello without a name", hello(9, "") == "Good morning")

func part(_ kind: HealthPart.Kind, _ days: String, _ values: String, now: String = "2026-12-26 22:50") -> HealthPart { HealthPart(kind: kind, now: now, days: days, values: values) }
var health = HealthReading()
check("health steps of today", health.take(part(.steps, "2026-12-25\n2026-12-26", "1\n8,123")) && health.steps == 8123 && health.time == "22:50" && health.day == "2026-12-26")
check("health time", health.date.map { Calendar.current.dateComponents([.month, .day, .hour, .minute], from: $0) } == DateComponents(month: 12, day: 26, hour: 22, minute: 50))
check("health parts add up", health.take(part(.move, "2026-12-26", "1,312.4 kcal")) && health.move == 1312.4 && health.steps == 8123)
check("stand hours count", health.take(part(.stand, "2026-12-25\n2026-12-26\n2026-12-26\n2026-12-26", "Stood\nStood\nIdle\nStood")) && health.stand == 2)
check("a day without the Watch", health.take(part(.exercise, "2026-12-20", "45")) && health.exercise == nil && health.take(part(.heart, "", "")) && health.heart == nil && health.steps == 8123)
let before = health
check("health that does not fit together", !health.take(part(.steps, "2026-12-26\n2026-12-25", "1")) && !health.take(part(.steps, "Dec 26", "1")) && !health.take(part(.steps, "2026-12-26", "1", now: "now")) && health == before)
check("a new day starts empty", health.take(part(.steps, "2026-12-27", "12", now: "2026-12-27 08:00")) && health.steps == 12 && health.move == nil)
check("health numbers in other forms", health.take(part(.move, "2026-12-27", "312,4", now: "2026-12-27 08:00")) && health.move == 312.4 && health.take(part(.steps, "2026-12-27", "1.234.567", now: "2026-12-27 08:00")) && health.steps == 1_234_567)
func post(_ body: String, key: String = "secret", path: String = "/health", length: Int? = nil) -> HealthPost {
    HealthPost(Data("POST \(path) HTTP/1.1\r\nHost: a.local:8733\r\nx-NOTCH-key: \(key)\r\nContent-Length: \(length ?? body.utf8.count)\r\n\r\n\(body)".utf8), key: "secret")
}
let sentHealth = #"{"kind":"steps","now":"2026-12-26 22:50","days":"2026-12-26","values":"8,123"}"#
check("health over Wi-Fi", post(sentHealth) == .accepted(part(.steps, "2026-12-26", "8,123")))
check("a wrong key gets nothing", post(sentHealth, key: "secres") == .refused(403) && post(sentHealth, key: "") == .refused(403) && post(sentHealth, key: "secret2") == .refused(403))
check("no key set up takes nothing", HealthPost(Data("POST /health HTTP/1.1\r\nX-Notch-Key: \r\n\r\n".utf8), key: "") == .refused(403))
check("health in pieces waits", post(sentHealth, length: 500) == .partial && HealthPost(Data("POST /hea".utf8), key: "secret") == .partial)
check("health that is too long or not health", post("", length: 1 << 20) == .refused(413) && post("", length: -1) == .refused(411) && post("hello") == .refused(400) && post(#"{"kind":"hello","now":"","days":"","values":""}"#) == .refused(400) && post(sentHealth, path: "/other") == .refused(404))
check("endless health head", HealthPost(Data(repeating: 65, count: 9000), key: "secret") == .refused(431))
check("a new key each time", HealthPost.newKey().count == 64 && HealthPost.newKey() != HealthPost.newKey())
let pattern = try! Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/Notch Health.plist"))
func steps(_ data: Data?) -> [[String: Any]] {
    let all = data.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
    return (all?["WFWorkflowActions"] as? [[String: Any]] ?? []).compactMap { $0["WFWorkflowActionParameters"] as? [String: Any] }
}
let oneNetwork = HealthPost.shortcut(from: pattern, host: "My-Mac.local", networks: ["10.0.1."], key: "k123"), twoNetworks = HealthPost.shortcut(from: pattern, host: "My-Mac.local", networks: ["10.0.1.", "192.168.86."], key: "k123")
let filled = String(decoding: twoNetworks ?? Data(), as: UTF8.self)
func names(_ steps: [[String: Any]]) -> [String] { steps.compactMap { $0["UUID"] as? String } }
check("shortcut for this Mac", steps(oneNetwork).count == steps(pattern).count && names(steps(oneNetwork)) == names(steps(pattern)) && steps(oneNetwork).contains { $0["WFURL"] as? String == "http://My-Mac.local:8733/health" })
check("shortcut for two networks", steps(twoNetworks).count == steps(pattern).count * 2 - 1 && Set(names(steps(twoNetworks))).count == names(steps(twoNetworks)).count && !filled.contains("NOTCH_")
    && filled.contains("<string>10.0.1.</string>") && filled.contains("<string>192.168.86.</string>") && steps(twoNetworks).filter { $0["WFControlFlowMode"] as? Int == 0 }.count == 2)
// Every result a step uses has to come from a step before it.
var made: Set<String> = [], isWhole = true
for step in steps(twoNetworks) {
    var rest = step; rest["UUID"] = nil
    let words = (try? PropertyListSerialization.data(fromPropertyList: rest, format: .xml, options: 0)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    for use in words.matches(of: #/<key>OutputUUID</key>\s*<string>([^<]+)</string>/#) where !made.contains(String(use.1)) { isWhole = false }
    if let name = step["UUID"] as? String { made.insert(name) }
}
check("shortcut copies use their own steps", isWhole && made.count > 20)
check("no shortcut without a good address", HealthPost.shortcut(from: pattern, host: "<a>", networks: ["10.0.1."], key: "k") == nil && HealthPost.shortcut(from: pattern, host: "a", networks: [], key: "k") == nil
    && HealthPost.shortcut(from: pattern, host: "a", networks: ["10.", "x"], key: "k") == nil && HealthPost.shortcut(from: Data("NOTCH_HOST".utf8), host: "a", networks: ["10."], key: "k") == nil)
var places = HealthPlaces([])
let isQuietNew = places.isNew("10.0.1.", quiet: 3 * 86_400) && !places.isNew("10.0.1.", quiet: 3600) && !places.isNew("10.0.1.", quiet: nil)
places.heard(on: "192.168.86."); places.heard(on: "10.0.1.")
check("networks are remembered", isQuietNew && !places.isNew("192.168.86.", quiet: 9e9) && places.isNew("192.168.1.", quiet: 0) && places.all(with: "192.168.1.") == ["192.168.1.", "10.0.1.", "192.168.86."] && places.known.count == 2)
check("same network", HealthPost.network(address: "192.168.86.32", mask: "255.255.255.0") == "192.168.86." && HealthPost.network(address: "10.1.7.9", mask: "255.255.252.0") == "10.1." && HealthPost.network(address: "169.254.1.1", mask: "255.255.0.0") == nil && HealthPost.network(address: "fe80::1", mask: "") == nil)
let logged = Journal.page(Journal.page(nil, adding: " Good day \n", at: "9:12 AM"), adding: "Two\nlines", at: "22:40")
check("journal page", logged == "• 9:12 AM\nGood day\n\n• 22:40\nTwo\nlines")
check("journal entries", Journal.entries(logged) == [.init(time: "9:12 AM", text: "Good day"), .init(time: "22:40", text: "Two\nlines")] && Journal.entries("").isEmpty)
check("journal words from before the log button", Journal.entries("Old words\n\n" + logged).first == .init(time: nil, text: "Old words"))
var written = DayLog(mood: 4, water: 1), unlogged = DayLog(), empty = DayLog(mood: 2, water: 3)
written.journal = logged; unlogged.draft = "Half a thought "; empty.journal = " \n"
check("journal export", Journal.export(["2026-12-27": unlogged, "2026-12-26": empty, "2026-12-25": written], moods: ["Hard", "Low", "Okay", "Good", "Great"]) { DayLog.key($0) }
    == "2026-12-25\nMood: Great, Water: 1 glass\n\n9:12 AM\nGood day\n\n22:40\nTwo\nlines\n\n\n----------\n\n\n2026-12-27\n\nNot logged yet\nHalf a thought\n" && Journal.export(["2026-12-26": empty], moods: []) { _ in "" } == nil)
written.health = DayHealth(steps: 8123, move: 312.4)
check("day table", DayLog.table(["2026-12-27": unlogged, "2026-12-25": written], moods: ["Hard", "Low", "Okay", "Good", "Great"]).components(separatedBy: "\n").dropFirst() == ["2026-12-25,Great,1,8123,312.4,,,", "2026-12-27,,0,,,,,", ""])
let two = Journal.entries("Old words\n\n" + logged)
check("journal entry deleted", Journal.page("Old words\n\n" + logged, removing: two[1], at: 1) == "Old words\n\n• 22:40\nTwo\nlines" && Journal.page("Old words\n\n" + logged, removing: two[0], at: 0) == logged
    && Journal.page(logged, removing: two[0], at: 0) == logged && Journal.page("Old words", removing: two[0], at: 0) == nil)
check("a list with dots is not a time", Journal.entries("• 9:12\u{202f}PM\nBuy\n• 3 eggs\n• milk").count == 1)
var stand = StandClock(now: now)
func minutes(_ range: ClosedRange<Int>, idle: Double = 0) -> [Int] { range.filter { stand.isTime(at: now + Double($0) * 60, idle: idle) } }
check("stand up after an hour, then each half hour", minutes(1...125) == [60, 90, 120])
check("it goes on until there is a break", minutes(126...186) == [150, 180])
check("time away is a break", minutes(187...187, idle: 400).isEmpty && minutes(188...240).isEmpty)
check("so is sleep", minutes(300...350).isEmpty)
var full = DayLog(mood: 4, water: 8); full.journal = "Snow."
let weeks = HealthReading.days(in: part(.steps, "2026-12-24\n2026-12-25\n2026-12-26", "5,000\n6,000\n4,742"))
check("steps of each day", weeks == ["2026-12-24": DayHealth(steps: 5000), "2026-12-25": DayHealth(steps: 6000), "2026-12-26": DayHealth(steps: 4742)])
check("stand hours of each day", HealthReading.days(in: part(.stand, "2026-12-25\n2026-12-26\n2026-12-26", "Stood\nStood\nIdle")).mapValues(\.stand) == ["2026-12-25": 1, "2026-12-26": 1])
check("no days in a battery or in nonsense", HealthReading.days(in: part(.battery, "2026-12-26", "85")).isEmpty && HealthReading.days(in: part(.steps, "2026-12-26", "1\n2")).isEmpty)
var grown = DayHealth(steps: 5000, heart: 60); grown.merge(DayHealth(steps: 900, move: 200, heart: 70))
check("a day only grows", grown == DayHealth(steps: 5000, move: 200, heart: 70))
let reported = Report.days(7, until: midday, calendar: newYork), older = Report.days(7, back: 1, until: midday, calendar: newYork)
check("days of a report", reported.count == 7 && DayLog.key(reported[6], calendar: newYork) == "2026-12-26" && DayLog.key(older[6], calendar: newYork) == "2026-12-19")
check("average without the empty days", Report.average([2, nil, 4]) == 3 && Report.average([nil]) == nil)
let profiler = Data(#"{"SPBluetoothDataType":[{"device_connected":[{"My AirPods":{"device_batteryLevelCase":"40%","device_batteryLevelLeft":"90%","device_batteryLevelRight":"85%","device_minorType":"Headphones","device_productID":"0x2027","device_vendorID":"0x004C"}},{"Mouse":{"device_batteryLevelMain":"12%","device_minorType":"Mouse"}}],"device_not_connected":[{"Old":{"device_batteryLevelLeft":"10%"}}]}]}"#.utf8)
let devices = Device.connected(in: profiler)?.sorted { $0.name > $1.name }
check("AirPods and mouse levels", devices == [Device(name: "My AirPods", symbol: "airpodspro", left: 90, right: 85, box: 40), Device(name: "Mouse", symbol: "computermouse", isSound: false, main: 12)])
check("the emptier side counts", devices?.first?.percent == 85 && devices?.first?.detail == "Left 90%, right 85%, case 40%" && devices?.last?.detail == "")
check("no devices, and nonsense", Device.connected(in: Data(#"{"SPBluetoothDataType":[{}]}"#.utf8)) == [] && Device.connected(in: Data("no".utf8)) == nil)
var charged = HealthReading()
var waiting = Device(name: "iPhone", symbol: "iphone", isSound: false, main: 80); waiting.isPluggedIn = true; waiting.power = Power(["Voltage": 4000, "Amperage": -300])
check("plugged in but not charging yet", waiting.detail == "Plugged in")
waiting.main = 100
check("plugged in and full", waiting.detail == "Full")
let onBattery = Power(["Voltage": 11156, "Amperage": -2352, "CycleCount": 636, "IsCharging": false, "ExternalConnected": false, "TimeRemaining": 63, "AdapterDetails": [String: Any](),
    "BatteryData": ["AppleRawCurrentCapacity": 2544, "NominalChargeCapacity": 5143, "DesignCapacity": 6075], "PowerTelemetryData": ["SystemLoad": 25617]])
check("power on battery", onBattery?.use == 25.617 && onBattery?.charge == nil && onBattery?.charger == nil && onBattery?.minutes == nil && onBattery?.cycles == 636 && onBattery?.health == 85 && onBattery?.charged == 2544)
let atWall: [String: Any] = ["Voltage": 4016, "Amperage": 2238, "IsCharging": true, "ExternalConnected": true, "TimeRemaining": 104, "AdapterDetails": ["Watts": 15]]
check("power while charging", Power(atWall)?.charge.map(Power.watts) == "9.0 W" && Power(atWall)?.charger == 15 && Power(atWall)?.minutes == 104 && Power(atWall)?.use == nil)
check("time not known yet, and no battery", Power(atWall.merging(["TimeRemaining": 65535]) { $1 })?.minutes == nil && Power([:]) == nil)
check("watts without telemetry", Power(["Voltage": 10000, "Amperage": -2000])?.use == 20)
check("power in words", Power.watts(25.6) == "26 W" && Power.watts(1.21) == "1.2 W" && Power.time(144) == "2 h 24 min" && Power.time(60) == "1 h" && Power.time(5) == "5 min")
var chargingPhone = Device(name: "iPhone", symbol: "iphone", isSound: false, main: 29); chargingPhone.isCharging = true; chargingPhone.power = Power(atWall)
check("a charging iPhone in words", chargingPhone.detail == "Charging at 9.0 W, full in 1 h 44 min")
check("iPhone battery", charged.take(part(.battery, "2026-12-26", "85")) && charged.phone == 85 && charged.phoneAt == "2026-12-26 22:50" && charged.day.isEmpty)
check("the battery outlives the day", charged.take(part(.steps, "2026-12-27", "10", now: "2026-12-27 08:00")) && charged.phone == 85 && charged.steps == 10)
check("a battery as a fraction, and a wrong one", charged.take(part(.battery, "2026-12-27", "0.5")) && charged.phone == 50 && !charged.take(part(.battery, "2026-12-27", "850")) && charged.phone == 50)
check("numbers from before the battery still open", (try? JSONDecoder().decode(HealthReading.self, from: Data(#"{"steps":4742,"day":"2026-12-26","time":"23:53"}"#.utf8)))?.steps == 4742)
check("a full day has nothing missing", CheckIn.missing(full, glasses: 8).isEmpty && CheckIn.next(full, glasses: 8, hour: 20, after: nil) == nil)
check("an empty day misses all three", CheckIn.missing(DayLog(), glasses: 8) == [.mood, .water, .journal])
check("nudges take turns", CheckIn.next(DayLog(), glasses: 8, hour: 12, after: .mood) == .water && CheckIn.next(DayLog(), glasses: 8, hour: 12, after: .water) == .mood)
check("the only thing missing is asked again", CheckIn.next(DayLog(mood: 2, water: 8), glasses: 8, hour: 18, after: .journal) == .journal)
check("no journal nudge before five, none at night", CheckIn.next(DayLog(mood: 2, water: 8), glasses: 8, hour: 12, after: nil) == nil && CheckIn.next(DayLog(), glasses: 8, hour: 2, after: nil) == nil)
var nudge = NudgeClock()
let asked = (1...70).filter { _ in nudge.isTime(idle: 0, every: 30) }
check("a nudge after 5 minutes, then every 30", asked == [5, 35, 65])
check("no nudge while away", !(1...90).contains { _ in nudge.isTime(idle: 300, every: 30) })
check("day name and back", DayLog.key(midday, calendar: newYork) == "2026-12-26" && DayLog.date("2026-12-26", calendar: newYork).map { DayLog.key($0, calendar: newYork) } == "2026-12-26")
check("days from before the journal still open", (try? JSONDecoder().decode([String: DayLog].self, from: Data(#"{"2026-12-26":{"mood":3,"stands":1,"water":2}}"#.utf8)))?["2026-12-26"] == DayLog(mood: 3, water: 2, stands: 1))

func place(_ name: String, _ kind: String) -> PlayingOn.Answer? { PlayingOn.spotify(Data("{\"device\":{\"name\":\"\(name)\",\"type\":\"\(kind)\"},\"is_playing\":true}".utf8), thisMac: "Ann\u{2019}s MacBook Pro") }
check("spotify on this Mac", place("Ann's MacBook Pro", "Computer") == .thisMac && PlayingOn.spotify(Data(), thisMac: "Mac") == .thisMac)
check("spotify somewhere else", place("Ann's iPhone", "Smartphone") == .other(.init(name: "Ann's iPhone", symbol: "iphone")) && place("Office", "Computer") == .other(.init(name: "Office", symbol: "desktopcomputer")) && place("Kitchen", "Speaker") == .other(.init(name: "Kitchen", symbol: "hifispeaker.fill")))
check("spotify devices", PlayingOn.choices(Data(#"{"devices":[{"id":"a","name":"Mac","type":"Computer"},{"id":null,"name":"No id","type":"TV"},{"id":"b","name":"Locked","type":"TV","is_restricted":true},{"id":"c","name":"Kitchen","type":"CastAudio","is_restricted":false}]}"#.utf8), thisMac: "Mac")
    == [.init(id: "a", place: .thisMac), .init(id: "c", place: .other(.init(name: "Kitchen", symbol: "hifispeaker.fill")))] && PlayingOn.choices(Data("{}".utf8), thisMac: "Mac") == nil)
check("an unknown player answer", PlayingOn.spotify(Data("{}".utf8), thisMac: "Mac") == nil)
check("sound output", PlayingOn.output("Ann\u{2019}s AirPods Pro", isBuiltIn: false, isWireless: true, isScreen: false).symbol == "airpods.pro" && PlayingOn.output("MacBook Pro Speakers", isBuiltIn: true, isWireless: false, isScreen: false).symbol == "laptopcomputer" && PlayingOn.output("External Headphones", isBuiltIn: true, isWireless: false, isScreen: false).symbol == "headphones")

let line = Data(#"{"currently_playing":null,"queue":[{"uri":"spotify:track:1","name":"One","duration_ms":61000,"artists":[{"name":"A"},{"name":"B"}]},{"uri":"spotify:episode:2","name":"Talk","duration_ms":1000,"show":{"name":"Radio"}},{"broken":1}]}"#.utf8)
let coming = QueueSong.queue(line)!
check("queue", coming.now == nil && coming.next.map(\.title) == ["One", "Talk"] && coming.next[0].artists == ["A", "B"] && coming.next[1].artists == ["Radio"] && coming.next[0].seconds == 61)
check("not a queue", QueueSong.queue(Data("{}".utf8)) == nil && QueueSong.found(Data("[]".utf8)) == nil)
func plays(_ title: String, _ artist: String, app: String = "Spotify") -> Track { Track(title: title, artist: artist, isPlaying: true, duration: 0, position: 0, readAt: now, app: app) }
var taken = SkipList(); taken.add(coming.next[0])
check("a song taken out is hidden", taken.filter(coming.next).map(\.title) == ["Talk"])
check("only that song is skipped", !taken.skips(plays("One", "Other")) && !taken.skips(plays("One", "A", app: "Music")) && !taken.skips(plays("Two", "A")))
check("it is skipped once", taken.skips(plays("One", "A, B")) && !taken.skips(plays("One", "A, B")))
taken.add(coming.next[0])
check("a song no longer coming is forgotten", taken.filter([coming.next[1]]).count == 1 && taken.songs.isEmpty)
taken.add(coming.next[0])
check("the same song twice, one taken out", taken.filter([coming.next[0], coming.next[0]]).count == 1)
check("sign-in challenge from the standard", SpotifySignIn.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
func list(_ names: String) -> [QueueSong] { names.map { QueueSong(uri: "u\($0)", title: "\($0)", artists: ["A"]) } }
check("new order taken", QueueSong.leftovers(in: list("CAB"), before: list("CAB")) == 0 && QueueSong.leftovers(in: list("CAxy"), before: list("CA")) == 0)
check("songs queued by hand come first", QueueSong.leftovers(in: list("ABCAB"), before: list("CAB")) == 2)
check("new order not there yet", QueueSong.leftovers(in: list("ABC"), before: list("CAB")) == nil && QueueSong.leftovers(in: [], before: list("A")) == nil)
check("a long list is cut off by Spotify", QueueSong.leftovers(in: list("ABCDEFGHIJKLMNOPQRST"), before: list("CDEFGHIJKLMNOPQRSTUVW")) == 2)
var early = SkipList()
for song in list("AB") { early.add(song) }
check("only the early copies are hidden", early.filter(list("ABCAB")).map(\.title) == ["C", "A", "B"] && early.songs.count == 2)
let signIn = SpotifySignIn()
check("sign-in answers", signIn.answer("GET /callback?code=abc&state=\(signIn.state) HTTP/1.1\r\n") == .code("abc") && signIn.answer("GET /callback?error=access_denied&state=\(signIn.state) HTTP/1.1") == .refused)
check("answers to others do not count", signIn.answer("GET /callback?code=abc&state=x HTTP/1.1") == .notOurs && signIn.answer("GET /favicon.ico HTTP/1.1") == .notOurs && signIn.answer("") == .notOurs)
check("sign-in secrets are long and new", (43...128).contains(signIn.verifier.count) && signIn.verifier != SpotifySignIn().verifier)
check("moods of the cat", PetMood.now(hour: 12, isMusicPlaying: false, battery: 80, isPluggedIn: false) == .awake && PetMood.now(hour: 23, isMusicPlaying: false, battery: nil, isPluggedIn: false) == .asleep
    && PetMood.now(hour: 23, isMusicPlaying: true, battery: 80, isPluggedIn: false) == .dancing && PetMood.now(hour: 12, isMusicPlaying: true, battery: 10, isPluggedIn: false) == .tired && PetMood.now(hour: 12, isMusicPlaying: false, battery: 10, isPluggedIn: true) == .awake)
var reader = SwipeReader()
reader.begin()
check("a swipe is told once", reader.move(-30, 2) == nil && reader.move(-30, 2) == .left && reader.move(-90, 0) == nil)
reader.begin()
check("a new swipe the other way", reader.move(5, 50) == .down)
reader.begin()
check("between two ways is no swipe", reader.move(50, 48) == nil)
reader.end()
check("nothing after the fingers left", reader.move(-90, 0) == nil)
check("what can be launched", LaunchItem("www.example.com")?.name == "example.com" && LaunchItem("https://github.com/a")?.isWebsite == true && LaunchItem("file:///Applications/Notes.app")?.name == "Notes")
check("what can not", LaunchItem("javascript:alert(1)") == nil && LaunchItem("hello") == nil && LaunchItem("two words.com") == nil && LaunchItem("shortcuts://run") == nil && LaunchItem("") == nil)
check("how busy the processor is", Ticks(busy: 150, idle: 250).load(since: Ticks(busy: 100, idle: 100)) == 0.25 && Ticks(busy: 1, idle: 1).load(since: Ticks(busy: 1, idle: 1)) == nil)
check("disk space", diskSize(1_388_000_000_000) == "1.4 TB" && diskSize(999_600_000_000) == "1.0 TB" && diskSize(245_100_000_000) == "245 GB")
let plain = NotchLayout(plain: CGRect(x: 1512, y: 0, width: 1920, height: 1080), menuBar: 25)
check("a screen without a notch", !plain.isReal && plain.notch.midX == 2472 && plain.opens(at: CGPoint(x: 2472, y: 1080)) && !plain.opens(at: CGPoint(x: 2472, y: 1070)) && plain.keepsOpen(at: CGPoint(x: 2472, y: 1000)))
check("swipes beside the notch", plain.takesSwipe(at: CGPoint(x: 2350, y: 1070), left: 0, right: 0) && !plain.takesSwipe(at: CGPoint(x: 2300, y: 1070), left: 0, right: 0))
var fill = QueueFill()
let many = (0..<30).map { QueueSong(uri: "spotify:track:f\($0)", title: "F\($0)", artists: ["Ann"]) }
fill.add(many)
check("a short queue is filled to 20", fill.songs(after: [many[0], many[1]], playing: many[2]) == Array(many[3..<21]) && fill.songs(after: Array(many[0..<20]), playing: nil).isEmpty)
fill.drop(many[3]); fill.add(many)
check("a dropped song stays away", fill.songs(after: [], playing: nil).count == 20 && !fill.songs(after: [], playing: nil).contains(many[3]))
check("reading liked songs", QueueFill.liked(Data(#"{"total":70,"items":[{"added_at":"x","track":{"uri":"spotify:track:1","name":"A","artists":[{"name":"B"}]}},{"track":null}]}"#.utf8)).map { $0.total == 70 && $0.songs.map(\.title) == ["A"] } == true)
var book = LikeBook()
let blue = QueueSong(uri: "spotify:track:1", title: "Blue", artists: ["Ann"]), red = QueueSong(uri: "spotify:track:2", title: "Red", artists: ["Ann"])
book.learn(blue, true); book.learn(red, false)
check("likes known ahead", book.find(plays("Blue", "Ann"))?.isLiked == true && book.find(plays("Red", "Ann"))?.isLiked == false && book.find(plays("Green", "Ann")) == nil && book.find(plays("Blue", "Bob")) == nil)
book.learn(blue, false)
check("a like that changed", book.find(plays("Blue", "Ann"))?.isLiked == false)
for i in 10..<230 { book.learn(QueueSong(uri: "spotify:track:\(i)", title: "S\(i)", artists: ["Ann"]), true) }
check("old likes are forgotten", book.find(plays("Red", "Ann")) == nil && book.find(plays("S229", "Ann")) != nil)
check("which songs can be asked about", LikeBook.askable([blue, blue, QueueSong(uri: "spotify:local:x", title: "x", artists: []), red]) == [blue, red] && LikeBook.askable((0..<60).map { QueueSong(uri: "spotify:track:\($0)", title: "", artists: []) }).count == 40)
check("which sign-ins may like songs", SpotifySignIn.canLike(SpotifySignIn.scopes) && !SpotifySignIn.canLike("user-read-playback-state user-library-read") && !SpotifySignIn.canLike(nil))
check("client ID", SpotifySignIn.clientID(" 0123456789abcdef0123456789ABCDEF\n") != nil && SpotifySignIn.clientID("hello") == nil)
check("form", String(decoding: SpotifySignIn.form(["q": "a b&c=é"]), as: UTF8.self) == "q=a%20b%26c%3D%C3%A9")

var talk = Transcript()
talk.add(.init(start: 10, end: 14, text: " I like the second one. ", isMine: false))
talk.add(.init(start: 1, end: 4, text: "Shall we start?", isMine: true))
talk.add(.init(start: 5, end: 7, text: "The logo first.", isMine: true))
check("transcript in order, joined and named", talk.text == "[0:01] Me: Shall we start? The logo first.\n\n[0:10] Others: I like the second one.")
talk.add(.init(start: 10.4, end: 14.2, text: "I like the second one", isMine: true))
check("the others through the speakers are not mine", talk.paragraphs.count == 2)
talk.add(.init(start: 15, end: 17, text: "I like the first one better", isMine: true))
check("an answer with the same words stays", talk.paragraphs.last?.isMine == true)
talk.add(.init(start: 90, end: 91, text: "I like the second one", isMine: true))
check("the same words much later stay", talk.paragraphs.last?.start == 90)
var room = Transcript()
room.add(.init(start: 0, end: 2, text: "Hello all", isMine: true)); room.add(.init(start: 3, end: 4, text: "  ", isMine: false))
check("one room has no names", room.text == "[0:00] Hello all")

print(failures == 0 ? "\nAll checks passed" : "\n\(failures) checks failed")
exit(failures == 0 ? 0 : 1)
