import AVFoundation
import CoreAudio
import Speech

/// Somewhere sound comes from. `take` is called on a thread of the source's own.
protocol SoundSource: AnyObject {
    func start(_ take: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws
    func stop()
}

/// The microphone macOS is set to use. Goes on with the new one when that changes, for example when headphones are connected.
final class Microphone: SoundSource, @unchecked Sendable {
    private var engine: AVAudioEngine?
    private var take: (@Sendable (AVAudioPCMBuffer) -> Void)?
    private var observer: NSObjectProtocol?

    func start(_ take: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        self.take = take
        try listen()
    }

    private func listen() throws {
        guard let take else { return }
        let engine = AVAudioEngine(), format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in take(buffer) }
        try engine.start()
        self.engine = engine
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in self?.again() }
    }

    /// Tries until a microphone is there again, or listening ends.
    private func again() {
        end()
        guard take != nil else { return }
        do { try listen() } catch { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in if self?.engine == nil { self?.again() } } }
    }

    private func end() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    func stop() { take = nil; end() }
}

/// Everything this Mac plays, such as the other people in a call. macOS asks the user once; when they say no, it is only silence.
final class MacSound: SoundSource, @unchecked Sendable {
    private struct Failure: Error { let step: String, status: OSStatus }
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown)
    private var reader: AudioDeviceIOProcID?
    private var take: (@Sendable (AVAudioPCMBuffer) -> Void)?
    private var onOutputChange: AudioObjectPropertyListenerBlock?
    private let queue = DispatchQueue(label: "Mac sound")
    private static let output = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    func start(_ take: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        self.take = take
        do { try listen() } catch { stop(); throw error }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.take != nil else { return }
            self.end()
            do { try self.listen() } catch { NSLog("Cannot go on with the Mac's sound: \(error)") }
        }
        onOutputChange = block
        var address = Self.output
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
    }

    private func listen() throws {
        guard let take else { return }
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try check("tap", AudioHardwareCreateProcessTap(description, &tap))
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var stream = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try check("format", AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &stream))
        guard let format = AVAudioFormat(streamDescription: &stream) else { throw Failure(step: "format", status: 0) }
        // Only the tap is in this device, no speakers, whose own microphone would come in as well.
        let parts: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Notch Hub", kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        try check("device", AudioHardwareCreateAggregateDevice(parts as CFDictionary, &device))
        try check("reader", AudioDeviceCreateIOProcIDWithBlock(&reader, device, queue) { _, input, _, _, _ in
            if let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input, deallocator: nil), buffer.frameLength > 0 { take(buffer) }
        })
        try check("start", AudioDeviceStart(device, reader))
    }

    private func check(_ step: String, _ status: OSStatus) throws { if status != noErr { throw Failure(step: step, status: status) } }

    private func end() {
        if let reader { AudioDeviceStop(device, reader); AudioDeviceDestroyIOProcID(device, reader) }
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        reader = nil
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    func stop() {
        take = nil
        if let onOutputChange {
            var address = Self.output
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, onOutputChange)
        }
        onOutputChange = nil
        end()
    }
}

/// Stands in for a real sound in checks. Everything is read at once.
final class FileSound: SoundSource {
    private let file: URL
    init(_ file: URL) { self.file = file }

    func start(_ take: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        let audio = try AVAudioFile(forReading: file)
        while audio.framePosition < audio.length, let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 4096) {
            try audio.read(into: buffer)
            take(buffer)
        }
    }
    func stop() {}
}

/// Brings sound into the form speech recognition wants, passes it on, and saves it when asked.
private final class SoundFeed: @unchecked Sendable {
    private let format: AVAudioFormat, onSound: AsyncStream<AnalyzerInput>.Continuation
    private var file: AVAudioFile?, converter: AVAudioConverter?
    private var seconds = 0.0, isDone = false, isHeard = false
    /// With a start, a pause in the sound is filled with silence, so that places in the recording match the clock.
    private let started: SuspendingClock.Instant?
    private let onHeard: @Sendable () -> Void
    private let lock = NSLock()

    init(format: AVAudioFormat, onSound: AsyncStream<AnalyzerInput>.Continuation, file: URL?, started: SuspendingClock.Instant?, onHeard: @escaping @Sendable () -> Void) throws {
        self.format = format; self.onSound = onSound; self.started = started; self.onHeard = onHeard
        if let file {
            self.file = try AVAudioFile(forWriting: file, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: format.channelCount],
                                        commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        }
    }

    func take(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard !isDone, let sound = convert(buffer) else { return }
            if let started {
                let passed = started.duration(to: .now) / .seconds(1), length = Double(sound.frameLength) / format.sampleRate
                while passed - length - seconds > 1, let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(min(passed - length - seconds, 10) * format.sampleRate)) {
                    silence.frameLength = silence.frameCapacity
                    for part in UnsafeMutableAudioBufferListPointer(silence.mutableAudioBufferList) { if let data = part.mData { memset(data, 0, Int(part.mDataByteSize)) } }
                    pass(silence)
                }
            }
            if !isHeard, Self.hasSound(sound) { isHeard = true; onHeard() }
            pass(sound)
        }
    }

    /// Closes the file. Nothing is taken after this.
    func finish() { lock.withLock { isDone = true; file = nil; onSound.finish() } }

    private func pass(_ sound: AVAudioPCMBuffer) {
        seconds += Double(sound.frameLength) / format.sampleRate
        if let file { do { try file.write(from: sound) } catch { NSLog("Cannot save the sound: \(error)"); self.file = nil } }
        onSound.yield(AnalyzerInput(buffer: sound))
    }

    private static func hasSound(_ buffer: AVAudioPCMBuffer) -> Bool {
        for part in UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList) {
            guard let data = part.mData else { continue }
            if UnsafeRawBufferPointer(start: data, count: Int(part.mDataByteSize)).contains(where: { $0 != 0 }) { return true }
        }
        return false
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
        guard let converter else { return nil }
        let room = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return nil }
        nonisolated(unsafe) var next: AVAudioPCMBuffer? = buffer
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            defer { next = nil }
            status.pointee = next == nil ? .noDataNow : .haveData
            return next
        }
        return error == nil && out.frameLength > 0 ? out : nil
    }
}

/// Turns one source of sound into text, on this Mac.
@MainActor
final class Listener {
    enum Problem: Error { case noLanguage }
    private let source: SoundSource
    private var feed: SoundFeed?, analyzer: SpeechAnalyzer?, reading: Task<Void, Never>?

    init(_ source: SoundSource) { self.source = source }

    /// Returns once it listens. `onText` gets each piece with its place in seconds. A piece comes again, better, until it is final.
    func start(saving file: URL? = nil, since started: SuspendingClock.Instant? = nil, onHeard: @escaping @MainActor () -> Void = {},
               onText: @escaping @MainActor (_ text: String, _ start: Double, _ end: Double, _ isFinal: Bool) -> Void) async throws {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) else { throw Problem.noLanguage }
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        // Gets the language from Apple when this Mac does not have it yet.
        try await AssetInventory.assetInstallationRequest(supporting: [transcriber])?.downloadAndInstall()
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw Problem.noLanguage }
        try Task.checkCancellation()
        let (sound, onSound) = AsyncStream<AnalyzerInput>.makeStream()
        let feed = try SoundFeed(format: format, onSound: onSound, file: file, started: started) { Task { @MainActor in onHeard() } }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.start(inputSequence: sound)
        self.feed = feed
        self.analyzer = analyzer
        reading = Task {
            do {
                for try await result in transcriber.results { onText(String(result.text.characters), result.range.start.seconds, result.range.end.seconds, result.isFinal) }
            } catch { NSLog("Cannot understand the sound: \(error)") }
        }
        do { try source.start { feed.take($0) } } catch { await stop(); throw error }
    }

    /// Returns when the last words are in.
    func stop() async {
        source.stop()
        feed?.finish()
        do { try await analyzer?.finalizeAndFinishThroughEndOfInput() } catch { NSLog("Cannot finish listening: \(error)"); await analyzer?.cancelAndFinishNow() }
        await reading?.value
        feed = nil; analyzer = nil; reading = nil
    }
}
