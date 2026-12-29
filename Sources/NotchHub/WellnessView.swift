import NotchCore
import SwiftUI

struct WellnessView: View {
    @Bindable var wellness: Wellness
    static let moods = [("😞", "Hard"), ("😕", "Low"), ("😐", "Okay"), ("🙂", "Good"), ("😄", "Great")]
    static let red = Color(red: 0.98, green: 0.16, blue: 0.33), green = Color(red: 0.62, green: 0.95, blue: 0.18), blue = Color(red: 0.15, green: 0.85, blue: 0.9)

    var body: some View {
        switch wellness.page {
        case .today: numbers
        case .history: JournalView(wellness: wellness)
        case .report: ReportView(wellness: wellness)
        }
    }

    private var numbers: some View {
        HStack(spacing: 18) {
            health.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().overlay(.white.opacity(0.12))
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day()).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if CheckIn.missing(wellness.today, glasses: wellness.glasses).isEmpty { Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(.green).accessibilityLabel("All done for today") }
                    Spacer(minLength: 0)
                    TinyButton(title: "Report") { wellness.page = .report }.help("Your week and month")
                    TinyButton(title: "History") { wellness.picked = nil; wellness.page = .history }.help("Your journal by day")
                }
                Spacer(minLength: 4)
                HStack(spacing: 0) {
                    heading("Mood", wellness.today.mood.map { "Feeling \(Self.moods[$0].1.lowercased())" } ?? "How are you today?")
                    mood
                }
                Spacer(minLength: 4)
                HStack(spacing: 0) {
                    heading("Water", "\(wellness.today.water) of \(wellness.glasses) glasses")
                    water
                }
                Spacer(minLength: 4)
                HStack(spacing: 6) {
                    Text("Journal").font(.system(size: 12, weight: .semibold))
                    Text(wellness.talker.message ?? "Return saves it with the time").font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    TalkButton(talker: wellness.talker) { wellness.talk() }
                }
                JournalNote(wellness: wellness).frame(height: 56).padding(.top, 4)
            }
            .frame(width: 262)
        }
    }

    // MARK: Apple Health

    private var isToday: Bool { wellness.reading?.day == DayLog.key(.now) }

    @ViewBuilder private var health: some View {
        if let reading = wellness.reading {
            // Yesterday's rings would look like today's.
            let now = isToday ? reading : nil, goals = wellness.goals
            VStack(spacing: 8) {
                HStack(spacing: 14) {
                    ZStack {
                        ring(now?.move, goals.move, Self.red, 0)
                        ring(now?.exercise, goals.exercise, Self.green, 1)
                        ring(now?.stand, goals.stand, Self.blue, 2)
                    }
                    .frame(width: 100, height: 100)
                    .accessibilityElement().accessibilityLabel("Activity rings")
                    .contentShape(.circle).onTapGesture { wellness.page = .report }.help("Week and month")
                    VStack(alignment: .leading, spacing: 5) {
                        row("Move", now?.move, goals.move, "kcal", Self.red)
                        row("Exercise", now?.exercise, goals.exercise, "min", Self.green)
                        row("Stand", now?.stand, goals.stand, "h", Self.blue)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 12) {
                    number("figure.walk", now?.steps, "steps")
                    number("heart.fill", now?.heart, "bpm")
                    Spacer(minLength: 0)
                }
                HStack(spacing: 6) {
                    Text(wellness.problem ?? (isToday ? "From your iPhone, \(reading.date?.formatted(date: .omitted, time: .shortened) ?? reading.time)" : "From your iPhone, \(reading.date?.formatted(.dateTime.weekday().month().day()) ?? reading.day)")).font(.system(size: 10)).foregroundStyle(wellness.problem == nil ? Color.secondary : .orange).lineLimit(2)
                    Spacer(minLength: 0)
                    if wellness.problem != nil { TinyButton(title: "Send again") { wellness.connect() }.disabled(wellness.isMakingShortcut) }
                }
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "heart.fill").font(.system(size: 24)).foregroundStyle(Self.red)
                Text(wellness.isMakingShortcut ? "Making your shortcut…" : wellness.isConnected ? "Waiting for your iPhone" : "Rings, steps and heart rate").font(.system(size: 13, weight: .semibold))
                Text(wellness.problem ?? (wellness.isConnected ? "AirDrop it to your iPhone, add it, then run Notch Health there." : "Your iPhone can send them over your Wi-Fi.")).font(.system(size: 11)).foregroundStyle(wellness.problem == nil ? Color.secondary : .orange)
                NoteButton(symbol: "iphone", title: wellness.isConnected ? "Send it again" : "Send to iPhone") { wellness.connect() }.disabled(wellness.isMakingShortcut)
            }
            .multilineTextAlignment(.center)
        }
    }

    private func ring(_ value: Double?, _ goal: Int, _ color: Color, _ place: CGFloat) -> some View {
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: 11)
            Circle().trim(from: 0, to: min(1, (value ?? 0) / Double(max(1, goal)))).stroke(color, style: StrokeStyle(lineWidth: 11, lineCap: .round)).rotationEffect(.degrees(-90))
                .opacity((value ?? 0) > 0 ? 1 : 0)
        }
        .padding(5.5 + place * 13)
    }

    private func row(_ name: String, _ value: Double?, _ goal: Int, _ unit: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.system(size: 10)).foregroundStyle(.secondary)
            Text("\(value.map { "\(Int($0.rounded()))" } ?? "–")/\(goal) \(unit)")
                .font(.system(size: 13, weight: .semibold).monospacedDigit()).foregroundStyle(color).frame(height: 16)
        }
    }

    private func number(_ symbol: String, _ value: Double?, _ unit: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(Self.red)
            Text(value.map { Int($0.rounded()).formatted() } ?? "–").font(.system(size: 14, weight: .semibold).monospacedDigit())
            Text(unit).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Noted by hand

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 12, weight: .semibold))
            Text(detail).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: 108, alignment: .leading)
    }

    private var mood: some View {
        HStack(spacing: 2) {
            ForEach(Self.moods.indices, id: \.self) { index in
                let isPicked = wellness.today.mood == index
                Button { wellness.setMood(index) } label: {
                    Text(Self.moods[index].0).font(.system(size: 19)).modifier(Lively(isPicked: isPicked)).frame(width: 28, height: 28)
                        .background(.white.opacity(isPicked ? 0.2 : 0), in: .circle)
                        .opacity(wellness.today.mood == nil || isPicked ? 1 : 0.35).contentShape(.circle)
                }
                .buttonStyle(.plain).help(Self.moods[index].1).accessibilityLabel("Mood: \(Self.moods[index].1)").accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
    }

    /// Click a drop to have drunk that much. Click the last full one to take it back.
    private var water: some View {
        // As wide as the faces above, however many glasses there are.
        let count = wellness.today.water, width = min(18.5, 148 / CGFloat(max(1, wellness.glasses)))
        return HStack(spacing: 0) {
            ForEach(0..<wellness.glasses, id: \.self) { index in
                Button { wellness.drink((index + 1 == count ? index : index + 1) - count) } label: {
                    Image(systemName: index < count ? "drop.fill" : "drop").font(.system(size: min(15, width * 0.85))).foregroundStyle(index < count ? .cyan : .white.opacity(0.35))
                        .symbolEffect(.bounce, value: index == count - 1).frame(width: width, height: 24).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel(index == 0 ? "1 glass" : "\(index + 1) glasses").accessibilityAddTraits(index < count ? .isSelected : [])
            }
        }
        .help(count == 1 ? "1 glass of water today" : "\(count) glasses of water today")
    }
}

/// Something new for the journal. It takes the keyboard as soon as it shows, so there is nothing to click first.
private struct JournalNote: View {
    let wellness: Wellness
    @ViewState private var logged: String?

    private func log() {
        Task {
            // The last words said come first.
            if wellness.talker.isOn { await wellness.talker.finish() }
            logged = Date.now.formatted(date: .omitted, time: .shortened)
            wellness.log()
            wellness.onLogged()
        }
    }

    var body: some View {
        let isEmpty = !wellness.draft.contains { !$0.isWhitespace }
        Group {
            if wellness.talker.isOn { SpokenBox(text: wellness.draft) } else {
                JournalBox(text: Binding { wellness.draft } set: { wellness.draft = $0 }, hint: logged.map { "Logged at \($0). Anything else?" } ?? "How was your day? Type or talk.") { if isEmpty { wellness.onLogged() } else { log() } }
            }
        }
            .overlay(alignment: .bottomTrailing) {
                // Only when there is something to log.
                if !isEmpty { TinyButton(title: "Log", isStrong: true, action: log).padding(6).help("Put it in your journal (Return). Shift-Return makes a new line.") }
            }
        // The keyboard goes back to the box, so Return logs what was said.
        .onChange(of: wellness.talker.isOn) { _, isOn in
            guard !isOn else { return }
            Task { try? await Task.sleep(for: .milliseconds(150)); wellness.onJournal() }
        }
        .onDisappear { wellness.talker.stop() }
        .task {
            wellness.logOldDrafts()
            // A short wait, so passing over this tab does not take the keyboard.
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { wellness.onJournal() }
        }
    }
}

/// Grows when pointed at, and hops when picked.
private struct Lively: ViewModifier {
    let isPicked: Bool
    @ViewState private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var isStill
    func body(content: Content) -> some View {
        content.scaleEffect(isStill ? 1 : isPicked ? 1.12 : isHovered ? 1.25 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.6), value: isHovered).animation(.spring(duration: 0.4, bounce: 0.7), value: isPicked)
            .onPointer { isHovered = $0 }
    }
}

private struct TinyButton: View {
    let title: String
    var isStrong = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(isStrong ? .black : .white).padding(.horizontal, 8).frame(height: 18)
                .background(.white.opacity(isStrong ? 0.95 : 0.14), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

/// Starts and stops writing down what is said.
private struct TalkButton: View {
    let talker: Talker, action: () -> Void

    var body: some View {
        let isOn = talker.isOn
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: isOn ? "stop.fill" : "mic.fill").font(.system(size: 9))
                Text(isOn ? "Stop" : "Talk").font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(.white).padding(.horizontal, 8).frame(height: 18).background(isOn ? .red : .white.opacity(0.14), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).fixedSize().accessibilityLabel(isOn ? "Stop listening" : "Talk to your journal")
    }
}

/// What is being said. It stays at the newest words.
private struct SpokenBox: View {
    let text: String

    var body: some View {
        ScrollView {
            Text(text.isEmpty ? "Say something" : text).font(.system(size: 13)).foregroundStyle(text.isEmpty ? .secondary : .primary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 5)
        }
        .defaultScrollAnchor(.bottom).scrollIndicators(.never)
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.red.opacity(0.14), in: .rect(cornerRadius: 9, style: .continuous))
    }
}

private struct JournalBox: View {
    @Binding var text: String
    let hint: String
    /// Without it, Return makes a new line as usual.
    var onReturn: (() -> Void)?

    var body: some View {
        TextEditor(text: $text)
            .font(.system(size: 13)).scrollContentBackground(.hidden).scrollIndicators(.never).accessibilityLabel("Journal")
            .onKeyPress(keys: [.return], phases: .down) { press in
                guard let onReturn, !press.modifiers.contains(.shift) else { return .ignored }
                onReturn()
                return .handled
            }
            .overlay(alignment: .topLeading) {
                if text.isEmpty { Text(hint).font(.system(size: 13)).foregroundStyle(.secondary).padding(.leading, 5).allowsHitTesting(false) }
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(0.08), in: .rect(cornerRadius: 9, style: .continuous))
    }
}

/// One entry, with a way to delete it while it is pointed at.
private struct EntryRow: View {
    let entry: Journal.Entry, delete: () -> Void
    @ViewState private var isHovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                if let time = entry.time { Text(time).font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(.orange) }
                Text(entry.text).font(.system(size: 13, design: .serif)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            DeleteButton(isShown: isHovered, action: delete).fixedSize()
        }
        .contentShape(.rect)
        .onPointer { isHovered = $0 }
    }
}

/// The journal by day. It is only kept on this Mac.
private struct JournalView: View {
    let wellness: Wellness
    @ViewState private var isEditing = false
    private var day: String { wellness.picked ?? wellness.kept.first ?? DayLog.key(.now) }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(wellness.kept, id: \.self) { key in SideButton(title: name(key), isOn: day == key) { wellness.picked = key; isEditing = false } }
                    }
                }
                SideButton(title: "Back", symbol: "chevron.left", isOn: false) { wellness.page = .today }
            }
            .frame(width: 118)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(DayLog.date(day) ?? .now, format: .dateTime.weekday(.wide).month(.wide).day().year()).font(.system(size: 14, weight: .semibold, design: .serif))
                    Spacer(minLength: 0)
                    if !wellness.kept.isEmpty { TinyButton(title: isEditing ? "Done" : "Edit") { wellness.picked = day; isEditing.toggle() } }
                }
                if let log = wellness.days[day], log.mood != nil || log.water > 0 {
                    HStack(spacing: 12) {
                        if let mood = log.mood, WellnessView.moods.indices.contains(mood) { Text("\(WellnessView.moods[mood].0) \(WellnessView.moods[mood].1)") }
                        if log.water > 0 { Label("\(log.water) \(log.water == 1 ? "glass" : "glasses")", systemImage: "drop.fill").foregroundStyle(.cyan) }
                    }
                    .font(.system(size: 12, weight: .medium))
                }
                if isEditing {
                    // Another box for each day, so undo cannot bring the words of one day into another.
                    JournalBox(text: Binding { wellness.days[day]?.journal ?? "" } set: { wellness.write($0, on: day) }, hint: "").id(day)
                } else { page.id(day) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder private var page: some View {
        let entries = Journal.entries(wellness.days[day]?.journal ?? "")
        if entries.isEmpty { Text("Nothing written.").font(.system(size: 12)).foregroundStyle(.secondary) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in EntryRow(entry: entry) { wellness.delete(entry, at: index, on: day) } }
            }
        }
        .scrollIndicators(.never)
    }

    private func name(_ key: String) -> String {
        guard let date = DayLog.date(key) else { return key }
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        let isThisYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
        return date.formatted(isThisYear ? .dateTime.weekday().day().month() : .dateTime.day().month().year())
    }
}
