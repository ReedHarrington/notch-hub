import NotchCore
import SwiftUI

/// The recording that is going on, or the list of earlier ones.
struct MeetingsView: View {
    let notes: Notes
    @ViewState private var opened: Recording?
    @ViewState private var message = ""
    private var recorder: Recorder { notes.recorder }

    var body: some View {
        Group {
            if recorder.isOn { live }
            else if let opened { detail(opened) }
            else { list }
        }
        .task { await recorder.read() }
        .onChange(of: recorder.state) { old, new in
            // The finished recording opens, ready to send.
            if old == .saving, new == .off { message = ""; opened = recorder.meetings.first }
        }
    }

    private var live: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Circle().fill(.red).frame(width: 8, height: 8)
                Text(recorder.state == .starting ? "Starting…" : recorder.state == .saving ? "Saving…" : "Recording").font(.system(size: 12, weight: .semibold))
                if let started = recorder.started, recorder.state == .on { Text(started, style: .timer).font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
                heard("mic.fill", recorder.hearsMe, "Microphone")
                heard("speaker.wave.2.fill", recorder.hearsOthers, "Mac sound")
                Button { Task { await recorder.stop() } } label: {
                    Text("Stop").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 11).frame(height: 22).background(.red, in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(.plain).disabled(recorder.state != .on).accessibilityLabel("Stop recording")
            }
            ScrollView(showsIndicators: false) {
                Text(words.isEmpty ? "Start talking. The words show up here." : words).font(.system(size: 12)).foregroundStyle(words.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.bottom)
        }
        .padding(10)
    }

    private var words: String { [recorder.transcript.text, recorder.current].filter { !$0.isEmpty }.joined(separator: "\n\n") }

    /// Lit once there was any sound, so it is easy to see that both sides are heard.
    private func heard(_ symbol: String, _ isHeard: Bool, _ name: String) -> some View {
        Image(systemName: symbol).font(.system(size: 10)).foregroundStyle(isHeard ? .green : .secondary).help(isHeard ? "\(name) is heard" : "Nothing from the \(name.lowercased()) yet")
            .accessibilityLabel(isHeard ? "\(name) is heard" : "\(name) is quiet")
    }

    private var list: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { recorder.start() } label: {
                    HStack(spacing: 5) { Circle().fill(.red).frame(width: 8, height: 8); Text("Record a meeting").font(.system(size: 11, weight: .semibold)) }
                        .padding(.horizontal, 10).frame(height: 24).background(.white.opacity(0.14), in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(.plain)
                Text(problem).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(8)
            if recorder.meetings.isEmpty {
                Text("Records you and the people in a call, and writes it down.\nIt stays on this Mac until you send it.").font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 1) { ForEach(recorder.meetings) { meeting in MeetingRow(meeting: meeting) { message = ""; opened = meeting } delete: { delete(meeting) } } }
                }
            }
        }
    }

    private var problem: String {
        switch recorder.state {
        case .noMicrophone: "Allow the microphone in System Settings"
        case .noLanguage: "Your language is not known"
        case .failed: "Cannot record"
        default: message
        }
    }

    private func detail(_ meeting: Recording) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                IconButton("chevron.left", "Back", size: 11) { opened = nil }
                Text(meeting.date, format: .dateTime.weekday().day().month().hour().minute()).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                Text(message).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                IconButton("folder", "Show the recording in Finder", size: 11) { NSWorkspace.shared.activateFileViewerSelecting([meeting.folder]) }
                IconButton("doc.on.doc", "Copy", size: 11) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(meeting.text, forType: .string) }
                DeleteButton(isShown: true) { delete(meeting) }
                NoteButton(symbol: "claude", title: meeting.isSent ? "Send again" : "Send to Claude") { send(meeting) }
            }
            .frame(height: 24)
            ScrollView(showsIndicators: false) {
                Text(meeting.words).font(.system(size: 12)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
            }
        }
        .padding(6)
    }

    private func send(_ meeting: Recording) {
        guard message != "Sending…" else { return }
        message = "Sending…"
        Task {
            message = await notes.send(meeting)
            if opened?.id == meeting.id { opened = recorder.meetings.first { $0.id == meeting.id } }
        }
    }

    private func delete(_ meeting: Recording) {
        Task {
            message = await recorder.delete(meeting) ? "Moved to the Trash" : "That did not work"
            opened = nil
        }
    }
}

private struct MeetingRow: View {
    let meeting: Recording, open: () -> Void, delete: () -> Void
    @ViewState private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 7) {
                Text(meeting.date, format: .dateTime.day().month().hour().minute()).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary).frame(width: 100, alignment: .leading)
                Text(meeting.words.replacing("\n", with: " ")).font(.system(size: 12)).lineLimit(1)
                Spacer(minLength: 0)
                if meeting.isSent { Text("Sent").font(.system(size: 10)).foregroundStyle(.secondary).opacity(isHovered ? 0 : 1) }
            }
            .padding(.horizontal, 10).padding(.vertical, 4).background(.white.opacity(isHovered ? 0.08 : 0)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) { DeleteButton(isShown: isHovered, action: delete).padding(.trailing, 6) }
        .onPointer { isHovered = $0 }
    }
}
