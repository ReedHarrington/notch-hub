import AppKit
import NotchCore

/// Something shown beside the closed notch for a moment.
struct Notice: Equatable {
    var symbol: String
    var isGood = false
    /// A level from 0 to 1 is drawn as a bar, otherwise the text is shown.
    var level: Double?
    var text = ""
    /// Small and dim, with nothing on the right.
    var isQuiet = false
    /// Asks about this part of the check-in. Pointing at it opens the You tab.
    var step: CheckIn.Step?
    /// About the numbers of the iPhone. Pointing at it opens the You tab too.
    var isHealth = false
}

enum Tab: CaseIterable { case home, shelf, clipboard, notes, claude, you, launch, battery, settings }

/// What the panel shows and what the closed notch shows beside it.
@MainActor
@Observable
final class Hub {
    var isOpen = false { didSet { if !isOpen { showsDevices = false } } }
    var tab = Tab.home
    var showsMirror = false { didSet { if showsMirror { showsDevices = false } } }
    /// Home shows the songs that come next.
    var showsQueue = false
    /// The list of devices to play on, in place of the day.
    var showsDevices = false
    var notice: Notice?
    var showsSong = Hub.setting("showsSong") { didSet { UserDefaults.standard.set(showsSong, forKey: "showsSong") } }
    var showsWord = Hub.setting("showsWord") { didSet { UserDefaults.standard.set(showsWord, forKey: "showsWord") } }
    var showsPet = Hub.setting("showsPet") { didSet { UserDefaults.standard.set(showsPet, forKey: "showsPet") } }
    var usesSwipes = Hub.setting("usesSwipes") { didSet { UserDefaults.standard.set(usesSwipes, forKey: "usesSwipes") } }
    /// The panel goes to the screen the pointer is on, also without a notch.
    var followsScreens = Hub.setting("followsScreens") { didSet { UserDefaults.standard.set(followsScreens, forKey: "followsScreens"); onFollowsScreens() } }
    @ObservationIgnored var onFollowsScreens: () -> Void = {}
    /// A file is being dragged in, so pointing at a page that takes files opens it.
    @ObservationIgnored var isCarrying = false
    @ObservationIgnored var onClose: () -> Void = {}
    var showsSteps = Hub.setting("showsSteps") { didSet { UserDefaults.standard.set(showsSteps, forKey: "showsSteps") } }
    var settingsPage = SettingsView.Page.general
    var showsVolume = Hub.setting("showsVolume") { didSet { UserDefaults.standard.set(showsVolume, forKey: "showsVolume") } }
    var showsClaude = Hub.setting("showsClaude") { didSet { UserDefaults.standard.set(showsClaude, forKey: "showsClaude") } }
    var keepsAwake = Hub.setting("keepsAwake") { didSet { UserDefaults.standard.set(keepsAwake, forKey: "keepsAwake"); updateAwake() } }
    var usesHotkey = Hub.setting("usesHotkey") { didSet { UserDefaults.standard.set(usesHotkey, forKey: "usesHotkey"); onUsesHotkey(usesHotkey) } }
    @ObservationIgnored var onUsesHotkey: (Bool) -> Void = { _ in }
    @ObservationIgnored private let awake = Awake()
    /// Handles the volume and brightness keys here, instead of the display macOS shows.
    var takesKeys = UserDefaults.standard.bool(forKey: "takesKeys") {
        didSet { UserDefaults.standard.set(takesKeys, forKey: "takesKeys"); onTakesKeys(takesKeys) }
    }
    @ObservationIgnored var onTakesKeys: (Bool) -> Void = { _ in }
    let player = Player()
    let claude = ClaudeWatch()
    let shelf: Shelf
    let agenda = Agenda()
    let reminders = Reminders()
    let clipboard: Clipboard
    let notes: Notes
    var showsReminders = UserDefaults.standard.bool(forKey: "showsReminders") { didSet { UserDefaults.standard.set(showsReminders, forKey: "showsReminders") } }
    let asker = Asker()
    let wellness: Wellness
    let spotify: Spotify
    /// Copies each new screenshot and puts it on the shelf.
    var takesShots = Hub.setting("takesShots") { didSet { UserDefaults.standard.set(takesShots, forKey: "takesShots"); watchShots() } }
    @ObservationIgnored private lazy var screenshots = Screenshots { [weak self] in self?.took($0) }
    let battery = Battery()
    let stats = MacStats()
    let launcher: Launcher
    let devices = DeviceWatch()
    let output = SoundOutput()
    let phone = PhoneLink()
    var showsHeadphones = Hub.setting("showsHeadphones") { didSet { UserDefaults.standard.set(showsHeadphones, forKey: "showsHeadphones") } }
    var showsBatteries = Hub.setting("showsBatteries") { didSet { UserDefaults.standard.set(showsBatteries, forKey: "showsBatteries") } }
    let weather = Weather()
    /// Where the pointer was when the panel opened.
    @ObservationIgnored var openedAt = CGPoint.zero
    @ObservationIgnored private var noticeCount = 0

    init(shelf: Shelf? = nil, clipboard: Clipboard? = nil, notes: Notes? = nil, wellness: Wellness? = nil, spotify: Spotify? = nil, launcher: Launcher? = nil) {
        self.launcher = launcher ?? Launcher()
        self.shelf = shelf ?? Shelf()
        self.clipboard = clipboard ?? Clipboard()
        self.notes = notes ?? Notes()
        self.wellness = wellness ?? Wellness()
        self.spotify = spotify ?? Spotify()
        self.spotify.playing = { [weak self] in
            if ProcessInfo.processInfo.environment["NOTCH_PRETEND_SPOTIFY"] != nil { return Track(title: "Pretend Now", artist: "Band", isPlaying: true, duration: 180, position: 42, readAt: .now, app: "Spotify") }
            return self?.player.track
        }
        if ProcessInfo.processInfo.environment["NOTCH_PRETEND_SPOTIFY"] != nil { player.track = self.spotify.playing() }
        player.onSong = { [weak self] in if self?.spotify.skips($0) == true { self?.player.next() } else { self?.spotify.started($0) } }
    }

    /// For checks: sound files in place of the microphone and the Mac's sound.
    @ObservationIgnored var pretendSounds: [URL] = []

    /// Starts a recording and stays on this tab. Ends one and shows it. Shows the page too when it could not start, since that says why.
    func record() {
        let recorder = notes.recorder
        if recorder.isOn {
            Task { await recorder.stop() }
            showMeetings()
        } else {
            recorder.start(me: pretendSounds.first.map(FileSound.init), others: pretendSounds.last.map(FileSound.init))
            Task {
                await recorder.begun()
                if !recorder.isOn { showMeetings() }
            }
        }
    }

    var isExporting = false

    /// Words are being written down, so the panel stays open.
    var isTalking: Bool { notes.talker.isOn || wellness.talker.isOn }

    func showMeetings() {
        notes.historyPage = .meetings
        notes.showsHistory = true
        tab = .notes
    }

    /// Awake while recording or while Claude works, unless the battery is nearly empty.
    func updateAwake() {
        awake.turn(on: notes.recorder.isOn || keepsAwake && claude.isBusy && (battery.isPluggedIn || battery.percent ?? 100 > 20))
    }

    struct Shot: Equatable { let file: URL, isCopied: Bool }
    /// The screenshot the panel opened with, shown large instead of the list of files.
    var shot: Shot?
    @ObservationIgnored var onShot: (Shot) -> Void = { _ in }

    func watchShots() { screenshots.turn(on: takesShots) }

    private func took(_ file: URL) {
        let isCopied = Screenshots.copy(file)
        shelf.addShot(file)
        onShot(Shot(file: file, isCopied: isCopied))
    }

    /// Opens the notes page with this picture to draw on.
    func draw(on file: URL) {
        guard notes.attach(file) else { return }
        notes.showsHistory = false
        tab = .notes
    }

    func keepCopies(_ isOn: Bool) {
        clipboard.turn(on: isOn)
        UserDefaults.standard.set(isOn, forKey: "keepsCopies")
    }

    private static func setting(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// How full the iPhone was, and when: from the iPhone itself, or else from its shortcut.
    var phoneLevel: (percent: Int, at: Date)? {
        let own = phone.last.flatMap { last in last.phone.percent.map { (percent: $0, at: last.at) } }
        let sent = wellness.reading.flatMap { reading in reading.phone.flatMap { level in reading.phoneDate.map { (percent: level, at: $0) } } }
        return [own, sent].compactMap(\.self).max { $0.at < $1.at }
    }

    var isSongBeside: Bool { showsSong && player.track?.isPlaying == true }
    var isClaudeWaiting: Bool { showsClaude && claude.waiting > 0 }
    var isClaudeBeside: Bool { showsClaude && claude.waiting + claude.working > 0 }
    /// Whether the strip on that side is about Claude, so that pointing at it opens the Claude tab.
    func isAboutClaude(left: Bool) -> Bool {
        guard notice == nil, isClaudeBeside else { return false }
        return left ? !notes.recorder.isOn : isClaudeWaiting
    }
    var leftWing: CGFloat {
        if isOpen { return 0 }
        if let notice { return notice.isQuiet ? NotchLayout.slimWing : NotchLayout.iconWing }
        return isClaudeBeside || notes.recorder.isOn ? NotchLayout.slimWing : isSongBeside ? NotchLayout.iconWing : 0
    }
    var rightWing: CGFloat {
        if isOpen { return 0 }
        if let notice, !notice.isQuiet { return notice.step == nil && !notice.isHealth ? NotchLayout.textWing : NotchLayout.nudgeWing }
        return isClaudeWaiting ? NotchLayout.iconWing : 0
    }

    func show(_ notice: Notice, for seconds: Double) {
        guard !isOpen else { return }
        self.notice = notice
        noticeCount += 1
        let count = noticeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            if self?.noticeCount == count { self?.notice = nil }
        }
    }
}
