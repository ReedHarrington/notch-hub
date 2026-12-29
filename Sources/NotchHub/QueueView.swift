import NotchCore
import SwiftUI

/// The song on the left, and what comes after it on the right.
struct QueueView: View {
    let hub: Hub
    @Bindable var spotify: Spotify

    init(hub: Hub) { self.hub = hub; spotify = hub.spotify }

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                Cover(image: hub.player.cover, corner: 12).frame(width: 104, height: 104)
                Text(hub.player.track?.title ?? "Nothing playing").font(.system(size: 12, weight: .semibold))
                Text(hub.player.track?.artist ?? "").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                NoteButton(symbol: "chevron.left", title: "Back") { hub.showsQueue = false }
            }
            .lineLimit(1).frame(width: 128, alignment: .leading)
            Divider().overlay(.white.opacity(0.12))
            Group {
                switch spotify.state {
                case .needsID, .signedOut, .signingIn: setup
                case .ready: songs
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        // Also when the next song starts.
        .task(id: "\(spotify.state) \(hub.player.track?.title ?? "")") {
            while !Task.isCancelled {
                await spotify.load()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    // MARK: Setting up

    @ViewBuilder private var setup: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Connect Spotify").font(.system(size: 13, weight: .semibold))
            if spotify.state == .needsID {
                step("1. Make an app on Spotify's developer page. Any name is fine.") { NoteButton(symbol: "safari", title: "Open page") { NSWorkspace.shared.open(URL(string: "https://developer.spotify.com/dashboard")!) } }
                step("2. It asks for a Redirect URI. Use this one.") { NoteButton(symbol: "doc.on.doc", title: "Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(SpotifySignIn.redirect, forType: .string) } }
                step("3. Copy the Client ID there, then press Paste.") { NoteButton(symbol: "doc.on.clipboard", title: "Paste") { spotify.pasteID() } }
                Text(spotify.message ?? "Free to make. Spotify Premium is needed.").font(.system(size: 11)).foregroundStyle(spotify.message == nil ? Color.secondary : .orange)
            } else {
                Text(spotify.state == .signingIn ? "Say yes on the page in your browser." : "Your browser opens, and Spotify asks if this is okay.").font(.system(size: 12)).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    NoteButton(symbol: "person.crop.circle", title: spotify.state == .signingIn ? "Open it again" : "Sign in to Spotify") { spotify.startSignIn() }
                    NoteButton(symbol: "arrow.uturn.backward", title: "Other Client ID") { spotify.forget() }
                }
                if let message = spotify.message { Text(message).font(.system(size: 11)).foregroundStyle(.orange) }
            }
        }
    }

    private func step(_ text: String, @ViewBuilder button: () -> some View) -> some View {
        HStack(spacing: 8) { Text(text).font(.system(size: 12)); Spacer(minLength: 0); button() }
    }

    // MARK: Songs

    private var songs: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.secondary)
                TextField("Find a song to add", text: $spotify.words).textFieldStyle(.plain).font(.system(size: 12)).accessibilityLabel("Find a song")
                if !spotify.words.isEmpty { IconButton("xmark.circle.fill", "Clear", size: 12) { spotify.words = "" } }
                Menu { Button("Disconnect Spotify") { spotify.forget() } } label: { Image(systemName: "ellipsis").font(.system(size: 11, weight: .bold)) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("Spotify options")
            }
            .padding(.horizontal, 10).frame(height: 28).background(.white.opacity(0.1), in: .rect(cornerRadius: 9, style: .continuous))
            if let message = spotify.message { Text(message).font(.system(size: 11)).foregroundStyle(.orange) }
            Group {
                if spotify.words.isEmpty { NextSongs(spotify: spotify) } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 0) {
                            ForEach(rows(spotify.found, "found")) { row in
                                let isAdded = spotify.added.contains(row.song.uri)
                                SongLine(song: row.song, symbol: isAdded ? "checkmark.circle.fill" : "plus.circle.fill", label: isAdded ? "Added \(row.song.title)" : "Add \(row.song.title)") { spotify.add(row.song) }
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .overlay {
                if spotify.words.isEmpty, spotify.next.isEmpty, spotify.isLoaded, spotify.message == nil { Text("Nothing in the queue").font(.system(size: 12)).foregroundStyle(.secondary) }
            }
        }
    }
}

/// A song can be in the queue twice, so its place is part of its name. The two lists must not share names, or a row keeps the song of the other list.
private struct Row: Identifiable { let id: String, index: Int, song: QueueSong }
private func rows(_ songs: [QueueSong], _ list: String) -> [Row] { songs.enumerated().map { Row(id: "\(list) \($0.offset) \($0.element.uri)", index: $0.offset, song: $0.element) } }

/// The songs that come next. A song can be dragged to another place, and the list scrolls when it is held at the edge.
private struct NextSongs: View {
    let spotify: Spotify
    private static let height: CGFloat = 30
    @ViewState private var place = ScrollPosition()
    @ViewState private var scrolled: CGFloat = 0
    @ViewState private var size = CGSize.zero
    @ViewState private var held: Held?
    /// `y` is in the visible part, `grabbed` in the whole list.
    private struct Held: Equatable { var index: Int, grabbed: CGFloat, y: CGFloat }

    private var distance: CGFloat { held.map { $0.y + scrolled - $0.grabbed } ?? 0 }
    private var target: Int? { held.map { min(max(0, $0.index + Int((distance / Self.height).rounded())), spotify.next.count - 1) } }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                ForEach(rows(spotify.next, "next")) { row in
                    let isHeld = held?.index == row.index
                    SongLine(song: row.song, symbol: "minus.circle", label: "Remove \(row.song.title)", isMovable: true, isLiked: row.index >= spotify.own) { spotify.remove(at: row.index) }
                        .background(.white.opacity(isHeld ? 0.18 : 0), in: .rect(cornerRadius: 7, style: .continuous))
                        .offset(y: isHeld ? distance : gap(row.index))
                        .zIndex(isHeld ? 1 : 0)
                        .animation(isHeld || held == nil ? nil : .snappy(duration: 0.18), value: target)
                        .accessibilityAction(named: "Move up") { spotify.move(from: row.index, to: row.index - 1) }
                        .accessibilityAction(named: "Move down") { spotify.move(from: row.index, to: row.index + 1) }
                }
            }
        }
        .scrollPosition($place)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { scrolled = $1 }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        // On the list and not on a row, so it goes on while the list scrolls.
        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .local).onChanged { drag in
            if held == nil {
                let grabbed = drag.startLocation.y + scrolled, index = Int(grabbed / Self.height)
                guard spotify.next.indices.contains(index) else { return }
                held = Held(index: index, grabbed: grabbed, y: drag.location.y)
            }
            held?.y = drag.location.y
        }.onEnded { _ in
            if let held, let target { spotify.move(from: held.index, to: target) }
            held = nil
        })
        .task(id: held != nil) {
            while held != nil, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                guard let y = held?.y else { return }
                let end = max(0, CGFloat(spotify.next.count) * Self.height - size.height)
                let wanted = y < 14 ? max(0, scrolled - 4) : y > size.height - 14 ? min(end, scrolled + 4) : scrolled
                if abs(wanted - scrolled) > 0.5 { place.scrollTo(y: wanted) }
            }
        }
        // A list that changed meanwhile would move another song.
        .onChange(of: spotify.next) { held = nil }
    }

    /// Makes room for the held song.
    private func gap(_ index: Int) -> CGFloat {
        guard let held, let target else { return 0 }
        if index > held.index, index <= target { return -Self.height }
        if index < held.index, index >= target { return Self.height }
        return 0
    }
}

private struct SongLine: View {
    let song: QueueSong, symbol: String, label: String
    var isMovable = false
    /// Not from the queue of Spotify, but one of the Liked Songs that follow it.
    var isLiked = false
    let action: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if isMovable { Image(systemName: "line.3.horizontal").font(.system(size: 10)).foregroundStyle(.tertiary).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 0) {
                Text(song.title).font(.system(size: 12, weight: .medium))
                Text(song.artists.joined(separator: ", ") + (isLiked ? " · from Liked Songs" : "")).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Text(clock(song.seconds)).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
            IconButton(symbol, label, action: action)
        }
        .frame(height: 30).contentShape(.rect)
    }
}
