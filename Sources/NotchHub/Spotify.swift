import AppKit
import Network
import NotchCore
import os

/// The queue of Spotify, through Spotify's own web interface. The user makes the free developer app it needs.
@MainActor
@Observable
final class Spotify {
    enum State: Equatable { case needsID, signedOut, signingIn, ready }
    private(set) var state = State.needsID
    var message: String?
    private(set) var next: [QueueSong] = []
    /// How many of `next` are in the queue of Spotify. The rest are liked songs that follow.
    private(set) var own = 0
    private(set) var found: [QueueSong] = []
    private(set) var isLoaded = false
    /// True in pictures: nothing is asked, and no error shows.
    private var isPretend = false
    private(set) var added: Set<String> = []
    /// Whether the song playing now is in the Liked Songs. Nil while that is not known.
    private(set) var isLiked: Bool?
    private(set) var likeProblem: String?
    private(set) var canLike = false
    /// Where Spotify plays. Nil while that is not known.
    private(set) var place: PlayingOn.Answer?
    /// The devices it can play on. Nil until Spotify has said.
    private(set) var devices: [PlayingOn.Choice]?
    /// Spotify tells the device from before for a moment after a change.
    @ObservationIgnored private var movedAt = Date.distantPast
    /// The song `isLiked` is about.
    @ObservationIgnored private var likeSong: QueueSong?
    @ObservationIgnored private var likesAfterSignIn = false
    @ObservationIgnored private var book = LikeBook()
    @ObservationIgnored private var startedAt = Date.now
    private static let notes = Logger(subsystem: "local.notchhub", category: "likes")
    @ObservationIgnored private var learning: Task<Void, Never>?
    /// Goes up with every click, so an answer from before the click does not undo it.
    @ObservationIgnored private var likeClicks = 0
    var words = "" { didSet { if words != oldValue { search() } } }

    private struct Account: Codable { var clientID: String, refresh: String?, scopes: String? }
    private struct Failure: Error { let text: String; var status = 0 }
    @ObservationIgnored private var account: Account?
    @ObservationIgnored private var access: (token: String, until: Date)?
    @ObservationIgnored private var renewing: Task<String, Error>?
    @ObservationIgnored private var searching: Task<Void, Never>?
    @ObservationIgnored private var signIn: Task<Void, Never>?
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var skips = SkipList()
    @ObservationIgnored private var now: QueueSong?
    @ObservationIgnored private var fill = QueueFill()
    @ObservationIgnored private var filledAt = Date.distantPast
    /// A liked song just given to Spotify, which needs a moment before its queue shows it.
    @ObservationIgnored private var handed: (song: QueueSong, at: Date)?
    /// A new order on its way to Spotify. The list here is right until then.
    @ObservationIgnored private var ordering: Task<Void, Never>?
    @ObservationIgnored var playing: () -> Track? = { nil }
    @ObservationIgnored private let file: URL?
    /// Developer check: a stand-in for Spotify on this Mac.
    @ObservationIgnored private let pretend = ProcessInfo.processInfo.environment["NOTCH_PRETEND_SPOTIFY"].flatMap { $0.hasPrefix("http://127.0.0.1:") ? $0 : nil }
    private var accounts: String { pretend ?? "https://accounts.spotify.com" }
    private var web: String { pretend ?? "https://api.spotify.com" }

    init(file: URL? = .applicationSupportDirectory.appending(path: "Notch Hub/spotify.json")) {
        self.file = file
        account = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Account.self, from: $0) }
        state = account == nil ? .needsID : account?.refresh == nil ? .signedOut : .ready
        canLike = SpotifySignIn.canLike(account?.scopes)
    }

    // MARK: Setting up

    func pasteID() {
        guard let id = SpotifySignIn.clientID(NSPasteboard.general.string(forType: .string) ?? "") else { message = "That is not a Client ID. Copy it from Spotify first."; return }
        message = nil
        account = Account(clientID: id, refresh: nil, scopes: nil)
        save()
        state = .signedOut
    }

    func forget() {
        signIn?.cancel(); listener?.cancel(); ordering?.cancel(); ordering = nil
        place = nil; devices = nil; isLiked = nil; likeProblem = nil; likeSong = nil; canLike = false; book = LikeBook(); learning?.cancel()
        account = nil; access = nil; next = []; found = []; words = ""; message = nil; isLoaded = false; skips = SkipList(); own = 0; fill = QueueFill(); filledAt = .distantPast; handed = nil
        if let file { try? FileManager.default.removeItem(at: file) }
        state = .needsID
    }

    private func save() {
        guard let file, let account, let data = try? JSONEncoder().encode(account) else { return }
        // It opens the queue, so no other user of this Mac may read it.
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: file)
        if !FileManager.default.createFile(atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600]) { NSLog("Cannot save the Spotify sign-in") }
    }

    /// Opens Spotify's page in the browser, and waits on this Mac for its answer.
    func startSignIn() {
        guard let account else { return }
        signIn?.cancel(); listener?.cancel()
        message = nil
        state = .signingIn
        signIn = Task {
            let ask = SpotifySignIn()
            do {
                let code = try await answer(to: ask) {
                    let page = ask.page(clientID: account.clientID, base: self.accounts)
                    if self.pretend != nil { Task { _ = try? await URLSession.shared.data(from: page) } } else { NSWorkspace.shared.open(page) }
                }
                try await token(["grant_type": "authorization_code", "code": code, "redirect_uri": SpotifySignIn.redirect, "client_id": account.clientID, "code_verifier": ask.verifier])
                state = .ready
                await load()
                if likesAfterSignIn { likesAfterSignIn = false; await likeNow() }
            } catch {
                guard !Task.isCancelled else { return }
                // Asking again for more does not end the sign-in from before.
                state = self.account?.refresh == nil ? .signedOut : .ready
                message = (error as? Failure)?.text ?? "Spotify cannot be reached."
                if likesAfterSignIn { likesAfterSignIn = false; tell(error) }
            }
        }
    }

    private func answer(to ask: SpotifySignIn, open: @escaping @MainActor () -> Void) async throws -> String {
        let settings = NWParameters.tcp
        settings.allowLocalEndpointReuse = true
        settings.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 8732)
        let listener = try NWListener(using: settings)
        self.listener = listener
        defer { listener.cancel() }
        let answers = AsyncStream<Result<String, Failure>> { stream in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: MainActor.assumeIsolated { open() }
                case .failed: stream.yield(.failure(Failure(text: "Another program is in the way. Try again in a minute.")))
                case .cancelled: stream.finish()
                default: break
                }
            }
            listener.newConnectionHandler = { connection in
                connection.start(queue: .main)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                    let answer = ask.answer(String(decoding: data ?? Data(), as: UTF8.self))
                    let words = switch answer { case .code: "Done. You can close this page."; case .refused: "Not connected. You can close this page."; case .notOurs: "Nothing here." }
                    let page = "HTTP/1.1 \(answer == .notOurs ? "404 Not Found" : "200 OK")\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(words.utf8.count)\r\nConnection: close\r\n\r\n\(words)"
                    connection.send(content: Data(page.utf8), completion: .contentProcessed { _ in
                        connection.cancel()
                        switch answer {
                        case .code(let code): stream.yield(.success(code))
                        case .refused: stream.yield(.failure(Failure(text: "Spotify was not connected.")))
                        case .notOurs: break
                        }
                    })
                }
            }
            listener.start(queue: .main)
        }
        let timeout = Task { try await Task.sleep(for: .seconds(300)); listener.cancel() }
        defer { timeout.cancel() }
        for await answer in answers { return try answer.get() }
        throw Failure(text: "That took too long. Try again.")
    }

    @discardableResult
    private func token(_ values: [String: String]) async throws -> String {
        var request = URLRequest(url: URL(string: accounts + "/api/token")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = SpotifySignIn.form(values)
        let (data, response) = try await URLSession.shared.data(for: request)
        let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let token = answer?["access_token"] as? String else {
            let isOver = answer?["error"] as? String == "invalid_grant"
            if isOver { account?.refresh = nil; access = nil; save(); state = .signedOut }
            throw Failure(text: isOver ? "Spotify needs you to sign in again." : "Spotify did not accept the sign-in (\((response as? HTTPURLResponse)?.statusCode ?? 0)).")
        }
        access = (token, .now + (answer?["expires_in"] as? Double ?? 3600) - 60)
        // The old one stops working when a new one comes.
        let before = account?.scopes
        if let scopes = answer?["scope"] as? String { account?.scopes = scopes }
        if let refresh = answer?["refresh_token"] as? String { account?.refresh = refresh; save() } else if before != account?.scopes { save() }
        canLike = SpotifySignIn.canLike(account?.scopes)
        return token
    }

    /// Only one renewal at a time, since each can end the token before it.
    private func currentToken() async throws -> String {
        if let access, access.until > .now { return access.token }
        if let renewing { return try await renewing.value }
        if isPretend { throw CancellationError() }
        guard let account, let refresh = account.refresh else { throw Failure(text: "Sign in to Spotify first.") }
        let task = Task { try await token(["grant_type": "refresh_token", "refresh_token": refresh, "client_id": account.clientID]) }
        renewing = task
        defer { renewing = nil }
        return try await task.value
    }

    // MARK: The queue

    @ObservationIgnored private var quietUntil = Date.distantPast

    private func call(_ method: String, _ path: String, _ query: [String: String] = [:], body: [String: Any]? = nil) async throws -> Data {
        let tooMany = Failure(text: "Too many questions for Spotify. Wait a little.")
        // Asking on would only make the wait longer.
        guard quietUntil < .now else { throw tooMany }
        for attempt in 0..<2 {
            let token = try await currentToken()
            var request = URLRequest(url: URL(string: "\(web)/v1/\(path)" + (query.isEmpty ? "" : "?" + String(decoding: SpotifySignIn.form(query), as: UTF8.self)))!, timeoutInterval: 15)
            request.httpMethod = method
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            if let body {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONSerialization.data(withJSONObject: body)
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200..<300: return data
            case 401 where attempt == 0: access = nil
            case 403: throw Failure(text: "Spotify said no. This needs Spotify Premium.", status: 403)
            case 404: throw Failure(text: "Play a song in Spotify first.", status: 404)
            case 429:
                let wait = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 30
                quietUntil = .now + min(max(wait, 1), 3600)
                throw tooMany
            case let code: throw Failure(text: "Spotify had a problem (\(code)).")
            }
        }
        throw Failure(text: "Spotify did not accept the sign-in.")
    }

    func load() async {
        guard state == .ready, ordering == nil else { return }
        do {
            let queue = try await queue()
            guard ordering == nil else { return }
            now = queue.now
            list(queue.next.isEmpty ? [] : skips.filter(queue.next))
            isLoaded = true
            message = nil
            if next.count < QueueFill.size { await findLiked() }
            await handOver(queue)
        } catch { show(error) }
    }

    private func queue() async throws -> (now: QueueSong?, next: [QueueSong]) {
        guard let queue = QueueSong.queue(try await call("GET", "me/player/queue")) else { throw Failure(text: "Spotify sent something unknown.") }
        return queue
    }

    /// Shows the queue of Spotify, and liked songs after it when it is short.
    private func list(_ queue: [QueueSong]) {
        var queue = queue
        if queue.isEmpty, let handed, handed.at > .now - 5, handed.song.uri != now?.uri { queue = [handed.song] }
        let all = queue + fill.songs(after: queue, playing: now)
        own = queue.count
        if next != all { next = all }
    }

    /// Some of the Liked Songs, from anywhere in the list.
    private func findLiked() async {
        guard canLike, filledAt < .now - 60 else { return }
        filledAt = .now
        do {
            guard var liked = QueueFill.liked(try await call("GET", "me/tracks", ["limit": "50"])) else { return }
            if liked.total > 50, let more = QueueFill.liked(try await call("GET", "me/tracks", ["limit": "50", "offset": "\(Int.random(in: 0...(liked.total - 50)))"])) { liked = more }
            for song in liked.songs { book.learn(song, true) }
            fill.add(liked.songs.shuffled())
            if ordering == nil { list(Array(next.prefix(own))) }
        } catch { log(error) }
    }

    /// Spotify has nothing left, so it gets the first of the liked songs shown. Not earlier, as it plays songs from other apps before its own.
    private func handOver(_ queue: (now: QueueSong?, next: [QueueSong])) async {
        var skips = skips
        guard let now = queue.now, ordering == nil, playing()?.app == "Spotify", skips.filter(queue.next).isEmpty else { return }
        if let handed, handed.at > .now - 5, handed.song.uri != now.uri { return }
        guard let song = fill.songs(after: [], playing: now).first else { return }
        handed = (song, .now)
        // On its own, so that a skip meanwhile does not stop it halfway.
        let sent = Task { _ = try await call("POST", "me/player/queue", ["uri": song.uri]) }
        do {
            try await sent.value
            fill.drop(song)
            self.now = now
            if ordering == nil { list([song]) }
        } catch { handed = nil; log(error) }
    }

    /// Spotify lets no other app change the order. So it is told to play this list instead, from where the song is now.
    func move(from: Int, to: Int) {
        guard next.indices.contains(from), next.indices.contains(to), from != to else { return }
        // Sending the list always starts the music.
        guard let track = playing(), track.app == "Spotify", track.isPlaying else { message = "Press play in Spotify, then move songs."; return }
        next.insert(next.remove(at: from), at: to)
        own = next.count // Spotify gets them all
        sendOrder()
    }

    private func sendOrder() {
        ordering?.cancel()
        message = nil
        let before = now
        ordering = Task {
            // Several moves in a row are sent once.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            do { try await send(playingBefore: before) } catch { if !Task.isCancelled { ordering = nil; await load(); show(error) } }
            if !Task.isCancelled { ordering = nil }
        }
    }

    private func send(playingBefore before: QueueSong?) async throws {
        guard let now = try await queue().now, !now.uri.hasPrefix("spotify:local:") else { throw Failure(text: "This song cannot be moved around.") }
        var wanted = next.filter { !$0.uri.hasPrefix("spotify:local:") }
        // The next song may have started meanwhile.
        if now.uri != before?.uri, let index = wanted.firstIndex(where: { $0.uri == now.uri }) { wanted.remove(at: index) }
        guard !wanted.isEmpty, !Task.isCancelled else { return }
        _ = try await call("PUT", "me/player/shuffle", ["state": "false"])
        guard !Task.isCancelled else { return }
        let track = playing(), position = track.map { now.isPlaying(as: $0) ? $0.position(at: .now) : 0 } ?? 0
        _ = try await call("PUT", "me/player/play", body: ["uris": ([now] + wanted).map(\.uri), "position_ms": Int(position * 1000)])
        self.now = now
        for _ in 0..<5 {
            // Spotify needs a moment before the queue shows it.
            try await Task.sleep(for: .milliseconds(700))
            let queue = try await queue().next
            guard !Task.isCancelled else { return }
            guard let count = QueueSong.leftovers(in: queue, before: wanted) else { continue }
            skips = SkipList()
            for song in queue.prefix(count) { skips.add(song) }
            list(skips.filter(queue))
            return
        }
        throw Failure(text: "Spotify did not take the new order.")
    }

    private func show(_ error: Error) {
        guard !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
        message = (error as? Failure)?.text ?? "Spotify cannot be reached."
    }

    // MARK: Liked Songs

    /// Another song plays. Its heart is mostly known already, and then those of the songs after it are learned.
    func started(_ track: Track) {
        startedAt = .now
        recall(track)
        if track.app == "Spotify" { Self.notes.notice("another song, heart \(self.isLiked == nil ? "not known yet" : "known at once", privacy: .public)") }
        learning?.cancel()
        guard track.app == "Spotify", state == .ready else { return }
        learning = Task {
            // Not for every song of a quick row of skips, unless the heart is waiting for it.
            if isLiked != nil { try? await Task.sleep(for: .milliseconds(600)) }
            if !Task.isCancelled { await learn(track) }
        }
    }

    /// Follows whether this song is liked, as that can change in Spotify too. Runs until it is cancelled.
    func follow(_ track: Track) async {
        await learning?.value
        while !Task.isCancelled {
            await look(at: track)
            try? await Task.sleep(for: .seconds(10))
        }
    }

    /// Follows which device plays. On its own, so that it never waits for the heart. Runs until it is cancelled.
    func followPlace(of track: Track) async {
        while !Task.isCancelled {
            await findPlace(of: track)
            try? await Task.sleep(for: .seconds(10))
        }
    }

    /// Finds out which device plays. The one from before stays when Spotify does not answer.
    private func findPlace(of track: Track) async {
        guard track.app == "Spotify", state == .ready else { return }
        do {
            let answer = PlayingOn.spotify(try await call("GET", "me/player"), thisMac: Host.current().localizedName ?? "")
            if !Task.isCancelled, movedAt < .now - 5, let answer, place != answer { place = answer }
        } catch { if !(error is CancellationError), (error as? URLError)?.code != .cancelled { NSLog("Cannot see where Spotify plays: \((error as? Failure)?.text ?? "not reached")") } }
    }

    /// Follows which devices there are while their list is shown. Runs until it is cancelled.
    func followDevices() async {
        while !Task.isCancelled {
            do {
                guard let found = PlayingOn.choices(try await call("GET", "me/player/devices"), thisMac: Host.current().localizedName ?? "") else { throw Failure(text: "Spotify sent something unknown.") }
                if !Task.isCancelled, devices != found { devices = found }
            } catch { if !(error is CancellationError), (error as? URLError)?.code != .cancelled { if devices == nil { devices = [] }; tell(error) } }
            try? await Task.sleep(for: .seconds(10))
        }
    }

    /// Takes the music to another device, where it goes on from the same place.
    func play(on device: PlayingOn.Choice) {
        guard device.place != place else { return }
        let before = place
        place = device.place
        movedAt = .now
        Task {
            do { _ = try await call("PUT", "me/player", body: ["device_ids": [device.id], "play": true]) } catch {
                // Not when another device was chosen meanwhile.
                if place == device.place { place = before }
                movedAt = .distantPast
                let name = if case .other(let other) = device.place { other.name } else { "This Mac" }
                tell((error as? Failure)?.status == 404 ? Failure(text: "\(name) does not answer.") : error)
            }
        }
    }

    /// The device this song comes out of. `output` is the one of this Mac.
    func device(of track: Track, output: PlayingOn?) -> PlayingOn? {
        guard track.app == "Spotify", state == .ready else { return output }
        return switch place { case nil: nil; case .thisMac: output; case .other(let device): device }
    }

    /// Finds out whether this song is liked.
    private func look(at track: Track) async {
        recall(track)
        guard track.app == "Spotify", state == .ready else { return }
        guard let song = likeSong else { return await learn(track) }
        do { try await ask(about: [song]) } catch { log(error) }
    }

    /// What is known about it without asking.
    private func recall(_ track: Track) {
        if let likeSong, likeSong.isPlaying(as: track) { return }
        let known = book.find(track)
        likeSong = known?.song
        isLiked = known?.isLiked
    }

    private func learn(_ track: Track) async {
        do {
            // After a skip, Spotify may tell the song before for a while. The new one is in the list then too, as a later one.
            for wait in [0, 0.5, 1, 2] {
                try await Task.sleep(for: .seconds(wait))
                let queue = try await queue(), songs = [queue.now].compactMap(\.self) + queue.next
                try Task.checkCancellation()
                let found = songs.first { $0.isPlaying(as: track) }
                if likeSong == nil { likeSong = found.flatMap { LikeBook.askable([$0]).first } }
                try await ask(about: LikeBook.askable([likeSong].compactMap(\.self) + songs))
                let isNow = queue.now?.isPlaying(as: track) == true
                if isNow { await handOver(queue) }
                // With one song left, it may be this one, and then nothing comes after it.
                if found != nil, isNow || queue.next.count > 1 { return }
            }
        } catch { log(error) }
    }

    private func log(_ error: Error) {
        if !(error is CancellationError), (error as? URLError)?.code != .cancelled { NSLog("Cannot see which songs are liked: \((error as? Failure)?.text ?? "not reached")") }
    }

    private func ask(about songs: [QueueSong]) async throws {
        guard canLike, !songs.isEmpty else { return }
        let clicks = likeClicks
        let answer = try JSONSerialization.jsonObject(with: try await call("GET", "me/library/contains", ["uris": songs.map(\.uri).joined(separator: ",")])) as? [Bool]
        guard !Task.isCancelled, clicks == likeClicks, let answer, answer.count == songs.count else { return }
        for (song, isLiked) in zip(songs, answer).reversed() { book.learn(song, isLiked) }
        if songs.count > 1 { Self.notes.notice("learned \(songs.count) songs") }
        if let likeSong, let index = songs.firstIndex(where: { $0.uri == likeSong.uri }) {
            if isLiked == nil { Self.notes.notice("heart known after \(Int(Date.now.timeIntervalSince(self.startedAt) * 1000)) ms") }
            isLiked = answer[index]
        }
    }

    /// Puts the song into the Liked Songs, or takes it out.
    func like() {
        likeProblem = nil
        guard state == .ready, canLike else {
            // The sign-in from before was only for the queue. Spotify asks once more, in the browser.
            likesAfterSignIn = true
            likeProblem = "Say yes on the page in your browser."
            startSignIn()
            return
        }
        Task {
            guard let song = likeSong else { tell(Failure(text: "Spotify does not know this song yet.")); return }
            await change(song, to: isLiked != true)
        }
    }

    /// The click before the sign-in was meant to like the song, never to take it out.
    private func likeNow() async {
        likeProblem = nil
        guard canLike else { tell(Failure(text: "Spotify did not allow likes.")); return }
        guard let track = playing() else { return }
        await look(at: track)
        if let likeSong, isLiked == false { await change(likeSong, to: true) }
    }

    private func change(_ song: QueueSong, to wanted: Bool) async {
        let before = isLiked
        likeClicks += 1
        defer { likeClicks += 1 }
        isLiked = wanted
        book.learn(song, wanted)
        do { _ = try await call(wanted ? "PUT" : "DELETE", "me/library", ["uris": song.uri]) } catch {
            if let before { book.learn(song, before) }
            if likeSong == song { isLiked = before }
            tell(error)
        }
    }

    /// In place of the artist for a moment.
    private func tell(_ error: Error) {
        let words = (error as? Failure)?.text ?? "Spotify cannot be reached."
        likeProblem = words
        Task { try? await Task.sleep(for: .seconds(5)); if likeProblem == words { likeProblem = nil } }
    }

    private func search() {
        searching?.cancel()
        added = []
        let words = words.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { found = []; return }
        searching = Task {
            // Not for every letter.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            do {
                let songs = QueueSong.found(try await call("GET", "search", ["q": words, "type": "track", "limit": "10"])) ?? []
                if !Task.isCancelled { found = songs; message = songs.isEmpty ? "No song found." : nil }
            } catch { if !Task.isCancelled { show(error) } }
        }
    }

    func add(_ song: QueueSong) {
        guard !added.contains(song.uri) else { return }
        added.insert(song.uri)
        Task {
            await ordering?.value
            do {
                _ = try await call("POST", "me/player/queue", ["uri": song.uri])
                // Spotify needs a moment before the queue shows it.
                try? await Task.sleep(for: .milliseconds(700))
                await load()
            } catch { added.remove(song.uri); show(error) }
        }
    }

    func remove(at index: Int) {
        guard next.indices.contains(index) else { return }
        let song = next.remove(at: index)
        guard ordering == nil else { own = next.count; return sendOrder() }
        if index < own { own -= 1; skips.add(song) } else { fill.drop(song) }
        list(Array(next.prefix(own)))
    }

    /// Called when another song starts. True when it was taken out and has to be skipped.
    func skips(_ track: Track) -> Bool { skips.skips(track) }

    /// Made-up songs for the preview.
    func pretend(_ state: State, next: [QueueSong] = [], found: [QueueSong] = [], words: String = "", isLiked: Bool? = nil, likes: [(QueueSong, Bool)] = [], liked: [QueueSong] = [], place: PlayingOn.Answer? = nil, devices: [PlayingOn.Choice]? = nil) {
        isPretend = true
        self.place = place; self.devices = devices
        self.isLiked = isLiked
        for (song, isLiked) in likes { book.learn(song, isLiked) }
        self.state = state; isLoaded = true
        fill.add(liked)
        list(next)
        self.words = words
        searching?.cancel()
        self.found = found
    }
}
