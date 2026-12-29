import NotchCore
import SwiftUI

/// One page to write and draw on. It stays on this Mac until you send it to Claude.
@MainActor
@Observable
final class Notes {
    struct Stroke: Codable, Equatable { var color: Int; var points: [CGPoint] }
    static let colors: [Color] = [.white, .yellow, .red, .blue, .green]

    var text = "" { didSet { if text != oldValue { saveSoon() } } }
    private(set) var strokes: [Stroke] = [] { didSet { saveSoon() } }
    var color = 0
    /// A screenshot to draw on, and how large it is shown, which is what the strokes are measured in.
    private(set) var shot: NSImage?
    @ObservationIgnored var shotSize = CGSize.zero
    let talker = Talker()
    let recorder: Recorder
    var showsHistory = false
    var historyPage = NotesHistoryView.Page.sent
    /// Reminders for today and late ones. One ticked here stays, struck through, until the panel opens again.
    var due: [ListLine] = []
    enum Delivery { case idle, sending, sent, savedOnly, noProject, failed }
    var delivery = Delivery.idle
    /// Earlier drawings, so that clearing can be undone too. Kept until the app quits.
    private var earlier: [[Stroke]] = []
    @ObservationIgnored private let folder: URL?
    @ObservationIgnored private let outbox: Outbox
    @ObservationIgnored private var saving: DispatchWorkItem?
    @ObservationIgnored private var isLoading = false
    /// A drawing that cannot be read is left alone, not written over.
    @ObservationIgnored private var canSaveDrawing = true

    init(folder: URL? = .applicationSupportDirectory.appending(path: "Notch Hub/notes"), outbox: Outbox = Outbox()) {
        self.folder = folder
        self.outbox = outbox
        recorder = Recorder(home: folder?.deletingLastPathComponent().appending(path: "meetings"))
        guard let folder else { return }
        isLoading = true
        text = (try? String(contentsOf: folder.appending(path: "note.txt"), encoding: .utf8)) ?? ""
        if let data = try? Data(contentsOf: folder.appending(path: "drawing.json")) {
            if let saved = try? JSONDecoder().decode([Stroke].self, from: data) { strokes = saved } else { canSaveDrawing = false; NSLog("Cannot read the drawing") }
        }
        shot = NSImage(contentsOf: folder.appending(path: "shot.png"))
        isLoading = false
    }

    var canUndo: Bool { !earlier.isEmpty }

    func begin(at point: CGPoint) { remember(); strokes.append(Stroke(color: color, points: [point])) }
    func extend(to point: CGPoint) {
        guard let last = strokes.last?.points.last, hypot(point.x - last.x, point.y - last.y) >= 1 else { return }
        strokes[strokes.count - 1].points.append(point)
    }
    func undo() { if let old = earlier.popLast() { strokes = old } }
    func clearDrawing() { if !strokes.isEmpty { remember(); strokes = [] } }

    var canSend: Bool { delivery != .sending && !talker.isOn && !(strokes.isEmpty && shot == nil && text.allSatisfy(\.isWhitespace)) }

    /// What is drawn on the page, with the screenshot below it.
    var picture: Data? { shot.map { Self.picture(of: strokes, on: $0, size: shotSize) } ?? (strokes.isEmpty ? nil : Self.picture(of: strokes)) }

    /// Clears the page only once the note is safely in the notes project, and only what was sent.
    func send() async {
        guard canSend else { return }
        delivery = .sending
        let sentText = text, sentStrokes = strokes, sentShot = shot, outbox = outbox
        let picture = sentShot.map { Self.picture(of: sentStrokes, on: $0, size: shotSize) } ?? (sentStrokes.isEmpty ? nil : Self.picture(of: sentStrokes))
        guard sentStrokes.isEmpty && sentShot == nil || picture != nil else { delivery = .failed; return }
        do {
            try await Task.detached { try outbox.write(text: sentText, picture: picture) }.value
        } catch {
            if case Outbox.Problem.noProject = error { delivery = .noProject } else { delivery = .failed }
            return
        }
        if text == sentText { text = "" }
        if shot === sentShot { takeOffShot() }
        if strokes == sentStrokes { clearDrawing() }
        save()
        delivery = await Task.detached { outbox.push() }.value ? .sent : .savedOnly
    }

    /// Puts the text of a meeting in the notes project, like a note. The sound stays on this Mac. Returns what to tell the user.
    func send(_ meeting: Recording) async -> String {
        let outbox = outbox, text = meeting.text
        do { try await Task.detached { try outbox.write(text: text, picture: nil) }.value } catch {
            if case Outbox.Problem.noProject = error { return "No notes folder" }
            return "Not sent"
        }
        await recorder.markSent(meeting)
        return await Task.detached { outbox.push() }.value ? "Sent" : "Saved, not online"
    }

    /// Keeps a copy of the picture, so it stays when the file is moved or deleted. A drawing on the page makes room; undo brings it back.
    func attach(_ file: URL) -> Bool {
        guard let picture = NSImage(contentsOf: file), let bits = picture.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
        shot = NSImage(cgImage: bits, size: NSSize(width: bits.width, height: bits.height))
        clearDrawing()
        delivery = .idle
        color = 2
        if let folder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? NSBitmapImageRep(cgImage: bits).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "shot.png"), options: .atomic)
        }
        return true
    }

    func takeOffShot() {
        guard shot != nil else { return }
        shot = nil
        clearDrawing()
        if let folder { try? FileManager.default.removeItem(at: folder.appending(path: "shot.png")) }
    }

    /// Adds what is said to the end of the note.
    func talk() {
        if talker.isOn { return talker.stop() }
        let before = text.isEmpty || text.last?.isWhitespace == true ? text : text + "\n"
        talker.start { [weak self] in self?.text = before + $0 }
    }

    func history() async -> NoteHistory? {
        let project = outbox.project
        return await Task.detached { NoteHistory(project: project) }.value
    }

    func readDue() async {
        let file = outbox.project.appending(path: "reminders.md")
        due = await Task.detached { ListLine.due(in: (try? String(contentsOf: file, encoding: .utf8)) ?? "", at: .now) }.value
    }

    func toggleDue(_ index: Int) async {
        guard due.indices.contains(index) else { return }
        let line = due[index]
        due[index] = line.toggled
        if await change({ try $0.toggle(line, in: "reminders.md") }) { _ = await pushChange() } else { await readDue() }
    }

    /// False when something could not be changed.
    func change(_ work: @escaping @Sendable (Outbox) throws -> Void) async -> Bool {
        let outbox = outbox
        return await Task.detached {
            do { try work(outbox); return true } catch { NSLog("Cannot change the notes: \(error)"); return false }
        }.value
    }
    func pushChange() async -> Bool {
        let outbox = outbox
        return await Task.detached { outbox.pushChange() }.value
    }

    /// The drawing on a dark page, since the first color is white.
    static func picture(of strokes: [Stroke]) -> Data? {
        let points = strokes.flatMap(\.points)
        guard let x = points.map(\.x).min(), let y = points.map(\.y).min(), let right = points.map(\.x).max(), let bottom = points.map(\.y).max() else { return nil }
        let moved = strokes.map { Stroke(color: $0.color, points: $0.points.map { CGPoint(x: $0.x - x + 16, y: $0.y - y + 16) }) }
        let renderer = ImageRenderer(content: DrawingView(strokes: moved).frame(width: right - x + 32, height: bottom - y + 32).background(Color(white: 0.1)))
        renderer.scale = 2
        return renderer.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    /// The screenshot with the drawing on it, at most 1600 points on the long side: sharp enough to read, and quick to send.
    static func picture(of strokes: [Stroke], on shot: NSImage, size: CGSize) -> Data? {
        let size = size.width > 0 ? size : shot.size
        let renderer = ImageRenderer(content: Image(nsImage: shot).resizable().frame(width: size.width, height: size.height).overlay { DrawingView(strokes: strokes) })
        renderer.scale = min(shot.size.width, 1600 * shot.size.width / max(shot.size.width, shot.size.height)) / size.width
        return renderer.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    private func remember() {
        earlier.append(strokes)
        if earlier.count > 100 { earlier.removeFirst() }
    }

    private func saveSoon() {
        guard folder != nil, !isLoading else { return }
        saving?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.save() } }
        saving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// Writes only when something changed since the last time.
    func save() {
        guard let folder, let work = saving else { return }
        work.cancel()
        saving = nil
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try Data(text.utf8).write(to: folder.appending(path: "note.txt"), options: .atomic)
            if canSaveDrawing { try JSONEncoder().encode(strokes).write(to: folder.appending(path: "drawing.json"), options: .atomic) }
        } catch { NSLog("Cannot save the notes: \(error)") }
    }
}

struct NotesView: View {
    @Bindable var notes: Notes
    @ViewState private var isDrawing = false

    var body: some View {
        if notes.showsHistory { NotesHistoryView(notes: notes) { notes.showsHistory = false } } else { page }
    }

    private var page: some View {
        GeometryReader { area in page(area.size) }
    }

    private func page(_ area: CGSize) -> some View {
        HStack(spacing: 10) {
            VStack(spacing: 0) {
                TextEditor(text: $notes.text)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding([.horizontal, .top], 8)
                    .overlay(alignment: .topLeading) {
                        if notes.text.isEmpty { Text(notes.talker.isOn ? "Say something" : "Write here").font(.system(size: 13)).foregroundStyle(.secondary).padding(.leading, 13).padding(.top, 8).allowsHitTesting(false) }
                    }
                    .disabled(notes.talker.isOn)
                    .accessibilityLabel("Note")
                // A line of its own, since the buttons leave no room beside them.
                if !message.isEmpty {
                    Text(message).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 13).padding(.bottom, 5)
                }
                HStack(spacing: 6) {
                    if notes.shot == nil { NoteButton(symbol: "clock.arrow.circlepath", title: "History") { notes.showsHistory = true } }
                    NoteButton(symbol: notes.talker.isOn ? "stop.fill" : "mic.fill", title: notes.talker.isOn ? "Stop" : nil, label: notes.talker.isOn ? "Stop listening" : "Talk", color: notes.talker.isOn ? .red : .white.opacity(0.14)) { notes.talk() }
                    Spacer(minLength: 0)
                    NoteButton(symbol: "claude", title: notes.shot == nil ? "Send to Claude" : "Send", label: "Send to Claude") { Task { await notes.send() } }
                    .disabled(!notes.canSend)
                    .opacity(notes.canSend ? 1 : 0.4)
                }
                .padding([.horizontal, .bottom], 6)
            }
            .background(.white.opacity(0.08), in: .rect(cornerRadius: 9, style: .continuous))
            Group {
                if let shot = notes.shot {
                    // As large as fits beside a narrow note. The strokes are measured in this size.
                    let scale = min((area.width - 200) / shot.size.width, area.height / shot.size.height), size = CGSize(width: shot.size.width * scale, height: shot.size.height * scale)
                    Image(nsImage: shot).resizable().frame(width: size.width, height: size.height).overlay { DrawingView(strokes: notes.strokes) }
                        .onAppear { notes.shotSize = size }.onChange(of: size) { notes.shotSize = size }
                } else {
                    DrawingView(strokes: notes.strokes).background(.white.opacity(0.08))
                        .overlay { if notes.strokes.isEmpty { Text("Draw here").font(.system(size: 13)).foregroundStyle(.secondary).allowsHitTesting(false) } }
                }
            }
            .clipShape(.rect(cornerRadius: 9, style: .continuous))
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { if isDrawing { notes.extend(to: $0.location) } else { isDrawing = true; notes.begin(at: $0.location) } }
                .onEnded { _ in isDrawing = false })
            .accessibilityElement()
            .accessibilityLabel(notes.shot == nil ? "Drawing" : "Screenshot")
            .overlay(alignment: .topTrailing) {
                if notes.shot != nil { IconButton("xmark.circle.fill", "Take the screenshot off", size: 13) { notes.takeOffShot() }.shadow(radius: 3) }
            }
            VStack(spacing: 3) {
                ForEach(Notes.colors.indices, id: \.self) { index in
                    Button { notes.color = index } label: {
                        Circle().fill(Notes.colors[index]).frame(width: 12, height: 12).padding(3)
                            .overlay { Circle().stroke(.white, lineWidth: notes.color == index ? 1.5 : 0) }
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(["White", "Yellow", "Red", "Blue", "Green"][index])
                }
                Spacer(minLength: 0)
                IconButton("arrow.uturn.backward", "Undo", size: 11, isOn: notes.canUndo) { notes.undo() }.frame(height: 22)
                IconButton("trash", "Clear drawing", size: 11, isOn: !notes.strokes.isEmpty) { notes.clearDrawing() }.frame(height: 22)
            }
        }
    }

    private var message: String {
        if let message = notes.talker.message { return message }
        return switch notes.delivery {
        case .idle: ""
        case .sending: "Sending…"
        case .sent: "Sent to Claude"
        case .savedOnly: "Saved here, not online yet"
        case .noProject: "No notes folder"
        case .failed: "Not sent"
        }
    }
}

struct NoteButton: View {
    let symbol: String, title: String?
    var label: String?
    var color = Color.white.opacity(0.14)
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) { Symbol(name: symbol, size: 10); if let title { Text(title).font(.system(size: 11, weight: .semibold)) } }
                .frame(height: 14).padding(.horizontal, 8).padding(.vertical, 4).background(color, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(label ?? title ?? "")
    }
}

private struct DrawingView: View {
    let strokes: [Notes.Stroke]

    var body: some View {
        Canvas { canvas, _ in
            for stroke in strokes { canvas.stroke(Self.path(stroke.points), with: .color(Notes.colors[min(max(0, stroke.color), Notes.colors.count - 1)]), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)) }
        }
    }

    /// Curves through the middle of each step, which hides the corners of a quick line.
    private static func path(_ points: [CGPoint]) -> Path {
        Path { path in
            guard let first = points.first else { return }
            path.move(to: first)
            if points.count == 1 { path.addLine(to: CGPoint(x: first.x + 0.1, y: first.y)) }
            for (from, to) in zip(points.dropFirst(), points.dropFirst(2)) { path.addQuadCurve(to: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2), control: from) }
            if points.count > 1 { path.addLine(to: points[points.count - 1]) }
        }
    }
}
