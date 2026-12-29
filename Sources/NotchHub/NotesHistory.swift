import NotchCore
import SwiftUI

/// Everything in the notes project, read fresh each time it is shown.
struct NoteHistory: Sendable {
    var sent: [SentNote] = []
    var todo: [ListLine] = [], reminders: [ListLine] = [], ideas: [ListLine] = []

    /// Nil when the project is missing or macOS does not allow reading it.
    init?(project: URL) {
        let files = FileManager.default
        guard (try? files.contentsOfDirectory(atPath: project.appending(path: "inbox").path)) != nil else { return nil }
        for (folder, isSorted) in [("inbox", false), ("archive", true)] {
            let found = (try? files.contentsOfDirectory(at: project.appending(path: folder), includingPropertiesForKeys: nil)) ?? []
            // The names start with the date, so this keeps the newest.
            for file in found.filter({ $0.pathExtension == "md" }).sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).prefix(300) {
                if let text = try? String(contentsOf: file, encoding: .utf8), let note = SentNote(file: file, contents: text, isSorted: isSorted) { sent.append(note) }
            }
        }
        sent.sort { $0.id > $1.id }
        func lines(_ name: String) -> [ListLine] { ListLine.all(in: (try? String(contentsOf: project.appending(path: name), encoding: .utf8)) ?? "") }
        todo = lines("todo.md"); reminders = lines("reminders.md"); ideas = lines("ideas.md")
    }
}

struct NotesHistoryView: View {
    enum Page: String, CaseIterable { case sent = "Sent", todo = "To do", reminders = "Reminders", ideas = "Ideas", meetings = "Meetings"
        var file: String { switch self { case .todo: "todo.md"; case .reminders: "reminders.md"; default: "ideas.md" } }
    }
    let notes: Notes
    let back: () -> Void
    @ViewState private var history: NoteHistory?
    @ViewState private var isLoaded = false
    @ViewState private var opened: SentNote?
    @ViewState private var message = ""

    private var page: Page { notes.historyPage }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Page.allCases, id: \.self) { item in
                    SideButton(title: item.rawValue, count: count(item), isOn: page == item) { notes.historyPage = item; opened = nil }
                }
                Spacer(minLength: 0)
                Text(message).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 8)
                SideButton(title: "Write a note", symbol: "square.and.pencil", isOn: false, action: back)
            }
            .frame(width: 118)
            Group {
                if page == .meetings { MeetingsView(notes: notes) }
                else if let opened { NoteDetail(note: opened) { self.opened = nil } save: { save(opened, $0) } delete: { delete { try $0.delete(opened) } }.id(opened.id) }
                else if let history { list(history) }
                else if isLoaded { hint("Cannot open the notes folder") }
                else { Color.clear }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(0.08), in: .rect(cornerRadius: 9, style: .continuous))
        }
        .task {
            await notes.recorder.read()
            history = await notes.history()
            isLoaded = true
        }
    }

    private func delete(_ work: @escaping @Sendable (Outbox) throws -> Void) { change("Deleted", work) { opened = nil } }

    private func save(_ note: SentNote, _ text: String) {
        change("Saved", { try $0.change(note, to: text) }) {
            if opened?.id == note.id { opened = history?.sent.first { $0.id == note.id } }
        }
    }

    private func change(_ done: String, _ work: @escaping @Sendable (Outbox) throws -> Void, then: @escaping () -> Void) {
        message = "Saving…"
        Task {
            let isDone = await notes.change(work)
            history = await notes.history()
            then()
            guard isDone else { message = "That did not work"; return }
            message = await notes.pushChange() ? done : "\(done), not online"
        }
    }

    private func count(_ page: Page) -> Int {
        if page == .meetings { return notes.recorder.meetings.count }
        guard let history else { return 0 }
        switch page {
        case .sent: return history.sent.count
        case .todo: return history.todo.count { $0.kind == .open }
        case .reminders: return history.reminders.count { $0.kind == .open }
        case .ideas: return history.ideas.count { $0.kind != .heading }
        case .meetings: return 0
        }
    }

    @ViewBuilder private func list(_ history: NoteHistory) -> some View {
        switch page {
        case .sent:
            if history.sent.isEmpty { hint("Notes you send to Claude show up here") } else {
                let days = Dictionary(grouping: history.sent) { Calendar.current.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }
                scroll {
                    ForEach(days, id: \.key) { day, sent in
                        heading(dayName(day))
                        ForEach(sent) { note in SentRow(note: note) { opened = note } delete: { delete { try $0.delete(note) } } }
                    }
                }
            }
        case .todo: lines(history.todo, "No to-dos yet. Claude sorts new notes once a day.")
        case .reminders: lines(history.reminders, "No reminders yet. Claude sorts new notes once a day.")
        case .ideas: lines(history.ideas, "No ideas yet. Claude sorts new notes once a day.")
        case .meetings: EmptyView()
        }
    }

    @ViewBuilder private func lines(_ lines: [ListLine], _ empty: String) -> some View {
        if !lines.contains(where: { $0.kind != .heading }) { hint(empty) } else {
            scroll {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    if line.kind == .heading { heading(line.text) } else {
                        LineRow(line: line) { let list = page.file; change(line.kind == .open ? "Ticked off" : "Open again", { try $0.toggle(line, in: list) }) {} } delete: { let list = page.file; delete { try $0.delete(line, from: list) } }
                    }
                }
            }
        }
    }

    private func scroll(@ViewBuilder _ rows: () -> some View) -> some View {
        ScrollView(showsIndicators: false) { LazyVStack(alignment: .leading, spacing: 1) { rows() }.padding(.vertical, 6) }
    }
    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 4)
    }
    private func hint(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(20)
    }
    private func dayName(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        let isThisYear = Calendar.current.isDate(day, equalTo: .now, toGranularity: .year)
        return day.formatted(isThisYear ? .dateTime.weekday(.wide).day().month() : .dateTime.day().month().year())
    }
}

struct SideButton: View {
    let title: String
    var symbol: String?
    var count = 0
    let isOn: Bool, action: () -> Void
    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
                Text(title).font(.system(size: 12, weight: isOn ? .semibold : .regular))
                Spacer(minLength: 0)
                if count > 0 { Text("\(count)").font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 8).frame(height: 23)
            .background(.white.opacity(isOn ? 0.14 : isHovered ? 0.07 : 0), in: .rect(cornerRadius: 7, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onPointer { isHovered = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct SentRow: View {
    let note: SentNote, open: () -> Void, delete: () -> Void
    @ViewState private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 7) {
                Text(note.date, format: .dateTime.hour().minute()).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                Text(note.text.isEmpty ? "Drawing" : note.text.replacing("\n", with: "  ")).font(.system(size: 12)).lineLimit(1)
                Spacer(minLength: 0)
                if note.picture != nil { Image(systemName: "scribble").font(.system(size: 10)).foregroundStyle(.secondary).accessibilityLabel("Has a drawing") }
                Text(note.isSorted ? "Sorted" : "New").opacity(isHovered ? 0 : 1).font(.system(size: 10)).foregroundStyle(note.isSorted ? Color.secondary : .yellow)
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(.white.opacity(isHovered ? 0.08 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) { DeleteButton(isShown: isHovered, action: delete).padding(.trailing, 6) }
        .onPointer { isHovered = $0 }
    }
}

/// One sent note. Its words can be changed; the drawing stays as it was sent.
struct NoteDetail: View {
    let note: SentNote, back: () -> Void, save: (String) -> Void, delete: () -> Void
    @ViewState private var text: String
    @ViewState private var saved: String
    @ViewState private var isDeleted = false
    @ViewState private var picture: NSImage?

    init(note: SentNote, back: @escaping () -> Void, save: @escaping (String) -> Void, delete: @escaping () -> Void) {
        self.note = note; self.back = back; self.save = save; self.delete = delete
        _text = ViewState(initialValue: note.text); _saved = ViewState(initialValue: note.text)
    }

    /// An empty note without a drawing is for the trash button.
    private var canSave: Bool { !isDeleted && text != saved && (note.picture != nil || !text.allSatisfy(\.isWhitespace)) }
    private func keep() { if canSave { saved = text; save(text) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                IconButton("chevron.left", "Back", size: 11) { keep(); back() }
                Text(note.date, format: .dateTime.weekday().day().month().hour().minute()).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                if canSave {
                    Button(action: keep) { Text("Save").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 9).frame(height: 20).background(.white.opacity(0.2), in: .capsule).contentShape(.capsule) }.buttonStyle(.plain)
                }
                if !text.isEmpty {
                    IconButton("doc.on.doc", "Copy", size: 11) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
                }
                DeleteButton(isShown: true) { isDeleted = true; delete() }
            }
            .frame(height: 24)
            HStack(alignment: .top, spacing: 10) {
                TextEditor(text: $text).font(.system(size: 13)).scrollContentBackground(.hidden).accessibilityLabel("Sent note")
                    .overlay(alignment: .topLeading) { if text.isEmpty { Text("Add words").font(.system(size: 13)).foregroundStyle(.secondary).padding(.leading, 5).allowsHitTesting(false) } }
                if let picture {
                    Image(nsImage: picture).resizable().scaledToFit().clipShape(.rect(cornerRadius: 6)).frame(maxWidth: 190, maxHeight: .infinity, alignment: .top)
                        .accessibilityLabel("Drawing")
                }
            }
            .padding(.horizontal, 6)
        }
        .padding(6)
        // Escape or a click elsewhere closes the panel; the words are kept then too.
        .onDisappear(perform: keep)
        .task { if let file = note.picture { picture = NSImage(contentsOf: file) } }
    }
}

private struct LineRow: View {
    let line: ListLine, toggle: () -> Void, delete: () -> Void
    @ViewState private var isHovered = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            if line.kind == .plain { Image(systemName: "lightbulb").font(.system(size: 10)).foregroundStyle(.secondary).accessibilityLabel("Idea") }
            else { TickButton(line: line, action: toggle) }
            Text(line.due?.text ?? line.text).font(.system(size: 12)).strikethrough(line.kind == .done).foregroundStyle(line.kind == .done ? .secondary : .primary)
            Spacer(minLength: 24)
            if let due = line.due { DueText(due: due, isDone: line.kind == .done).opacity(isHovered ? 0 : 1) }
        }
        .padding(.horizontal, 10).padding(.vertical, 3)
        .background(.white.opacity(isHovered ? 0.08 : 0))
        .overlay(alignment: .trailing) { DeleteButton(isShown: isHovered, action: delete).padding(.trailing, 6) }
        .onPointer { isHovered = $0 }
    }
}

/// Asks once more in place. Moving the pointer away takes the question back.
struct DeleteButton: View {
    let isShown: Bool, action: () -> Void
    @ViewState private var isAsking = false

    var body: some View {
        Button { if isAsking { isAsking = false; action() } else { isAsking = true } } label: {
            Group {
                if isAsking { Text("Delete?").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 7).frame(height: 18).background(.red, in: .capsule) }
                else { Image(systemName: "trash").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).frame(width: 24, height: 18) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(isShown ? 1 : 0)
        .onPointer { if !$0 { isAsking = false } }
        .accessibilityLabel(isAsking ? "Delete for sure" : "Delete")
    }
}

struct TickButton: View {
    let line: ListLine, action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: line.kind == .done ? "checkmark.circle.fill" : "circle").font(.system(size: 13)).foregroundStyle(line.kind == .done ? .green : .secondary)
                .frame(width: 20, height: 20).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(line.kind == .done ? "Open again" : "Tick off"): \(line.due?.text ?? line.text)")
    }
}

struct DueText: View {
    let due: (date: Date, hasTime: Bool, text: String), isDone: Bool

    var body: some View {
        let calendar = Calendar.current, time = due.hasTime ? " " + due.date.formatted(date: .omitted, time: .shortened) : ""
        let day = calendar.isDateInToday(due.date) ? "Today" : calendar.isDateInTomorrow(due.date) ? "Tomorrow" : due.date.formatted(.dateTime.day().month())
        let isLate = !isDone && due.date < (due.hasTime ? .now : calendar.startOfDay(for: .now))
        Text(day + time).font(.system(size: 10).monospacedDigit()).foregroundStyle(isLate ? .red : .secondary).lineLimit(1).fixedSize()
    }
}
