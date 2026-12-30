import AppKit
import NotchCore

/// Mood, water, standing up, and what the iPhone sends from Apple Health. Everything stays on this Mac.
@MainActor
@Observable
final class Wellness {
    private(set) var days: [String: DayLog] = [:]
    var reading: HealthReading?
    private(set) var isConnected = UserDefaults.standard.bool(forKey: "healthOverWiFi") { didSet { UserDefaults.standard.set(isConnected, forKey: "healthOverWiFi") } }
    var remindsToStand = UserDefaults.standard.object(forKey: "remindsToStand") as? Bool ?? true { didSet { UserDefaults.standard.set(remindsToStand, forKey: "remindsToStand") } }
    struct Goals: Equatable { var move = 500, exercise = 30, stand = 12 }
    var goals = Goals() { didSet { UserDefaults.standard.set([goals.move, goals.exercise, goals.stand], forKey: "healthGoals") } }
    var nudges = UserDefaults.standard.object(forKey: "nudges") as? Bool ?? true { didSet { UserDefaults.standard.set(nudges, forKey: "nudges") } }
    /// Minutes at the Mac between two nudges.
    var nudgeEvery = UserDefaults.standard.object(forKey: "nudgeEvery") as? Int ?? 30 { didSet { UserDefaults.standard.set(nudgeEvery, forKey: "nudgeEvery") } }
    @ObservationIgnored private var nudgeClock = NudgeClock()
    @ObservationIgnored private var lastNudge: CheckIn.Step?
    /// Glasses of water to drink in a day.
    var glasses = UserDefaults.standard.object(forKey: "waterGoal") as? Int ?? 8 { didSet { UserDefaults.standard.set(glasses, forKey: "waterGoal") } }

    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let inbox: HealthInbox?
    @ObservationIgnored private var clock = StandClock(now: .now)
    @ObservationIgnored private var timer: Timer?
    /// Days that cannot be read are left alone, not written over.
    @ObservationIgnored private var canSave = true

    init(file: URL? = .applicationSupportDirectory.appending(path: "Notch Hub/days.json")) {
        self.file = file
        inbox = file.map { HealthInbox(folder: $0.deletingLastPathComponent()) }
        reading = inbox?.last
        if let saved = UserDefaults.standard.array(forKey: "healthGoals") as? [Int], saved.count == 3 { goals = Goals(move: saved[0], exercise: saved[1], stand: saved[2]) }
        guard let file, let data = try? Data(contentsOf: file) else { return }
        if let saved = try? JSONDecoder().decode([String: DayLog].self, from: data) { days = saved } else { canSave = false; NSLog("Cannot read the days") }
    }

    var today: DayLog { days[DayLog.key(.now)] ?? DayLog() }

    func setMood(_ mood: Int) { change { $0.mood = $0.mood == mood ? nil : mood } }
    func drink(_ glasses: Int) { change { $0.water = max(0, $0.water + glasses) } }

    enum Page { case today, history, report }
    var page = Page.today
    /// The day the history shows.
    var picked: String?

    /// Keeps the numbers of all days that came, for the report.
    func keep(_ part: HealthPart) {
        let new = HealthReading.days(in: part)
        guard !new.isEmpty else { return }
        for (key, health) in new { days[key, default: DayLog()].health = { var all = $0 ?? DayHealth(); all.merge(health); return all }(days[key]?.health) }
        save()
    }

    @ObservationIgnored var onLowPhone: (Int) -> Void = { _ in }
    /// The journal is on the screen, so the keyboard can go to it.
    @ObservationIgnored var onJournal: () -> Void = {}
    /// Something was logged, so the panel need not stay open for it.
    @ObservationIgnored var onLogged: () -> Void = {}
    /// Days with a mood, water or something written, the newest first.
    var kept: [String] { days.filter { $0.value.mood != nil || $0.value.water > 0 || $0.value.journal?.contains { !$0.isWhitespace } == true }.keys.sorted(by: >) }

    func write(_ text: String, on key: String) { put(text, in: \.journal, on: key) }

    /// Takes one entry off the page of a day, for good.
    func delete(_ entry: Journal.Entry, at index: Int, on key: String) {
        guard let page = days[key]?.journal else { return }
        days[key]?.journal = Journal.page(page, removing: entry, at: index)
        save()
        if !kept.contains(key) { picked = nil }
    }

    var draft: String {
        get { today.draft ?? "" }
        set { put(newValue, in: \.draft, on: DayLog.key(.now)) }
    }

    let talker = Talker()
    /// For checks: a sound file in place of the microphone.
    @ObservationIgnored var pretendSound: URL?

    /// Adds what is said to the words not logged yet.
    func talk() {
        if talker.isOn { return talker.stop() }
        let before = draft.isEmpty || draft.last?.isWhitespace == true ? draft : draft + " "
        talker.start(pretendSound.map(FileSound.init)) { [weak self] in self?.draft = before + $0 }
    }

    /// Puts what was written on today's page, with the time.
    func log(at now: Date = .now) { log(DayLog.key(now), at: now.formatted(date: .omitted, time: .shortened)) }

    private func log(_ key: String, at time: String?) {
        guard var day = days[key], let words = day.draft, words.contains(where: { !$0.isWhitespace }) else { return }
        day.journal = time.map { Journal.page(day.journal, adding: words, at: $0) } ?? [day.journal, words].compactMap(\.self).joined(separator: "\n\n")
        day.draft = nil
        days[key] = day
        save()
    }

    /// Words that were never logged go on the page of their own day, so they are not lost.
    func logOldDrafts() { for key in days.keys where key != DayLog.key(.now) && days[key]?.draft != nil { log(key, at: nil) } }

    private func put(_ text: String, in place: WritableKeyPath<DayLog, String?>, on key: String) {
        let words = text.isEmpty ? nil : text
        guard days[key]?[keyPath: place] != words else { return }
        days[key, default: DayLog()][keyPath: place] = words
        // Not for every letter.
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { save() }
        }
    }
    @ObservationIgnored private var saving: Task<Void, Never>?

    /// Saves what was just written, for when the panel closes or the app quits.
    func saveJournal() { if saving != nil { save() } }

    private func change(_ edit: (inout DayLog) -> Void) {
        edit(&days[DayLog.key(.now), default: DayLog()])
        save()
    }

    private func save() {
        saving?.cancel()
        saving = nil
        guard let file, canSave else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let coder = JSONEncoder()
            coder.outputFormatting = [.sortedKeys, .prettyPrinted]
            try coder.encode(days).write(to: file, options: .atomic)
            // For this user's eyes only.
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch { NSLog("Cannot save the day: \(error)") }
    }

    private func nudge(_ show: (CheckIn.Step) -> Void) {
        guard nudges, let step = CheckIn.next(today, glasses: glasses, hour: Calendar.current.component(.hour, from: .now), after: lastNudge) else { return }
        lastNudge = step
        show(step)
    }

    func watch(onTime: @escaping () -> Void, onNudge: @escaping (CheckIn.Step) -> Void) {
        // Developer check: a nudge soon after the start, at any hour.
        if ProcessInfo.processInfo.environment["NOTCH_PRETEND_NUDGE"] != nil {
            Task { try? await Task.sleep(for: .seconds(6)); if let step = CheckIn.next(today, glasses: glasses, hour: 12, after: nil) { onNudge(step) } }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.lookAtNetwork()
                let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
                let isNudge = self.nudgeClock.isTime(idle: idle, every: self.nudgeEvery)
                if self.clock.isTime(at: .now, idle: idle), self.remindsToStand { onTime() } else if isNudge { self.nudge(onNudge) }
            }
        }
        timer?.tolerance = 15
    }

    // MARK: Apple Health, from the iPhone

    private(set) var isMakingShortcut = false
    private var fault: String?
    /// This Mac is on a network the shortcut on the iPhone does not know, so nothing can arrive.
    private(set) var isNewNetwork = false
    var problem: String? { fault ?? (isNewNetwork ? "New Wi-Fi. Send the shortcut once for this place." : nil) }
    @ObservationIgnored private var places: HealthPlaces { get { HealthPlaces(UserDefaults.standard.stringArray(forKey: "healthNetworks") ?? []) } set { UserDefaults.standard.set(newValue.known, forKey: "healthNetworks") } }
    /// A new network is told beside the notch only once.
    @ObservationIgnored private var toldNetworks: [String] { get { UserDefaults.standard.stringArray(forKey: "healthNetworksTold") ?? [] } set { UserDefaults.standard.set(Array(newValue.suffix(20)), forKey: "healthNetworksTold") } }
    @ObservationIgnored var onNewNetwork: () -> Void = {}

    /// Looks at which network this Mac is on.
    func lookAtNetwork() {
        // Without a network there is nothing to say.
        guard isConnected, inbox != nil, let network = HealthInbox.network else { return }
        let isNew = places.isNew(network, quiet: reading?.date.map { Date.now.timeIntervalSince($0) })
        if isNew != isNewNetwork { isNewNetwork = isNew }
        guard isNew, !toldNetworks.contains(network) else { return }
        toldNetworks += [network]
        onNewNetwork()
    }
    /// The name in the shortcut. Under another name the iPhone does not find this Mac.
    @ObservationIgnored private var sentHost: String? { get { UserDefaults.standard.string(forKey: "healthHost") } set { UserDefaults.standard.set(newValue, forKey: "healthHost") } }

    func startListening() {
        guard isConnected, let inbox else { return }
        inbox.onReading = { [weak self] new in
            guard let self else { return }
            let isNews = new.phoneAt != reading?.phoneAt
            reading = new
            fault = nil
            if let network = HealthInbox.network { places.heard(on: network); isNewNetwork = false }
            if isNews, let level = new.phone, level <= 20 { onLowPhone(level) }
        }
        inbox.onPart = { [weak self] in self?.keep($0) }
        inbox.onProblem = { [weak self] in self?.fault = $0 }
        inbox.start()
        if let sentHost, sentHost != HealthInbox.host { fault = "Your Mac has a new name. Send the shortcut again." }
        lookAtNetwork()
    }

    func disconnect() { isConnected = false; fault = nil; isNewNetwork = false; inbox?.stop() }

    /// Makes the shortcut that sends the numbers to this Mac, and opens AirDrop to bring it to the iPhone.
    func connect() {
        guard !isMakingShortcut, let inbox else { return }
        guard let host = HealthInbox.host else { fault = "Your Mac has no name on the network."; return }
        guard let network = HealthInbox.network else { fault = "Connect your Mac to your Wi-Fi first."; return }
        isMakingShortcut = true
        isConnected = true
        Task {
            defer { isMakingShortcut = false }
            do {
                let file = try await inbox.makeShortcut(for: host, on: places.all(with: network))
                sentHost = host
                fault = nil
                startListening()
                if let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: [file]) {
                    NSApp.activate()
                    service.perform(withItems: [file])
                } else { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            } catch {
                NSLog("Cannot make the shortcut: \(error)")
                fault = "The shortcut could not be made. Are you online?"
            }
        }
    }

    /// For the preview pictures: on a Wi-Fi the iPhone does not know.
    func pretendNewNetwork() { isNewNetwork = true }

    /// For the preview pictures: a made-up month.
    func pretendMonth() {
        for (index, date) in Report.days(30).enumerated() where index % 9 != 4 {
            var day = DayLog(mood: index % 6 == 5 ? nil : (index * 7) % 5, water: (index * 5) % 9)
            if index % 3 != 1 { day.journal = "A day." }
            day.health = DayHealth(steps: Double(3000 + (index * 2311) % 9000), move: Double(150 + (index * 97) % 480), exercise: Double((index * 11) % 55), stand: index % 4 == 0 ? nil : Double(5 + index % 9))
            days[DayLog.key(date)] = day
        }
    }
}
