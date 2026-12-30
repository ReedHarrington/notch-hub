import AppKit
import NotchCore
import SwiftUI

/// Buttons react to the first click even though the panel never becomes the active window.
private final class ClickThroughHost: NSHostingView<HubView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// macOS normally pushes windows below the menu bar.
private final class NotchPanel: NSPanel {
    /// Set while the panel was opened with the hotkey, and then gets every key pressed. True when it used the key.
    var onKey: ((NSEvent) -> Bool)?
    /// A click into the note needs the keyboard.
    var canType: () -> Bool = { false }
    var onEscape: () -> Void = {}
    override var canBecomeKey: Bool { onKey != nil || canType() }
    var isTyping: Bool { isKeyWindow && firstResponder is NSTextView }
    /// False while the keyboard went to the journal by itself and nothing was typed yet. Then the panel still closes when the pointer leaves.
    private(set) var hasTyped = true
    func finishTyping() { hasTyped = false }
    func startTyping() {
        func find(_ view: NSView) -> NSTextView? { (view as? NSTextView).flatMap { $0.isEditable ? $0 : nil } ?? view.subviews.lazy.compactMap(find).first }
        guard let contentView, let text = find(contentView), firstResponder !== text || !isKeyWindow else { return }
        hasTyped = false
        makeKey()
        makeFirstResponder(text)
        text.setSelectedRange(NSRange(location: text.string.utf16.count, length: 0))
    }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey?(event) == true { return }
        if event.type == .keyDown, event.keyCode == 53, isTyping { return onEscape() }
        if event.type == .keyDown || event.type == .leftMouseDown { hasTyped = true }
        // Without this the first click into the note would only wake the panel, and typing would need a second one.
        if event.type == .leftMouseDown, !isKeyWindow, canType(), let hit = contentView?.hitTest(event.locationInWindow), hit is NSTextView || hit is NSTextField { makeKey() }
        super.sendEvent(event)
    }
    /// The app has no menu bar, where these normally come from.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isTyping, event.modifierFlags.contains(.command), let text = firstResponder as? NSTextView else { return super.performKeyEquivalent(with: event) }
        switch event.charactersIgnoringModifiers {
        case "c": text.copy(nil)
        case "x": text.cut(nil)
        case "v": text.pasteAsPlainText(nil)
        case "a": text.selectAll(nil)
        case "z": text.undoManager?.undo()
        case "Z": text.undoManager?.redo()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate // held weakly, so it must outlive run()
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    private let hub = Hub()
    private var panel: NotchPanel?
    private var layout: NotchLayout?
    private var monitors: [Any?] = []
    private var volume: Volume?
    private var keys: MediaKeys?
    /// The drag pasteboard's count when the button went down. It changes once something is really being dragged.
    private var dragCount = 0
    private var isWaitingToOpen = false
    private var isMenuOpen = false
    private var hotkey: Hotkey?
    private var swipe = SwipeReader()
    /// Closed with a swipe, so the pointer has to leave the notch before it opens again.
    private var waitsToLeave = false
    /// The screen the panel is on.
    private var screen = CGRect.zero
    /// Opened with the hotkey, so it stays until the pointer has been on it, a key closes it, or a click lands elsewhere.
    private var isHeld = false
    /// Opened by a screenshot: stays until then, or as long as the pointer is on it.
    private var shownUntil: Date?
    /// The tab to go back to when nobody touched the panel that a screenshot opened.
    private var tabBefore: Tab?
    private var openCount = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = CommandLine.arguments
        if arguments.count == 3, arguments[1] == "--preview" {
            Task { await Preview.run(into: arguments[2]); exit(0) }
            return
        }
        if arguments.count == 3, arguments[1] == "--gallery" {
            Task { await Gallery.run(into: arguments[2]); exit(0) }
            return
        }
        // Developer check: `NotchHub --hear <sound file>` prints what the notes page would write down.
        if arguments.count == 3, arguments[1] == "--hear" {
            Task {
                let talker = Talker()
                var said = ""
                talker.start(FileSound(URL(fileURLWithPath: arguments[2]))) { said = $0 }
                await talker.started()
                await talker.finish()
                print("heard: \(said) (\(talker.state))")
                exit(0)
            }
            return
        }
        // Developer check: `NotchHub --meet <my sound> <their sound> <folder>` records a meeting from two files.
        if arguments.count == 5, arguments[1] == "--meet" {
            Task {
                let recorder = Recorder(home: URL(fileURLWithPath: arguments[4]))
                recorder.start(me: FileSound(URL(fileURLWithPath: arguments[2])), others: FileSound(URL(fileURLWithPath: arguments[3])))
                await recorder.stop()
                print("heard me: \(recorder.hearsMe), others: \(recorder.hearsOthers), \(recorder.state)\n\(recorder.meetings.first?.text ?? "nothing")")
                exit(0)
            }
            return
        }
        // Developer check: `NotchHub --pretend-sound <my sound> <their sound>` records these instead of the microphone.
        if arguments.count == 4, arguments[1] == "--pretend-sound" {
            hub.pretendSounds = arguments[2...].map { URL(fileURLWithPath: $0) }
            hub.wellness.pretendSound = hub.pretendSounds.first
        }
        hub.player.start()
        hub.onShot = { [weak self] in self?.show($0) }
        hub.watchShots()
        if UserDefaults.standard.bool(forKey: "keepsCopies") { hub.clipboard.turn(on: true) }
        volume = Volume { [weak self] level, isMuted in
            guard let hub = self?.hub, hub.showsVolume else { return }
            hub.show(.volume(level, isMuted: isMuted), for: 1.5)
        }
        if let volume { keys = MediaKeys(volume: volume) { [weak self] in self?.hub.show($0, for: 1.5) } }
        hub.onTakesKeys = { [weak self] in self?.keys?.turn(on: $0, asking: true) }
        if hub.takesKeys { keys?.turn(on: true, asking: false) }
        hub.claude.watch { [weak self] session in
            guard let hub = self?.hub, hub.showsClaude else { return }
            hub.show(session.state == .done ? Notice(symbol: "checkmark", isGood: true, isQuiet: true)
                : Notice(symbol: "exclamationmark.triangle.fill", text: "Error"), for: session.state == .done ? 2.5 : 4)
        }
        hub.notes.recorder.onChange = { [weak self] in self?.hub.updateAwake() }
        hub.wellness.onLowPhone = { [weak self] level in
            guard let hub = self?.hub, hub.showsBatteries, hub.phone.last == nil else { return }
            hub.show(Notice(symbol: "iphone", text: "\(level)%"), for: 6)
        }
        hub.phone.onLow = { [weak self] device in
            guard let hub = self?.hub, hub.showsBatteries else { return }
            hub.show(Notice(symbol: device.symbol, text: "\(device.percent ?? 0)%"), for: 6)
        }
        hub.phone.onPlug = { [weak self] device in
            guard let hub = self?.hub, hub.showsBatteries, let percent = device.percent else { return }
            hub.show(Notice(symbol: device.symbol, isGood: true, text: "\(percent)%"), for: 3)
        }
        hub.phone.watch()
        hub.output.watch()
        hub.devices.watch { [weak self] found in
            guard let hub = self?.hub, hub.showsHeadphones, let percent = found.percent else { return }
            hub.show(Notice(symbol: found.symbol, isGood: percent > 20, text: "\(percent)%"), for: 4)
        }
        hub.wellness.onNewNetwork = { [weak self] in
            guard let hub = self?.hub, !hub.notes.recorder.isOn else { return }
            hub.show(Notice(symbol: "iphone.gen3", text: "New Wi-Fi", isHealth: true), for: 15)
        }
        hub.wellness.startListening()
        hub.wellness.watch(onTime: { [weak self] in
            guard let hub = self?.hub, !hub.notes.recorder.isOn else { return }
            hub.show(Notice(symbol: "figure.stand", text: "Stand"), for: 10)
        }, onNudge: { [weak self] step in
            guard let hub = self?.hub, !hub.notes.recorder.isOn, !hub.isClaudeWaiting else { return }
            hub.show(Notice(symbol: "", text: step.question, step: step), for: 15)
        })
        hub.wellness.onLogged = { [weak self] in self?.panel?.finishTyping() }
        hub.wellness.onJournal = { [weak self] in
            guard let self, hub.isOpen, hub.tab == .you, isHeld || layout?.keepsOpen(at: NSEvent.mouseLocation) == true else { return }
            panel?.startTyping()
        }
        hub.claude.onRefresh = { [weak self] in self?.hub.updateAwake() }
        hotkey = Hotkey { [weak self] in self?.toggle() }
        hub.onUsesHotkey = { [weak self] in self?.hotkey?.turn(on: $0) }
        hotkey?.turn(on: hub.usesHotkey)
        hub.battery.watch { [weak self] battery in
            self?.hub.updateAwake()
            guard let percent = battery.percent else { return }
            self?.hub.show(Notice(symbol: battery.isPluggedIn ? "bolt.fill" : "battery.75percent", isGood: battery.isPluggedIn, text: "\(percent)%"), for: 3)
        }
        hub.onClose = { [weak self] in self?.close(); self?.waitsToLeave = true }
        hub.onFollowsScreens = { [weak self] in self?.place() }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(place), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(menuOpened), name: NSMenu.didBeginTrackingNotification, object: nil)
        center.addObserver(self, selector: #selector(menuClosed), name: NSMenu.didEndTrackingNotification, object: nil)
        // While closed the panel ignores the pointer, so its moves always count as another app's.
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in MainActor.assumeIsolated { self?.pointerMoved() } },
            NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dragCount = NSPasteboard(name: .drag).changeCount
                    if self?.isHeld == true || self?.panel?.isTyping == true { self?.close() }
                }
            },
            NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in MainActor.assumeIsolated { self?.scrolled(event) } },
            NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in MainActor.assumeIsolated { self?.scrolled(event) }; return event },
            NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in MainActor.assumeIsolated { self?.pointerDragged() } },
        ]
        place()
    }

    /// A recording is finished first. Its text is saved all along, so a hang does not hold up quitting for long.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard hub.notes.recorder.isOn else { return .terminateNow }
        Task { await hub.notes.recorder.stop(); sender.reply(toApplicationShouldTerminate: true) }
        Task { try? await Task.sleep(for: .seconds(8)); NSLog("Quit before the recording was finished"); sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) { hub.notes.save(); hub.wellness.saveJournal() }

    @objc private func menuOpened() { isMenuOpen = true }
    @objc private func menuClosed() { isMenuOpen = false }

    private func scrolled(_ event: NSEvent) {
        guard hub.usesSwipes, event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty, let layout else { return }
        if event.phase.contains(.began) {
            let point = NSEvent.mouseLocation
            // Lists scroll, so with one open only the row of tabs takes swipes.
            let isHere = hub.isOpen ? layout.keepsOpen(at: point) && (hub.tab == .home && !hub.showsQueue || layout.isOnTabs(point)) : layout.takesSwipe(at: point, left: hub.leftWing, right: hub.rightWing)
            if isHere { swipe.begin() } else { swipe.end() }
        }
        // As the fingers go, whichever way pages scroll on this Mac.
        let way = event.isDirectionInvertedFromDevice ? 1.0 : -1
        if let found = swipe.move(event.scrollingDeltaX * way, event.scrollingDeltaY * way) { swiped(found) }
        if !event.phase.isDisjoint(with: [.ended, .cancelled]) { swipe.end() }
    }

    private func swiped(_ way: Swipe) {
        switch way {
        case .left, .right:
            guard hub.player.track != nil else { return }
            if way == .left { hub.player.next() } else { hub.player.previous() }
            hub.show(Notice(symbol: way == .left ? "forward.fill" : "backward.fill", isQuiet: true), for: 1)
        case .down: open()
        case .up:
            guard hub.isOpen else { return }
            close()
            waitsToLeave = true
        }
    }

    /// Puts the panel on the screen with the pointer or, unless it follows the pointer, only on the one with the notch. That one is gone with the lid shut.
    @objc private func place() {
        func real(_ screen: NSScreen) -> NotchLayout? { NotchLayout(screen: screen.frame, left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea) }
        let pointer = NSEvent.mouseLocation, screens = NSScreen.screens
        let here = hub.followsScreens ? screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(pointer) } ?? screens.first : screens.first { real($0) != nil }
        screen = here?.frame ?? .zero
        let found = here.flatMap { real($0) ?? NotchLayout(plain: $0.frame, menuBar: $0.frame.maxY - $0.visibleFrame.maxY) }
        if found == layout, panel != nil { return }
        panel?.close()
        panel = nil
        layout = found
        guard let found else { return NSLog("No notch on any screen") }
        let panel = NotchPanel(contentRect: found.window, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        // Without a notch it would lie on top of a film.
        panel.collectionBehavior = found.isReal ? [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle] : [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.canType = { [weak self] in self?.hub.isOpen == true && (self?.hub.tab == .notes || self?.hub.tab == .claude || self?.hub.tab == .you || self?.hub.tab == .home && self?.hub.showsQueue == true) }
        panel.onEscape = { [weak self] in self?.close() }
        panel.becomesKeyOnlyIfNeeded = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.allowsToolTipsWhenApplicationIsInactive = true // this app never is the active one
        panel.ignoresMouseEvents = !hub.isOpen
        panel.contentView = ClickThroughHost(rootView: HubView(hub: hub, notch: found.notch.size, isReal: found.isReal))
        panel.setFrame(found.window, display: true)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    /// Goes along to another screen.
    private func followPointer() {
        if hub.followsScreens, !hub.isOpen, !screen.insetBy(dx: -1, dy: -1).contains(NSEvent.mouseLocation) { place() }
    }

    private var isPointedAt: Bool { layout?.opens(at: NSEvent.mouseLocation, left: hub.leftWing, right: hub.rightWing) == true }

    /// The closed panel ignores the pointer, so it has to open before a dragged file can be dropped on it.
    private func pointerDragged() {
        followPointer()
        guard !hub.isOpen, layout?.catchesFile(at: NSEvent.mouseLocation) == true else { return }
        let dragged = NSPasteboard(name: .drag)
        guard dragged.changeCount != dragCount, dragged.types?.contains(.fileURL) == true else { return }
        hub.tab = .shelf
        open()
        hub.isCarrying = hub.isOpen
    }

    private func pointerMoved() {
        followPointer()
        if waitsToLeave, !isPointedAt { waitsToLeave = false }
        guard !hub.isOpen, !isWaitingToOpen, !waitsToLeave, isPointedAt else { return }
        // A short wait, so sweeping past the notch does not open it.
        isWaitingToOpen = true
        Task {
            try? await Task.sleep(for: .milliseconds(90))
            isWaitingToOpen = false
            guard isPointedAt, !waitsToLeave, let notch = layout?.notch else { return }
            let x = NSEvent.mouseLocation.x
            if hub.notice?.step != nil || hub.notice?.isHealth == true { hub.wellness.page = .today; hub.tab = .you }
            else if x < notch.minX, hub.notice == nil, hub.notes.recorder.isOn { hub.showMeetings() }
            else if (x < notch.minX && hub.isAboutClaude(left: true)) || (x > notch.maxX && hub.isAboutClaude(left: false)) { hub.tab = .claude }
            open()
        }
    }

    /// Opens with the new screenshot. A panel in use stays as it is, unless it shows the files or the screenshot before.
    private func show(_ shot: Hub.Shot) {
        if hub.isOpen {
            if hub.tab == .shelf { hub.shot = shot }
            if shownUntil != nil { shownUntil = .now + 5 }
            return
        }
        // Closing may still be about to put back an even earlier tab.
        let before = tabBefore ?? hub.tab
        hub.tab = .shelf
        open(with: shot)
        guard hub.isOpen else { hub.tab = before; return }
        tabBefore = before
        shownUntil = .now + 5
    }

    private func open(with shot: Hub.Shot? = nil) {
        guard !hub.isOpen, panel != nil else { return }
        if let tabBefore, shot == nil { hub.tab = tabBefore }
        tabBefore = nil
        hub.shot = shot
        hub.openedAt = NSEvent.mouseLocation
        hub.isOpen = true
        if hub.isClaudeWaiting && hub.tab == .home { hub.tab = .claude }
        hub.notice = nil
        panel?.ignoresMouseEvents = false
        hub.agenda.refresh()
        hub.reminders.refresh()
        hub.claude.refresh()
        hub.shelf.dropMissing()
        hub.weather.refresh()
        hub.devices.refresh()
        hub.phone.refresh(after: 60)
        Task { await hub.notes.readDue() }
        hub.watchShots()
        openCount += 1
        let count = openCount
        Task {
            var last = CGPoint.zero, beat = 0
            while hub.isOpen, count == openCount {
                let point = NSEvent.mouseLocation
                beat += 1
                // Under a resting pointer things can still move, but that need not show at once.
                if point != last || beat % 5 == 0 { Pointer.follow(point) }
                last = point
                if NSEvent.pressedMouseButtons == 0 { hub.isCarrying = false }
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
        Task {
            var outside = 0
            while outside < 3 {
                try? await Task.sleep(for: .milliseconds(100))
                guard hub.isOpen, count == openCount else { return }
                if isHeld {
                    if layout?.keepsOpen(at: NSEvent.mouseLocation) == true { isHeld = false }
                    continue
                }
                if let until = shownUntil {
                    if layout?.keepsOpen(at: NSEvent.mouseLocation) == true { shownUntil = nil; tabBefore = nil } else if until > .now { continue }
                }
                // A held button may be a file on its way in or out.
                if isMenuOpen || panel?.isTyping == true && panel?.hasTyped == true || hub.isTalking || NSEvent.pressedMouseButtons & 1 != 0 || layout?.keepsOpen(at: NSEvent.mouseLocation) == true {
                    outside = 0
                    if isLeftAlone { waitsToLeave = true; break }
                } else { outside += 1 }
            }
            close()
        }
    }

    /// The pointer was left on the open panel, which would then stay open and draw for hours.
    private var isLeftAlone: Bool {
        guard !isMenuOpen, panel?.isTyping != true, !hub.isTalking, !hub.showsMirror, NSEvent.pressedMouseButtons == 0 else { return false }
        return [CGEventType.mouseMoved, .leftMouseDown, .leftMouseDragged, .scrollWheel].allSatisfy { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) > Self.longestRest }
    }
    /// Developer check: `NOTCH_PRETEND_REST=5` makes it seconds.
    private static let longestRest = ProcessInfo.processInfo.environment["NOTCH_PRETEND_REST"].flatMap(Double.init) ?? 180

    private func toggle() {
        if hub.isOpen { return close() }
        open()
        guard hub.isOpen, let panel else { return }
        isHeld = true
        panel.onKey = { [weak self] event in self?.press(event) ?? false }
        panel.makeKey()
    }

    /// Escape closes, arrows and 1 to 9 change the tab, Space plays or pauses. No key allows or denies anything for Claude.
    private func press(_ event: NSEvent) -> Bool {
        // The arrows still change the tab until something was typed.
        if panel?.isTyping == true, event.keyCode != 53, panel?.hasTyped == true || ![123, 124].contains(event.keyCode) { return false }
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        let tabs = Tab.allCases, now = tabs.firstIndex(of: hub.tab)!
        switch event.keyCode {
        case 53: close()
        case 123: hub.tab = tabs[(now + tabs.count - 1) % tabs.count]
        case 124: hub.tab = tabs[(now + 1) % tabs.count]
        case 49: if !event.isARepeat { hub.player.playPause() }
        default:
            guard let number = event.charactersIgnoringModifiers.flatMap({ Int($0) }), tabs.indices.contains(number - 1) else { return false }
            hub.tab = tabs[number - 1]
        }
        return true
    }

    private func close() {
        guard hub.isOpen else { return }
        isHeld = false
        shownUntil = nil
        if let before = tabBefore {
            // Once it has faded out, so the other tab does not flash by.
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard !hub.isOpen, tabBefore == before else { return }
                hub.tab = before
                tabBefore = nil
            }
        }
        panel?.onKey = nil
        hub.notes.talker.stop()
        hub.wellness.talker.stop()
        hub.notes.save()
        hub.wellness.saveJournal()
        if panel?.isKeyWindow == true { // gives the keyboard back to the app in front
            panel?.orderOut(nil)
            panel?.orderFrontRegardless()
        }
        hub.isOpen = false
        Pointer.follow(nil)
        hub.isCarrying = false
        hub.showsMirror = false
        panel?.ignoresMouseEvents = true
    }
}
