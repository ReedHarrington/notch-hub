import AVFoundation

/// Writes down what is said for the notes page. The sound is not kept and not sent anywhere.
@MainActor
@Observable
final class Talker {
    enum State { case off, starting, on, noMicrophone, noLanguage, failed }
    private(set) var state = State.off
    var isOn: Bool { state == .on || state == .starting }
    /// What to tell the user about it.
    var message: String? {
        switch state {
        case .off: nil
        case .starting: "Starting…"
        case .on: "Listening"
        case .noMicrophone: "Allow the microphone first"
        case .noLanguage: "Language not known"
        case .failed: "Cannot listen"
        }
    }
    @ObservationIgnored private var listener: Listener?
    @ObservationIgnored private var starting: Task<Void, Never>?

    /// Calls `onText` with everything said so far, again and again. `source` stands in for the microphone in checks.
    func start(_ source: SoundSource? = nil, onText: @escaping (String) -> Void) {
        guard !isOn else { return }
        state = .starting
        starting = Task {
            if source == nil { guard await AVCaptureDevice.requestAccess(for: .audio) else { state = .noMicrophone; return } }
            let listener = Listener(source ?? Microphone())
            var said = ""
            do {
                try await listener.start { words, _, _, isFinal in
                    onText((said + words).trimmingCharacters(in: .whitespaces))
                    if isFinal { said += words }
                }
            } catch {
                NSLog("Cannot listen: \(error)")
                state = Task.isCancelled ? .off : error is Listener.Problem ? .noLanguage : .failed
                return
            }
            if Task.isCancelled { await listener.stop(); state = .off } else { self.listener = listener; state = .on }
        }
    }

    /// The last words still arrive after this.
    func stop() { Task { await finish() } }

    func finish() async {
        if state == .starting { starting?.cancel() }
        guard let listener else { return }
        self.listener = nil
        await listener.stop()
        if state == .on { state = .off }
    }

    func started() async { await starting?.value }
}
