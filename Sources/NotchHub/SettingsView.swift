import AVFoundation
import NotchCore
import ServiceManagement
import SwiftUI

/// Everything that can be set, in one place.
struct SettingsView: View {
    enum Page: String, CaseIterable {
        case general = "General", beside = "Beside notch", home = "Home", files = "Files", checkIn = "Check-in", health = "Health", permissions = "Permissions"
        var symbol: String {
            switch self {
            case .general: "gearshape.fill"
            case .beside: "rectangle.topthird.inset.filled"
            case .home: "house.fill"
            case .files: "tray.fill"
            case .health: "heart.fill"
            case .checkIn: "face.smiling"
            case .permissions: "lock.fill"
            }
        }
    }

    @Bindable var hub: Hub
    @ViewState private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @ViewState private var isSure = false
    /// Changes every two seconds, since macOS does not say when a permission changes.
    @ViewState private var looks = 0

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 2) {
                ForEach(Page.allCases, id: \.self) { page in
                    SideButton(title: page.rawValue, symbol: page.symbol, isOn: hub.settingsPage == page) { hub.settingsPage = page }
                }
                Spacer(minLength: 0)
            }
            .frame(width: 118)
            Divider().overlay(.white.opacity(0.12))
            ScrollView {
                VStack(spacing: 0) { page }.padding(.trailing, 8)
            }
            .id(hub.settingsPage)
            .frame(maxWidth: .infinity)
        }
        .onChange(of: hub.settingsPage) { isSure = false }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                if hub.isOpen { looks += 1; opensAtLogin = SMAppService.mainApp.status == .enabled }
            }
        }
    }

    @ViewBuilder private var page: some View {
        switch hub.settingsPage {
        case .general: general
        case .beside: beside
        case .home: home
        case .files: files
        case .health: health
        case .checkIn: checkIn
        case .permissions: permissions
        }
    }

    // MARK: Pages

    @ViewBuilder private var general: some View {
        toggle("Open at login", "Starts Notch Hub when you log in", Binding { opensAtLogin } set: { wanted in
            do { if wanted { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { NSLog("Open at login: \(error)") }
            opensAtLogin = SMAppService.mainApp.status == .enabled
        })
        row("Your data", hub.notes.recorder.isOn ? "Stop the recording first" : "Journal, notes, meetings, mood and health") {
            HStack(spacing: 4) {
                SettingsButton(hub.isExporting ? "Exporting…" : "Export all") { hub.exportData() }.disabled(hub.isExporting || hub.notes.recorder.isOn)
                SettingsButton("Show in Finder") { NSWorkspace.shared.open(.applicationSupportDirectory.appending(path: "Notch Hub")) }
            }
        }
        toggle("Open with Control-Option-N", "Opens the notch from the keyboard", $hub.usesHotkey)
        toggle("Swipes", "Beside the notch: sideways skips a song, down opens it", $hub.usesSwipes)
        toggle("Other screens", "The notch follows your pointer, also to a screen without one", $hub.followsScreens)
        toggle("Keep Mac awake while Claude works", "Not when the battery is at 20% or less", $hub.keepsAwake)
        row("Notch Hub \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")", "To start it again, open it from Applications") {
            SettingsButton("Quit") { NSApp.terminate(nil) }
        }
    }

    @ViewBuilder private var beside: some View {
        toggle("Song", "The cover, while something plays", $hub.showsSong)
        toggle("Claude", "When Claude works, is done or needs you", $hub.showsClaude)
        toggle("Volume", "For a moment, when it changes", $hub.showsVolume)
        toggle("AirPods", "How full they are, when they connect", $hub.showsHeadphones)
        toggle("Replace the macOS volume and brightness displays", hub.takesKeys && !MediaKeys.isAllowed ? "Waiting for Accessibility, see Permissions" : hub.takesKeys ? "Shown beside the notch instead" : "Needs Accessibility", $hub.takesKeys, isWarning: hub.takesKeys && !MediaKeys.isAllowed)
    }

    @ViewBuilder private var home: some View {
        toggle("Message of the day", "A few kind words at the top", $hub.showsWord)
        toggle("Cat", "Lives at the top of Home. Click to pet it", $hub.showsPet)
        toggle("Steps", "Today's steps from your iPhone", $hub.showsSteps)
        toggle("Batteries", "AirPods on the top line, and your iPhone beside the notch when it is low or plugged in", $hub.showsBatteries)
        row("Under the date", "What the right side shows") {
            HStack(spacing: 4) {
                SettingsButton("Events", isOn: !hub.showsReminders) { hub.showsReminders = false }
                SettingsButton("Reminders", isOn: hub.showsReminders) { hub.showsReminders = true }
            }
        }
        row("Weather", "Sends only your rough area to Open-Meteo") {
            if hub.weather.access == .allowed { Link("Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!).font(.system(size: 11)) }
            else { access(hub.weather.access, "Privacy_LocationServices") { hub.weather.ask() } }
        }
        spotify
    }

    @ViewBuilder private var files: some View {
        toggle("Keep screenshots in the notch", "Copies each new one and puts it on the shelf", $hub.takesShots)
        toggle("Clipboard history", "The last texts you copied, never saved to disk", Binding { hub.clipboard.isOn } set: { hub.keepCopies($0) })
    }

    @ViewBuilder private var checkIn: some View {
        toggle("Friendly nudges", "Until today's mood, water and journal are done", Bindable(hub.wellness).nudges)
        row("How often", "Only while you are at the Mac") {
            HStack(spacing: 4) {
                ForEach([15, 30, 60], id: \.self) { minutes in SettingsButton("\(minutes) min", isOn: hub.wellness.nudgeEvery == minutes) { hub.wellness.nudgeEvery = minutes } }
            }
        }
        .opacity(hub.wellness.nudges ? 1 : 0.4).disabled(!hub.wellness.nudges)
        amount("Water goal", "\(hub.wellness.glasses) glasses", hub.wellness.glasses, 1, 4...12) { hub.wellness.glasses = $0 }
        toggle("Stand reminder", "After an hour at the Mac, then every half hour", Bindable(hub.wellness).remindsToStand)
    }

    @ViewBuilder private var health: some View {
        toggle("Numbers from my iPhone", hub.wellness.problem ?? (hub.wellness.isConnected ? "Over your Wi-Fi, without iCloud" : "Makes a shortcut and opens AirDrop"),
               Binding { hub.wellness.isConnected } set: { $0 ? hub.wellness.connect() : hub.wellness.disconnect() }, isWarning: hub.wellness.problem != nil)
        if hub.wellness.isConnected {
            row("Shortcut", "One send for each new Wi-Fi. It remembers the others.") {
                SettingsButton(hub.wellness.isMakingShortcut ? "Making it…" : "Send to iPhone") { hub.wellness.connect() }.disabled(hub.wellness.isMakingShortcut)
            }
        }
        stepper("Move goal", "\(hub.wellness.goals.move) kcal", \.move, 50, 50...3000)
        stepper("Exercise goal", "\(hub.wellness.goals.exercise) min", \.exercise, 5, 5...300)
        stepper("Stand goal", "\(hub.wellness.goals.stand) h", \.stand, 1, 1...24)
    }

    @ViewBuilder private var spotify: some View {
        let state = hub.spotify.state
        row("Spotify queue", state == .ready ? "Connected" : "See, change and add songs. Needs Spotify Premium.") {
            if state != .ready { SettingsButton("Connect") { hub.showsQueue = true; hub.tab = .home } }
        }
        if state != .needsID {
            row("Disconnect Spotify", isSure ? "You would have to paste the Client ID again" : "Forgets the sign-in on this Mac", isWarning: isSure) {
                HStack(spacing: 4) {
                    if isSure { SettingsButton("Keep") { isSure = false } }
                    SettingsButton(isSure ? "Yes, disconnect" : "Disconnect") { if isSure { hub.spotify.forget() }; isSure.toggle() }
                }
            }
        }
    }

    @ViewBuilder private var permissions: some View {
        // Read again with each look.
        let _ = looks
        row("Calendar", "Your next events") { access(Agenda.access(to: .event), "Privacy_Calendars") { hub.agenda.ask() } }
        row("Reminders", "Your open reminders") { access(Agenda.access(to: .reminder), "Privacy_Reminders") { hub.reminders.ask() } }
        row("Location", "The weather") { access(hub.weather.access, "Privacy_LocationServices") { hub.weather.ask() } }
        row("Microphone", "Meetings and spoken notes") { access(capture(.audio), "Privacy_Microphone") { ask(.audio) } }
        row("Camera", "The mirror") { access(capture(.video), "Privacy_Camera") { ask(.video) } }
        row("Accessibility", "Volume and brightness keys") { access(MediaKeys.isAllowed ? .allowed : .denied, "Privacy_Accessibility") {} }
    }

    // MARK: Permissions

    private func capture(_ kind: AVMediaType) -> Agenda.Access {
        switch AVCaptureDevice.authorizationStatus(for: kind) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    private func ask(_ kind: AVMediaType) { Task { _ = await AVCaptureDevice.requestAccess(for: kind); looks += 1 } }

    @ViewBuilder private func access(_ access: Agenda.Access, _ pane: String, ask: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            switch access {
            case .allowed: Label("Allowed", systemImage: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(.green)
            case .notAsked: SettingsButton("Allow…", action: ask)
            case .denied: Text("Off").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if access != .notAsked { SettingsButton("Open settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!) } }
        }
    }

    // MARK: Rows

    private func row(_ title: String, _ detail: String, isWarning: Bool = false, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text(detail).font(.system(size: 10)).foregroundStyle(isWarning ? Color.orange : .secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            control().fixedSize()
        }
        .frame(height: 35)
    }

    private func toggle(_ title: String, _ detail: String, _ isOn: Binding<Bool>, isWarning: Bool = false) -> some View {
        row(title, detail, isWarning: isWarning) { Toggle(title, isOn: isOn).toggleStyle(NotchSwitch()) }
    }

    private func stepper(_ title: String, _ value: String, _ goal: WritableKeyPath<Wellness.Goals, Int>, _ step: Int, _ range: ClosedRange<Int>) -> some View {
        amount(title, value, hub.wellness.goals[keyPath: goal], step, range) { hub.wellness.goals[keyPath: goal] = $0 }
    }

    private func amount(_ title: String, _ value: String, _ now: Int, _ step: Int, _ range: ClosedRange<Int>, set: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.system(size: 12, weight: .medium))
            Spacer()
            Text(value).font(.system(size: 12, weight: .semibold).monospacedDigit())
            IconButton("minus.circle", "Lower the \(title.lowercased())", size: 14, isOn: now > range.lowerBound) { set(max(range.lowerBound, now - step)) }
            IconButton("plus.circle.fill", "Raise the \(title.lowercased())", size: 14, isOn: now < range.upperBound) { set(min(range.upperBound, now + step)) }
        }
        .frame(height: 28)
    }
}

/// The switch of macOS turns gray in a panel that is not the active window, so on would look like off.
private struct NotchSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule().fill(configuration.isOn ? Color.green : .white.opacity(0.2)).frame(width: 30, height: 18)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) { Circle().fill(.white).padding(2) }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: configuration.isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

private struct SettingsButton: View {
    let title: String, isOn: Bool, action: () -> Void
    @ViewState private var isHovered = false

    init(_ title: String, isOn: Bool = false, action: @escaping () -> Void) { self.title = title; self.isOn = isOn; self.action = action }

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(isOn ? .black : .white).padding(.horizontal, 9).frame(height: 20)
                .background(.white.opacity(isOn ? 0.95 : isHovered ? 0.24 : 0.14), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onPointer { isHovered = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
