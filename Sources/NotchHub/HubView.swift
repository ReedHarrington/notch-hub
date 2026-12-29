import NotchCore
import SwiftUI

/// Black shape that hangs from the top of the screen: the size of the notch when closed, a panel when open.
struct HubView: View {
    let hub: Hub
    let notch: CGSize
    /// Without a notch behind it, the closed strip shows only when there is something on it.
    var isReal = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var size: CGSize {
        hub.isOpen ? NotchLayout.openSize : CGSize(width: notch.width + hub.leftWing + hub.rightWing, height: notch.height)
    }

    var body: some View {
        ZStack(alignment: .top) {
            UnevenRoundedRectangle(bottomLeadingRadius: hub.isOpen ? 26 : 10, bottomTrailingRadius: hub.isOpen ? 26 : 10, style: .continuous)
                .fill(.black)
                .opacity(isReal || hub.isOpen || hub.leftWing + hub.rightWing > 0 ? 1 : 0)
                .shadow(color: .black.opacity(hub.isOpen ? 0.45 : 0), radius: 12, y: 4)
            if hub.isOpen {
                OpenPanel(hub: hub, notch: notch).transition(.opacity)
            } else {
                HStack(spacing: 0) {
                    LeftWing(hub: hub, isStill: reduceMotion).frame(width: hub.leftWing, height: notch.height).clipped()
                    Spacer(minLength: 0)
                    RightWing(hub: hub, isStill: reduceMotion).frame(width: hub.rightWing, height: notch.height).clipped()
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .offset(x: (hub.rightWing - hub.leftWing) / 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.12), value: hub.isOpen)
        .animation(reduceMotion ? nil : .spring(duration: 0.32), value: [hub.leftWing, hub.rightWing])
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }
}

private struct LeftWing: View {
    let hub: Hub
    let isStill: Bool
    var body: some View {
        if let step = hub.notice?.step {
            Wave(emoji: step.emoji, isStill: isStill)
        } else if let notice = hub.notice {
            Image(systemName: notice.symbol).font(.system(size: notice.isQuiet ? 9 : 13, weight: .semibold))
                .foregroundStyle(notice.isGood ? .green : .white).opacity(notice.isQuiet ? 0.6 : 1)
        } else if hub.notes.recorder.isOn {
            Circle().fill(.red).frame(width: 8, height: 8).accessibilityLabel("Recording")
        } else if hub.isClaudeBeside {
            Spark(isMoving: hub.claude.working > 0 && !isStill).frame(width: 12, height: 12).opacity(0.55)
        } else if hub.isSongBeside {
            Cover(image: hub.player.cover, corner: 5).frame(width: 22, height: 22)
        }
    }
}

/// How full a device is.
private struct Level: View {
    let symbol: String, percent: Int
    var isPluggedIn = false
    let help: String
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            if isPluggedIn { Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(.green) }
            Text("\(percent)%").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(isPluggedIn ? .green : percent <= 20 ? .yellow : .white)
        }
        .fixedSize().help(help).accessibilityElement(children: .ignore).accessibilityLabel(help)
    }
}

/// Waves a few times to say hello.
private struct Wave: View {
    let emoji: String, isStill: Bool
    @ViewState private var isUp = false
    var body: some View {
        Text(emoji).font(.system(size: 15))
            .rotationEffect(.degrees(isUp ? 18 : -8), anchor: .bottom)
            .animation(isStill ? nil : .easeInOut(duration: 0.3).repeatCount(7, autoreverses: true), value: isUp)
            .onAppear { if !isStill { isUp = true } }
            .accessibilityHidden(true)
    }
}

private struct RightWing: View {
    let hub: Hub
    let isStill: Bool
    var body: some View {
        if let notice = hub.notice, !notice.isQuiet {
            if let level = notice.level {
                Bar(fraction: level, color: .white).padding(.horizontal, 9)
            } else {
                Text(notice.text).font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(notice.isGood ? .green : .white)
            }
        } else if hub.isClaudeWaiting {
            Image(systemName: "hand.raised.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(.yellow).accessibilityLabel("Claude needs you")
        }
    }
}

private struct OpenPanel: View {
    let hub: Hub
    let notch: CGSize

    var body: some View {
        Group {
            switch hub.tab {
            case .home where hub.showsQueue:
                QueueView(hub: hub)
            case .home:
                VStack(spacing: 8) {
                    HStack(spacing: 7) {
                        if hub.showsPet { PetButton(hub: hub) }
                        // Without a song the hello is in the place of the song instead.
                        if hub.player.track != nil { Text(Hello.text).font(.system(size: 12, weight: .semibold)).fixedSize() }
                        if hub.showsWord { Text(DailyWord.line(on: .now)).font(.system(size: 12, weight: .medium, design: .serif)).italic().foregroundStyle(.white.opacity(0.75)).minimumScaleFactor(0.8) }
                        Spacer(minLength: 4)
                        if hub.showsBatteries {
                            if let headphones = hub.devices.now, let percent = headphones.percent { Level(symbol: headphones.symbol, percent: percent, help: headphones.detail.isEmpty ? "\(headphones.name) \(percent)%" : headphones.detail) }
                        }
                        // Yesterday's would look like today's.
                        if hub.showsSteps, let health = hub.wellness.reading, health.day == DayLog.key(.now), let steps = health.steps {
                            Button { hub.tab = .you } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "figure.walk").font(.system(size: 11, weight: .semibold)).foregroundStyle(.pink)
                                    Text("\(Int(steps).formatted()) steps").font(.system(size: 12, weight: .semibold).monospacedDigit())
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain).fixedSize().help("From your iPhone at \(health.date?.formatted(date: .omitted, time: .shortened) ?? health.time)")
                        }
                    }
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 20) {
                        SongRow(player: hub.player, spotify: hub.spotify, output: hub.output, isOpen: hub.isOpen, showDevices: { hub.showsDevices.toggle() }) { hub.showsQueue = true }
                        Divider().overlay(.white.opacity(0.12))
                        Group {
                            if hub.showsDevices { DeviceList(spotify: hub.spotify) { hub.showsDevices = false } }
                            else if hub.showsMirror { Mirror().clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).accessibilityLabel("Mirror") }
                            else { DayView(hub: hub) }
                        }
                        .frame(width: 200)
                    }
                    .frame(height: 112)
                    Divider().overlay(.white.opacity(0.12))
                    WeatherStrip(weather: hub.weather).frame(maxHeight: .infinity)
                }
            case .shelf:
                ShelfView(hub: hub)
            case .clipboard:
                ClipboardView(hub: hub)
            case .notes:
                NotesView(notes: hub.notes)
            case .claude:
                ClaudeView(claude: hub.claude, asker: hub.asker)
            case .you:
                WellnessView(wellness: hub.wellness)
            case .settings:
                SettingsView(hub: hub)
            case .battery:
                BatteryView(hub: hub)
            case .launch:
                LaunchView(hub: hub)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, notch.height + 8)
        .padding(.bottom, 14)
        .overlay(alignment: .top) {
            HStack(spacing: 2) {
                TabButton(hub: hub, tab: .home, symbol: "house.fill", label: "Home")
                TabButton(hub: hub, tab: .shelf, symbol: "tray.fill", label: "Files")
                TabButton(hub: hub, tab: .clipboard, symbol: "doc.on.clipboard.fill", label: "Clipboard")
                TabButton(hub: hub, tab: .notes, symbol: "square.and.pencil", label: "Notes")
                TabButton(hub: hub, tab: .claude, symbol: "claude", label: "Claude")
                TabButton(hub: hub, tab: .you, symbol: "heart.fill", label: "You")
                TabButton(hub: hub, tab: .launch, symbol: "square.grid.2x2.fill", label: "Quick launch")
                Spacer()
                if let percent = hub.battery.percent {
                    Button { hub.tab = .battery } label: {
                        HStack(spacing: 3) {
                            if hub.battery.isPluggedIn { Image(systemName: "bolt.fill").foregroundStyle(.green) }
                            Text("\(percent)%").foregroundStyle(hub.battery.isPluggedIn ? .green : percent <= 20 ? .yellow : hub.tab == .battery ? .white : .gray)
                        }
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .padding(.horizontal, 4).frame(height: 24).contentShape(.rect)
                    }
                    .buttonStyle(.plain).fixedSize().opensTab(.battery, of: hub).accessibilityLabel("Battery \(percent)%")
                }
                if hub.notes.recorder.isOn {
                    Button { hub.record() } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "stop.fill").font(.system(size: 9))
                            if let started = hub.notes.recorder.started { Text(started, style: .timer).font(.system(size: 11, weight: .semibold).monospacedDigit()) }
                        }
                        .padding(.horizontal, 8).frame(height: 20).background(.red, in: .capsule).contentShape(.capsule)
                    }
                    .buttonStyle(.plain).fixedSize().accessibilityLabel("Stop recording")
                } else {
                    IconButton("mic.fill", "Record a meeting") { hub.record() }
                }
                IconButton("person.crop.square", "Mirror", isOn: hub.showsMirror) { hub.tab = .home; hub.showsMirror.toggle() }
                TabButton(hub: hub, tab: .settings, symbol: "gearshape.fill", label: "Settings")
            }
            .frame(height: notch.height)
            .padding(.horizontal, 16)
        }
        .frame(width: NotchLayout.openSize.width, height: NotchLayout.openSize.height, alignment: .top)
        .overlay { HintLayer() }
        .coordinateSpace(.named(Hint.space))
    }
}

private struct TabButton: View {
    let hub: Hub, tab: Tab, symbol: String, label: String
    var body: some View { IconButton(symbol, label, isOn: hub.tab == tab) { hub.tab = tab }.opensTab(tab, of: hub) }
}

/// Changes the tab when pointed at.
private struct OpensTab: ViewModifier {
    let hub: Hub, tab: Tab
    @ViewState private var isHovered = false

    func body(content: Content) -> some View {
        content
            .onPointer { isHovered = $0 }
            .task(id: isHovered) {
                // A pointer that was already here when the hotkey opened the panel does not count.
                guard isHovered, NSEvent.mouseLocation != hub.openedAt else { return }
                // A short wait, so passing over the other tabs does not flip through them.
                try? await Task.sleep(for: .milliseconds(100))
                // A held button is a drawing or a file on its way somewhere.
                guard !Task.isCancelled, NSEvent.pressedMouseButtons == 0 || hub.isCarrying && [.shelf, .launch].contains(tab) else { return }
                hub.tab = tab
            }
    }
}

private extension View {
    func opensTab(_ tab: Tab, of hub: Hub) -> some View { modifier(OpensTab(hub: hub, tab: tab)) }
}

/// Today's date with either the next events or the open reminders.
private struct DayView: View {
    let hub: Hub

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 2) {
                Text(Date.now, format: .dateTime.weekday(.abbreviated).day().month()).font(.system(size: 12, weight: .semibold)).foregroundStyle(.red)
                Spacer()
                IconButton("calendar", "Events", size: 11, isOn: !hub.showsReminders) { hub.showsReminders = false }
                IconButton("checklist", "Reminders", size: 11, isOn: hub.showsReminders) { hub.showsReminders = true }
            }
            .frame(height: 16)
            let due = hub.notes.due
            if !due.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(due.prefix(2).enumerated()), id: \.offset) { index, line in DueRow(line: line) { Task { await hub.notes.toggleDue(index) } } }
                    if due.count > 2 {
                        Button("\(due.count - 2) more due") { hub.notes.historyPage = .reminders; hub.notes.showsHistory = true; hub.tab = .notes }
                            .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.secondary).padding(.leading, 25)
                    }
                }
            }
            // Fewer rows below, so that nothing is cut in half.
            let room = due.isEmpty ? 3 : due.count == 1 ? 2 : 1
            if hub.showsReminders { RemindersView(reminders: hub.reminders, most: room) } else { AgendaView(agenda: hub.agenda, most: room) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A reminder from the user's notes that is due.
private struct DueRow: View {
    let line: ListLine, toggle: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            TickButton(line: line, action: toggle)
            Text(line.due?.text ?? line.text).font(.system(size: 11, weight: .semibold)).lineLimit(1).strikethrough(line.kind == .done).foregroundStyle(line.kind == .done ? .secondary : .primary)
            Spacer(minLength: 4)
            if let due = line.due { DueText(due: due, isDone: line.kind == .done) }
        }
    }
}

/// Asks for access, or says that macOS refuses it.
private struct AccessView: View {
    let access: Agenda.Access, invite: String, button: String, blocked: String, pane: String
    let ask: () -> Void

    var body: some View {
        Text(access == .notAsked ? invite : blocked).font(.system(size: 12)).foregroundStyle(.secondary)
        PillButton(access == .notAsked ? button : "Open settings", color: .white) {
            if access == .notAsked { ask() } else { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!) }
        }
    }
}

private struct RemindersView: View {
    let reminders: Reminders, most: Int

    var body: some View {
        if reminders.access != .allowed {
            AccessView(access: reminders.access, invite: "See your reminders here", button: "Show my reminders", blocked: "macOS is blocking reminders", pane: "Privacy_Reminders") { reminders.ask() }
        } else if reminders.tasks.isEmpty {
            Text("Nothing to do").font(.system(size: 12)).foregroundStyle(.secondary)
        }
        ForEach(reminders.tasks.prefix(most)) { todo in
            HStack(spacing: 5) {
                IconButton("circle", "Tick off \(todo.title)", size: 13) { reminders.finish(todo) }.frame(width: 20, height: 24).tint(todo.color)
                VStack(alignment: .leading, spacing: 0) {
                    Text(todo.title).font(.system(size: 11, weight: .semibold))
                    if let due = todo.due { Text(time(due, todo.hasTime)).font(.system(size: 10)).foregroundStyle(isLate(due, todo.hasTime) ? .red : .secondary) }
                }
                .lineLimit(1)
            }
        }
    }

    private func isLate(_ due: Date, _ hasTime: Bool) -> Bool { due < (hasTime ? .now : Calendar.current.startOfDay(for: .now)) }
    private func time(_ due: Date, _ hasTime: Bool) -> String {
        let day = Calendar.current.isDateInToday(due) ? "Today" : due.formatted(.dateTime.day().month())
        return hasTime ? day + " " + due.formatted(date: .omitted, time: .shortened) : day
    }
}

private struct ClipboardView: View {
    let hub: Hub
    @ViewState private var copied: UUID?

    var body: some View {
        let clipboard = hub.clipboard
        if !clipboard.isOn || clipboard.isBlocked || clipboard.items.isEmpty {
            VStack(spacing: 6) {
                if clipboard.isBlocked {
                    Text("macOS is blocking the clipboard").font(.system(size: 13, weight: .semibold))
                    Text("System Settings, Privacy & Security, Paste from Other Apps").font(.system(size: 12)).foregroundStyle(.secondary)
                } else if clipboard.isOn {
                    Text("Your copy history").font(.system(size: 13, weight: .semibold))
                    Text("Copy text in any app and it shows up here. Click it later to copy it again.").font(.system(size: 12)).foregroundStyle(.secondary)
                } else {
                    Text("Keep the last \(Clipboard.most) texts you copy?").font(.system(size: 13, weight: .semibold))
                    Text("Only on this Mac, and gone when Notch Hub quits").font(.system(size: 12)).foregroundStyle(.secondary)
                    PillButton("Turn on", color: .white) { hub.keepCopies(true) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 12) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(clipboard.items) { item in
                            CopyRow(text: item.text, isCopied: copied == item.id) {
                                clipboard.copy(item)
                                copied = clipboard.items.first?.id
                            } remove: { clipboard.remove(item) }
                        }
                    }
                }
                VStack(spacing: 10) {
                    PillButton("Clear", color: .white) { clipboard.clear() }
                    PillButton("Turn off", color: .white) { hub.keepCopies(false) }
                }
            }
        }
    }
}

private struct CopyRow: View {
    let text: String, isCopied: Bool
    let copy: () -> Void, remove: () -> Void
    @ViewState private var isHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: copy) {
                HStack {
                    // Only the start is drawn: a long text would be slow to lay out.
                    Text(verbatim: text.prefix(200).split(whereSeparator: \.isWhitespace).joined(separator: " ")).lineLimit(1)
                    Spacer(minLength: 0)
                    if isCopied { Text("Copied").foregroundStyle(.green).fontWeight(.semibold) }
                }
                .font(.system(size: 12))
                .frame(height: 28)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Copies this text again")
            if isHovered { IconButton("xmark", "Forget this text", size: 10, action: remove) }
        }
        .padding(.horizontal, 10)
        .background(.white.opacity(isHovered ? 0.16 : 0.07), in: .rect(cornerRadius: 8, style: .continuous))
        .onPointer { isHovered = $0 }
    }
}

private struct AgendaView: View {
    let agenda: Agenda, most: Int

    var body: some View {
        if agenda.access != .allowed {
            AccessView(access: agenda.access, invite: "See your next events here", button: "Show my calendar", blocked: "macOS is blocking the calendar", pane: "Privacy_Calendars") { agenda.ask() }
        } else if agenda.meetings.isEmpty {
            Text("Nothing in the next 7 days").font(.system(size: 12)).foregroundStyle(.secondary)
        }
        ForEach(agenda.meetings.prefix(most)) { meeting in
            HStack(spacing: 7) {
                Capsule().fill(meeting.color).frame(width: 3, height: 24)
                VStack(alignment: .leading, spacing: 0) {
                    Text(meeting.title).font(.system(size: 11, weight: .semibold))
                    Text(time(meeting)).font(.system(size: 10)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if let link = meeting.link { PillButton("Join", color: .green, isSmall: true) { NSWorkspace.shared.open(link) } }
            }
        }
    }

    private func time(_ meeting: Meeting) -> String {
        let isToday = Calendar.current.isDateInToday(meeting.start)
        if meeting.isAllDay { return isToday || meeting.start < .now ? "All day" : meeting.start.formatted(.dateTime.weekday()) + ", all day" }
        if meeting.start <= .now { return "Now, until " + meeting.end.formatted(date: .omitted, time: .shortened) }
        let hour = meeting.start.formatted(date: .omitted, time: .shortened)
        return isToday ? hour : meeting.start.formatted(.dateTime.weekday()) + " " + hour
    }
}

private struct ShelfView: View {
    let hub: Hub
    private var shelf: Shelf { hub.shelf }
    @ViewState private var isTargeted = false

    var body: some View {
        if let shot = hub.shot { ShotView(shot: shot, hub: hub).id(shot.file) } else { files }
    }

    private var files: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isTargeted ? Color.blue : .white.opacity(0.2), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .background(Color.blue.opacity(isTargeted ? 0.15 : 0), in: .rect(cornerRadius: 14, style: .continuous))
                if shelf.files.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.down").font(.system(size: 24))
                        Text("Drop files here").font(.system(size: 13, weight: .semibold))
                        if hub.takesShots { Text("New screenshots show up here too").font(.system(size: 11)) }
                    }
                    .foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) { ForEach(shelf.files, id: \.self) { FileCard(url: $0, shelf: shelf) { hub.draw(on: $0) } } }.padding(.horizontal, 10)
                    }
                }
            }
            .contentShape(.rect)
            .dropDestination(for: URL.self) { urls, _ in
                shelf.add(urls)
                return urls.contains(where: \.isFileURL)
            } isTargeted: { isTargeted = $0 }
            if !shelf.files.isEmpty {
                VStack(spacing: 10) {
                    PillButton("AirDrop", color: .blue) { shelf.airDrop() }
                    PillButton("Clear", color: .white) { shelf.clear() }
                }
            }
        }
    }
}

/// The screenshot just taken, as large as fits. Drag it anywhere, or draw on it.
private struct ShotView: View {
    let shot: Hub.Shot, hub: Hub
    @ViewState private var picture: NSImage?

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let picture {
                    Image(nsImage: picture).resizable().scaledToFit().clipShape(.rect(cornerRadius: 8, style: .continuous))
                        .onDrag { NSItemProvider(object: shot.file as NSURL) }
                        .onTapGesture(count: 2) { NSWorkspace.shared.open(shot.file) }
                        .accessibilityElement().accessibilityLabel("New screenshot")
                } else { Color.clear }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 10) {
                Label(shot.isCopied ? "Copied" : "Saved", systemImage: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.green)
                PillButton("Draw on it", color: .blue) { hub.draw(on: shot.file) }
                PillButton("All files", color: .white) { hub.shot = nil }
            }
            .fixedSize()
        }
        .task { picture = await FileCard.small(shot.file, 1200).map { NSImage(cgImage: $0, size: .zero) } }
    }
}

private struct FileCard: View {
    let url: URL
    let shelf: Shelf
    let draw: (URL) -> Void
    @ViewState private var isHovered = false
    @ViewState private var picture: NSImage?
    private var isPicture: Bool { ["png", "jpg", "jpeg", "heic", "tiff"].contains(url.pathExtension.lowercased()) }

    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: picture ?? NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit().clipShape(.rect(cornerRadius: picture == nil ? 0 : 5)).frame(width: 76, height: 56)
            Text(url.lastPathComponent).font(.system(size: 11)).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center)
        }
        .frame(width: 88, height: 112)
        .background(.white.opacity(isHovered ? 0.1 : 0), in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .overlay(alignment: .topTrailing) {
            if isHovered { IconButton("xmark.circle.fill", "Take \(url.lastPathComponent) off the list") { shelf.remove(url) } }
        }
        .overlay(alignment: .topLeading) {
            if isHovered && isPicture { IconButton("pencil.circle.fill", "Draw on \(url.lastPathComponent)") { draw(url) } }
        }
        .task { if isPicture { picture = await Self.small(url, 160).map { NSImage(cgImage: $0, size: .zero) } } }
        .onPointer { isHovered = $0 }
        .onDrag { NSItemProvider(object: url as NSURL) }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            if isPicture { Button("Draw on it") { draw(url) } }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Take off the list") { shelf.remove(url) }
        }
        .help(url.lastPathComponent)
    }

    nonisolated static func small(_ url: URL, _ longest: Int) async -> CGImage? {
        await Task.detached {
            CGImageSourceCreateWithURL(url as CFURL, nil).flatMap {
                CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: longest, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
            }
        }.value
    }
}

private struct ClaudeView: View {
    let claude: ClaudeWatch, asker: Asker

    var body: some View {
        content.task {
            while !Task.isCancelled {
                await claude.readChats()
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    @ViewBuilder private var content: some View {
        if let ask = claude.asks.first {
            AskView(ask: ask, title: claude.chats[ask.session]?.title ?? ask.project, others: claude.asks.count - 1) { claude.answer(ask, $0) }.id(ask.id)
        } else {
            VStack(spacing: 6) {
                if asker.state == .idle { list } else { AnswerView(asker: asker) }
                QuestionField(asker: asker)
            }
        }
    }

    @ViewBuilder private var list: some View {
        if claude.sessions.isEmpty {
            VStack(spacing: 4) {
                Text("No Claude Code sessions").font(.system(size: 13, weight: .semibold))
                Text("They show up here when you send Claude a message").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 4) {
                    ForEach(claude.sessions) { session in
                        SessionRow(session: session, chat: claude.chats[session.id]) { claude.show(session) } dismiss: { claude.dismiss(session) }
                    }
                }
            }
        }
    }
}

private struct QuestionField: View {
    @Bindable var asker: Asker

    var body: some View {
        HStack(spacing: 7) {
            Symbol(name: "claude", size: 11).foregroundStyle(Color.claude)
            TextField("Ask Claude something", text: $asker.question).textFieldStyle(.plain).font(.system(size: 12)).onSubmit { asker.ask() }.accessibilityLabel("Question")
            if !asker.question.isEmpty { IconButton("arrow.up.circle.fill", "Ask", size: 14) { asker.ask() } }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(.white.opacity(0.1), in: .rect(cornerRadius: 9, style: .continuous))
    }
}

private struct AnswerView: View {
    let asker: Asker

    private var text: String {
        switch asker.state {
        case .idle: ""
        case .asking: "Thinking…"
        case .answered(let answer): answer
        case .notInstalled: "This needs Claude Code for the Terminal, which is not on this Mac yet."
        case .notSignedIn: "Claude Code is not signed in yet. Open Terminal, type claude, and sign in once."
        case .failed(let reason): "That did not work. " + reason
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(asker.asked).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    Text(text).font(.system(size: 13)).foregroundStyle(asker.state == .asking ? .secondary : .primary).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if case .answered(let answer) = asker.state {
                IconButton("doc.on.doc", "Copy the answer", size: 11) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(answer, forType: .string) }
            }
            IconButton("xmark", asker.state == .asking ? "Stop asking" : "Close the answer", size: 11) { asker.close() }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 9, style: .continuous))
    }
}

/// Shows exactly what Claude wants to do, with Allow and Deny.
private struct AskView: View {
    let ask: ClaudeAsk, title: String
    let others: Int
    let answer: (ClaudeAsk.Answer) -> Void
    /// Off for a moment, so a click meant for the question before does not answer this one.
    @ViewState private var isReady = false
    @ViewState private var isAnswered = false
    @ViewState private var hasMore = false

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "hand.raised.fill").foregroundStyle(.yellow)
                    Text("\(title) wants to use \(ask.tool)").fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    if hasMore { Label("Scroll for more", systemImage: "arrow.down").foregroundStyle(.yellow).font(.system(size: 11, weight: .semibold)).fixedSize() }
                }
                .font(.system(size: 12))
                ScrollView {
                    Text(verbatim: ask.detail).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                }
                .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height - $0.visibleRect.maxY > 2 } action: { hasMore = $1 }
                .background(.white.opacity(0.08), in: .rect(cornerRadius: 9, style: .continuous))
            }
            VStack(spacing: 8) {
                PillButton("Allow", color: .green) { choose(.allow) }
                PillButton("Deny", color: .red) { choose(.deny) }
                if others > 0 { Text("\(others) more").font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            .frame(width: 70)
            .disabled(!isReady || isAnswered)
            .opacity(isReady && !isAnswered ? 1 : 0.4)
        }
        .task { try? await Task.sleep(for: .milliseconds(700)); isReady = true }
    }

    private func choose(_ choice: ClaudeAsk.Answer) { isAnswered = true; answer(choice) }
}

/// One line of weather along the bottom of Home.
private struct WeatherStrip: View {
    let weather: Weather

    var body: some View {
        HStack(spacing: 6) {
            if let report = weather.report {
                Image(systemName: report.look.symbol).symbolRenderingMode(.multicolor).font(.system(size: 14))
                Text(degrees(report.temperature)).font(.system(size: 14, weight: .semibold))
                Text(report.look.text).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                HStack(spacing: 16) {
                    fact("thermometer.medium", "\(degrees(report.high)) / \(degrees(report.low))", "High \(degrees(report.high)), low \(degrees(report.low))")
                    if let rain = report.rain { fact("drop.fill", "\(rain)%", "Chance of rain \(rain)%") }
                    fact("sunrise.fill", time(report.sunrise), "Sunrise \(time(report.sunrise))")
                    fact("sunset.fill", time(report.sunset), "Sunset \(time(report.sunset))")
                }
            } else if weather.access == .allowed {
                Text(weather.hasFailed ? "No weather right now" : "Getting the weather…").foregroundStyle(.secondary)
                Spacer()
            } else {
                Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor)
                Text(weather.access == .notAsked ? "Weather and sunset. Sends only your rough area to Open-Meteo." : "macOS is blocking your location").foregroundStyle(.secondary)
                Spacer(minLength: 8)
                PillButton(weather.access == .notAsked ? "Show weather" : "Open settings", color: .white, isSmall: true) {
                    if weather.access == .notAsked { weather.ask() }
                    else { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!) }
                }
            }
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .help("Weather data by Open-Meteo.com")
    }

    private func fact(_ symbol: String, _ text: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).symbolRenderingMode(.multicolor).font(.system(size: 12))
            Text(text).monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }
    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

/// What the chat is about, and below it what it is doing or what Claude said last.
private struct SessionRow: View {
    let session: ClaudeSession, chat: ClaudeChat?
    let open: () -> Void, dismiss: () -> Void
    @ViewState private var isHovered = false

    private var look: (symbol: String, color: Color, text: String) {
        switch session.state {
        case .waiting: ("hand.raised.fill", .yellow, "Needs you")
        case .working: ("claude", .claude, "Working")
        case .done: ("checkmark.circle.fill", .green, "Done")
        case .failed: ("exclamationmark.triangle.fill", .red, "Stopped by an error")
        }
    }
    private var isOver: Bool { session.state == .done || session.state == .failed }
    private var project: String { chat?.project ?? session.project }
    private var title: String { chat?.title ?? project }
    /// Folders for chats without a project have made-up names that say nothing.
    private var place: String? { chat?.title == nil || project.hasPrefix("scratch-") ? nil : project }
    private var detail: String? {
        switch session.state {
        case .working: session.activity ?? chat?.step ?? chat?.ask
        case .waiting: chat?.reply ?? chat?.ask
        case .done, .failed: chat?.reply ?? chat?.ask
        }
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Symbol(name: look.symbol, size: 13).foregroundStyle(look.color).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(title).font(.system(size: 12, weight: .semibold)).layoutPriority(1)
                        if let place { Text(place).font(.system(size: 10)).foregroundStyle(.secondary) }
                    }
                    if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(look.text).font(.system(size: 11, weight: .semibold)).foregroundStyle(look.color)
                    TimelineView(.periodic(from: .now, by: 10)) { now in Text(time(now.date)).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary) }
                }
                .fixedSize()
                .opacity(isHovered && isOver ? 0 : 1)
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 42)
            .background((session.state == .waiting ? Color.yellow : .white).opacity(isHovered ? 0.18 : session.state == .waiting ? 0.13 : 0.07), in: .rect(cornerRadius: 9, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title): \(look.text)\(detail.map { ", \($0)" } ?? "")")
        .overlay(alignment: .trailing) {
            if isHovered && isOver { IconButton("xmark", "Take off the list", size: 10, action: dismiss).padding(.trailing, 6) }
        }
        .onPointer { isHovered = $0 }
    }

    private func time(_ now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(session.since) / 60))
        let length = minutes < 1 ? "" : minutes < 60 ? "\(minutes) min" : minutes < 1440 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes / 1440) d"
        if length.isEmpty { return "just now" }
        return isOver ? "\(length) ago" : "for \(length)"
    }
}

struct Cover: View {
    let image: NSImage?
    let corner: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(.white.opacity(0.1))
            .overlay {
                if let image { Image(nsImage: image).resizable().scaledToFill() }
                else { Image(systemName: "music.note").font(.system(size: corner * 2)).foregroundStyle(.secondary) }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct SongRow: View {
    let player: Player, spotify: Spotify, output: SoundOutput, isOpen: Bool, showDevices: () -> Void, showQueue: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: showQueue) { Cover(image: player.cover, corner: 12).frame(width: 104, height: 104).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Cover, shows the queue")
            if let track = player.track {
                let device = track.isPlaying ? spotify.device(of: track, output: output.now) : nil
                VStack(alignment: .leading, spacing: device == nil ? 9 : 5) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title).font(.system(size: 14, weight: .semibold))
                        Text(spotify.likeProblem ?? [track.artist, track.app].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(spotify.likeProblem == nil ? Color.secondary : .orange)
                        if let device {
                            // Only Spotify can be sent somewhere else.
                            DeviceButton(device: device, canChange: track.app == "Spotify" && spotify.state == .ready, action: showDevices)
                        }
                    }
                    .lineLimit(1)
                    TimelineView(.periodic(from: .now, by: track.isPlaying ? 1 : 3600)) { context in
                        let position = track.position(at: max(context.date, track.readAt))
                        HStack(spacing: 8) {
                            Text(clock(position))
                            SeekBar(position: position, duration: track.duration) { player.jump(to: $0) }
                            Text(clock(track.duration))
                        }
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 14) {
                        if track.app == "Spotify", spotify.state != .needsID { LikeButton(spotify: spotify) }
                        IconButton("backward.fill", "Previous song") { player.previous() }
                        IconButton(track.isPlaying ? "pause.fill" : "play.fill", track.isPlaying ? "Pause" : "Play", size: 19) { player.playPause() }
                        IconButton("forward.fill", "Next song") { player.next() }
                        IconButton("list.bullet", "Queue", size: 13, action: showQueue)
                    }
                    .frame(maxWidth: .infinity)
                }
                .task(id: [track.title, track.artist, track.app, "\(spotify.canLike)", "\(isOpen)"]) { if isOpen { await spotify.follow(track) } }
                .task(id: [track.title, track.app, "\(spotify.state)", "\(isOpen)", "\(track.isPlaying)"]) { if isOpen, track.isPlaying { await spotify.followPlace(of: track) } }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Hello.text).font(.system(size: 18, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    Text("Nothing playing").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// Where the song plays. A click shows where else it could.
private struct DeviceButton: View {
    let device: PlayingOn, canChange: Bool, action: () -> Void
    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: device.symbol).font(.system(size: 10))
                Text(device.name).font(.system(size: 11, weight: .medium))
                if canChange { Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold)).opacity(isHovered ? 1 : 0.6) }
            }
            .foregroundStyle(.green).padding(.horizontal, 5).frame(height: 17)
            .background(.green.opacity(isHovered && canChange ? 0.18 : 0), in: .rect(cornerRadius: 5, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain).allowsHitTesting(canChange).padding(.leading, -5)
        .onPointer { isHovered = $0 }
        .accessibilityLabel("Playing on \(device.name)").accessibilityHint(canChange ? "Shows the other devices" : "")
    }
}

/// The devices Spotify can play on. A click takes the music there.
private struct DeviceList: View {
    let spotify: Spotify, close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Play on").font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                IconButton("xmark", "Close the devices", size: 10, action: close)
            }
            .frame(height: 22)
            if let devices = spotify.devices, !devices.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(devices) { device in DeviceLine(device: device, isOn: device.place == spotify.place) { spotify.play(on: device); close() } }
                    }
                }
            } else {
                Text(spotify.devices == nil ? "Looking for devices…" : "No device found. Open Spotify on one first.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: spotify.state) { await spotify.followDevices() }
    }
}

private struct DeviceLine: View {
    let device: PlayingOn.Choice, isOn: Bool, action: () -> Void
    @ViewState private var isHovered = false

    var body: some View {
        let shown = if case .other(let other) = device.place { other } else { PlayingOn(name: "This Mac", symbol: "laptopcomputer") }
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: shown.symbol).font(.system(size: 11)).frame(width: 16)
                Text(shown.name).font(.system(size: 12, weight: isOn ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
                if isOn { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
            }
            .foregroundStyle(isOn ? Color.green : .white).padding(.horizontal, 6).frame(height: 24)
            .background(.white.opacity(isHovered ? 0.12 : 0), in: .rect(cornerRadius: 6, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain).onPointer { isHovered = $0 }
        .accessibilityLabel("Play on \(shown.name)").accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Filled when the song is in the Liked Songs.
private struct LikeButton: View {
    let spotify: Spotify
    var body: some View {
        let isLiked = spotify.isLiked == true
        IconButton(isLiked ? "heart.fill" : "heart", isLiked ? "Liked, click to take it out of your Liked Songs" : "Like this song", size: 14, isOn: !isLiked) { spotify.like() }
            // Faint while Spotify has not said yet.
            .opacity(spotify.isLiked == nil ? 0.35 : 1)
            .overlay { if isLiked { Image(systemName: "heart.fill").font(.system(size: 14)).foregroundStyle(WellnessView.red).allowsHitTesting(false).accessibilityHidden(true) } }
    }
}

private struct Bar: View {
    let fraction: Double
    let color: Color
    var body: some View {
        GeometryReader { area in
            Capsule().fill(color.opacity(0.18))
            Capsule().fill(color).frame(width: area.size.width * min(1, max(0, fraction)))
        }
        .frame(height: 4)
    }
}

/// The song's progress. Click or drag to jump.
private struct SeekBar: View {
    let position: TimeInterval, duration: TimeInterval
    let jump: (TimeInterval) -> Void
    @ViewState private var dragged: Double?

    var body: some View {
        GeometryReader { area in
            Bar(fraction: dragged ?? (duration > 0 ? position / duration : 0), color: .white)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { if duration > 0 { dragged = min(1, max(0, $0.location.x / area.size.width)) } }
                    .onEnded { _ in if let dragged { jump(dragged * duration) }; dragged = nil })
        }
        .frame(height: 16)
        .accessibilityElement()
        .accessibilityLabel("Position in song")
        .accessibilityValue(clock(position))
        .accessibilityAdjustableAction { jump(min(duration, max(0, position + ($0 == .increment ? 10 : -10)))) }
    }
}

struct IconButton: View {
    let symbol: String, label: String, size: CGFloat, isOn: Bool, action: () -> Void
    @ViewState private var isHovered = false

    init(_ symbol: String, _ label: String, size: CGFloat = 14, isOn: Bool = true, action: @escaping () -> Void) {
        self.symbol = symbol; self.label = label; self.size = size; self.isOn = isOn; self.action = action
    }

    var body: some View {
        Button(action: action) {
            Symbol(name: symbol, size: size).frame(width: 28, height: 28)
                .foregroundStyle(isOn ? .white : .gray)
                .background(.white.opacity(isHovered ? 0.15 : 0), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .onPointer { isHovered = $0 }
        .hint(label, isHovered: isHovered)
        .accessibilityLabel(label)
    }
}

private struct PillButton: View {
    let title: String, color: Color, isSmall: Bool, action: () -> Void
    @ViewState private var isHovered = false

    init(_ title: String, color: Color, isSmall: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.color = color; self.isSmall = isSmall; self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: isSmall ? 10 : 12, weight: .semibold)).foregroundStyle(color)
                .padding(.horizontal, isSmall ? 7 : 10).padding(.vertical, isSmall ? 3 : 5)
                .background(color.opacity(isHovered ? 0.32 : 0.18), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onPointer { isHovered = $0 }
    }
}
