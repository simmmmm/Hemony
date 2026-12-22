// The pieces the library's screens share: what a screen shows while the
// library loads or when it has nothing, the album grid, an album's menu,
// the Start Radio button, a detail page's title that appears once its
// header has scrolled away, and the words for "12 songs, 48 minutes".
// Named Library… so they cannot clash with another part's own helpers.

import JukeboxKit
import SwiftUI

/// What a library screen shows when it has nothing to list: the first
/// load with its progress, the error with a way to try again, or that the
/// server has nothing of this kind.
struct LibraryStatusView: View {
    let emptyTitle: LocalizedStringKey
    let emptySymbol: String
    /// Nil: that the server has no music yet, naming its kind.
    let emptyMessage: LocalizedStringKey?

    @Environment(LibraryStore.self) private var library
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator
    /// The server is there but takes this session no more: Sign In Again,
    /// where Try Again would never help (as Home's notice says it).
    @State private var refuses = false

    init(emptyTitle: LocalizedStringKey = "No Music", emptySymbol: String = "music.note",
         emptyMessage: LocalizedStringKey? = nil) {
        self.emptyTitle = emptyTitle
        self.emptySymbol = emptySymbol
        self.emptyMessage = emptyMessage
    }

    private var message: LocalizedStringKey {
        if let emptyMessage { return emptyMessage }
        return "Your \(library.serverKind) server has no music in its libraries yet."
    }

    private var serverName: String {
        library.serverName ?? String(localized: "your server")
    }

    var body: some View {
        switch library.state {
        case let .loading(progress):
            ContentUnavailableView {
                Label("Loading your music", systemImage: "square.stack")
            } description: {
                if let name = library.serverName {
                    Text("Reading the music on \(name). Next time the library opens at once.")
                } else {
                    Text("Next time the library opens at once.")
                }
            } actions: {
                if let progress {
                    VStack(spacing: Theme.Space.s) {
                        ProgressView(value: progress)
                            .frame(maxWidth: 240)
                        Text(progress, format: .percent.precision(.fractionLength(0)))
                            .desktopFont(Tokens.Size.fact13.size, phone: .footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ProgressView()
                }
            }
        case let .failed(message):
            ContentUnavailableView {
                Label("Could not load your music", systemImage: "exclamationmark.triangle")
            } description: {
                Text(refuses ? String(localized: "\(serverName) no longer accepts this sign-in.") : message)
            } actions: {
                if refuses {
                    // The same account signed in again takes its own place,
                    // with its new token (SavedAccounts.activate).
                    Button("Sign In Again") {
                        navigator.isAddingAccount = true
                    }
                    .buttonStyle(.prominent)
                    .fixedSize()
                } else {
                    Button("Try Again") {
                        Task { await library.refresh() }
                    }
                    .buttonStyle(.prominent)
                    .fixedSize()
                }
            }
            .task {
                guard let server = app.server else { return }
                refuses = await AccountStores.reach(server) == .refuses
            }
        case .empty, .loaded:
            ContentUnavailableView {
                Label(emptyTitle, systemImage: emptySymbol)
            } description: {
                Text(message)
            }
        }
    }
}

/// The version filter over an album's or a playlist's songs: one glyph in
/// the page's actions, filled while a kind is off, whose menu has each kind
/// they hold (TrackVersion: Original first) as a check, on or off on its
/// own, the last one on staying on, and Show All. Shown only when they hold
/// two or more, so all unplugged or all remastered versions can be left
/// out. A row of segments stood out too much, so it is one icon button
/// that toggles. The choice is the page's, not kept. The menu stays open
/// while kinds are turned, as more than one may be.
struct LibraryVersionMenu: View {
    let kinds: [TrackVersion]
    /// The kinds turned off; none is all.
    @Binding var off: Set<TrackVersion>

    var body: some View {
        Menu {
            ForEach(kinds, id: \.self) { kind in
                Toggle(kind.name, isOn: Binding(get: { !off.contains(kind) },
                                                set: { _ in off = TrackVersion.toggle(kind, in: off, of: kinds) }))
            }
            Divider()
            Button("Show All") { off = [] }
                .disabled(off.isEmpty)
        } label: {
            // A square of Play and Shuffle's kind after them, on every
            // client: the plain glyph it was wide read as a stray icon beside
            // the Mac's filled buttons, and did not match iOS. The thin
            // outlined glyph read as stray on the iPhone too.
            Image(systemName: "line.3.horizontal.decrease")
                .foregroundStyle(off.isEmpty ? Theme.quietInk : Theme.onAccent)
                .quietSquare(filled: !off.isEmpty)
        }
        // Open while kinds are turned, on the iPhone and the iPad (the
        // Mac's menus close on a choice, as its own apps' do).
        #if os(iOS)
        .menuActionDismissBehavior(.disabled)
        #endif
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Versions")
        .accessibilityValue(off.isEmpty ? Text("All") : Text(kinds.filter { !off.contains($0) }.map(\.name).joined(separator: ", ")))
        .accessibilityIdentifier("page.versions")
    }
}

/// A list's empty state: nothing found for the filter, or the library's status.
struct LibraryEmptyState: View {
    let query: String
    var emptyTitle: LocalizedStringKey = "No Music"
    var emptySymbol = "music.note"
    var emptyMessage: LocalizedStringKey?

    var body: some View {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            LibraryStatusView(emptyTitle: emptyTitle, emptySymbol: emptySymbol, emptyMessage: emptyMessage)
        } else {
            ContentUnavailableView.search(text: query)
        }
    }
}

/// What a list of songs' filter found, and for which words.
struct SongsFound {
    let term: String
    let tracks: [Track]
}

extension View {
    /// Fills `found` with the songs matching `query`, nil without one:
    /// worked out in a task once the typing rests, as Search's results
    /// (SearchView), not in the body at every letter.
    func findsSongs(_ query: String, found: Binding<SongsFound?>) -> some View {
        modifier(SongsFinder(term: query.trimmingCharacters(in: .whitespacesAndNewlines), found: found))
    }
}

private struct SongsFinder: ViewModifier {
    let term: String
    @Binding var found: SongsFound?
    @Environment(LibraryStore.self) private var library

    /// What the matches are made from: the words, and the library as last
    /// loaded.
    private struct Asked: Equatable {
        var term: String
        var loaded: Date?
    }

    init(term: String, found: Binding<SongsFound?>) {
        self.term = term
        _found = found
    }

    func body(content: Content) -> some View {
        content.task(id: Asked(term: term, loaded: library.lastLoaded)) {
            guard !term.isEmpty else {
                found = nil
                return
            }
            // The first letter at once; after it, once the typing rests.
            if found != nil {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
            }
            guard let tracks = await library.tracksMatching(term), !Task.isCancelled else { return }
            found = SongsFound(term: term, tracks: tracks)
        }
    }
}

/// Albums as Music's grid: as many columns of at least 150 points as fit.
/// On a wide page (`page`), the page's tiles (TileGrid).
struct LibraryAlbumGrid: View {
    let albums: [Album]
    var showsArtist = true
    var page: DesktopMeasures.Page?
    var width: CGFloat = 0

    var body: some View {
        if let page {
            TileGrid(items: albums, page: page, width: width) { album in
                LibraryAlbumLink(album: album, showsArtist: showsArtist)
            }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Theme.Space.l, alignment: .top)],
                      alignment: .leading, spacing: Theme.Space.xl) {
                ForEach(albums) { album in
                    LibraryAlbumLink(album: album, showsArtist: showsArtist)
                }
            }
            .padding(.horizontal, Theme.margin)
        }
    }
}

/// An album's tile that opens it, with its menu on a long press.
struct LibraryAlbumLink: View {
    let album: Album
    var showsArtist = true

    var body: some View {
        NavigationLink(value: Route.album(album)) {
            AlbumTile(album: album, showsArtist: showsArtist)
        }
        .buttonStyle(.plain)
        .contextMenu {
            LibraryAlbumMenu(album: album)
        }
    }
}

/// What can be done with an album: one menu for its tile and row
/// everywhere (Library, Home, Search) and its page's "…". `tracks`: the
/// album's songs when the caller has them (an album the library has not
/// indexed); else the library's. `onPage`: its page's "…", without Play,
/// which the page has as a button, and wide without Favorite, which is the
/// heart beside it.
struct LibraryAlbumMenu: View {
    let album: Album
    let tracks: [Track]?
    let onPage: Bool

    @Environment(AudioPlayer.self) private var player
    @Environment(RadioController.self) private var radio
    @Environment(LibraryStore.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(\.isWide) private var isWide

    init(album: Album, tracks: [Track]? = nil, onPage: Bool = false) {
        self.album = album
        self.tracks = tracks
        self.onPage = onPage
    }

    var body: some View {
        items
            .menuIcons()
    }

    @ViewBuilder private var items: some View {
        let songs = tracks ?? library.tracks(inAlbum: album.id)
        let favorite = library.isFavorite(.album(album.id))
        // A song's groups (TrackMenu), as Linux's albumMenu; Play first on
        // a tile, which has no button for it.
        Section {
            if !onPage {
                Button("Play", systemImage: "play.fill") {
                    player.play(songs, context: QueueContext(.album(album.id), title: album.name))
                }
                .disabled(songs.isEmpty)
            }
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                player.playNext(songs)
            }
            .disabled(songs.isEmpty)
            Button("Play Last", systemImage: "text.line.last.and.arrowtriangle.forward") {
                player.addToQueue(songs)
            }
            .disabled(songs.isEmpty)
            Button("Play On…", systemImage: "airplay.audio") {
                navigator.playOn = PlayOnRequest(title: album.name) {
                    player.play(songs, context: QueueContext(.album(album.id), title: album.name))
                }
            }
            .disabled(songs.isEmpty)
        }
        Section {
            Button("Add to Playlist…", systemImage: "text.badge.plus") {
                navigator.addToPlaylist = AddToPlaylistRequest(tracks: songs)
            }
            .disabled(songs.isEmpty)
            if !(onPage && isWide) {
                Button(favorite ? "Undo Favorite" : "Favorite", systemImage: favorite ? "heart.slash" : "heart") {
                    Task { await library.toggleFavorite(.album(album.id)) }
                }
            }
            // Per album: with several on, any copy's server decides.
            if library.can(.rating, for: album.id) {
                RatingMenu(item: .album(album.id))
            }
            Button("Start Radio", systemImage: "dot.radiowaves.left.and.right") {
                Stats.track(.stationStarted, ["seed": "album", "from": "menu"])
                radio.start(.album(album.id))
            }
        }
        if let artist = albumArtist {
            Section {
                Button("Go to Artist", systemImage: "music.mic") {
                    navigator.open(.artist(artist))
                }
            }
        }
        Section {
            CopyShareLinkButton(id: album.id, tracks: songs.map(\.id))
            ShareMenuItem(item: .album(album))
            DontCountToggle(kind: .album, id: album.id, name: album.name)
        }
        // Which servers it is on, with several on: a fact in words, last and
        // quiet (docs/MULTI-SERVER.md, section 8); nothing with one on.
        if let on = ServerWords.onServers(library.accountNames(of: album.id)) {
            Section {
                Text(verbatim: on)
            }
        }
    }

    private var albumArtist: Artist? {
        guard let ref = album.primaryArtist else { return nil }
        return library.artist(ref)
    }
}

/// Start Radio beside Play and Shuffle where a page has no "…" to hold it
/// (a genre's, on the iPhone): a word in the accent at their size.
struct LibraryRadioButton: View {
    let seed: StationSeed

    @Environment(RadioController.self) private var radio

    init(seed: StationSeed) {
        self.seed = seed
    }

    var body: some View {
        Button {
            // "menu" too: a Start Radio of an album, artist, playlist or genre.
            Stats.track(.stationStarted, ["seed": Stats.seed(seed), "from": "menu"])
            radio.start(seed)
        } label: {
            Text("Start Radio")
                .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.secondary)
    }
}

/// An artist in a list: their photo or initials, their name.
struct LibraryArtistRow: View {
    let artist: Artist

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            ArtistAvatar(artist: artist, size: 44)
            Text(artist.name)
                .lineLimit(1)
                // The hairline from the name, not under the initials.
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A long list's letter sections, A to Z, then "#" for names that start
/// with a digit, a sign or another script, at the end as in Music. The
/// items keep their order within a letter.
struct LibraryLetterSection<Item: Identifiable>: Identifiable {
    let letter: String
    let items: [Item]
    var id: String { letter }

    static func make(_ items: [Item], name: (Item) -> String) -> [LibraryLetterSection] {
        var byLetter: [String: [Item]] = [:]
        var letters: [String] = []
        for item in items {
            let letter = LibraryIndex.sectionLetter(name(item))
            if byLetter[letter] == nil { letters.append(letter) }
            byLetter[letter, default: []].append(item)
        }
        let ordered = letters.filter { $0 != "#" }.sorted() + (letters.contains("#") ? ["#"] : [])
        return ordered.map { LibraryLetterSection(letter: $0, items: byLetter[$0] ?? []) }
    }
}

/// A playlist in a list: its cover, its name, how many songs.
struct LibraryPlaylistRow: View {
    let playlist: Playlist

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            ArtworkView(playlist.artwork, size: 56, cornerRadius: Theme.Radius.artwork,
                        placeholder: "music.note.list")
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(playlist.name)
                    .lineLimit(1)
                if let count = playlist.trackCount {
                    Text(LibraryText.songs(count))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            // The hairline from the name, not under the cover.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A detail page's name in the navigation bar only once its own header
/// (which shows the name large) has scrolled away, as Music's album pages do.
struct LibraryScrolledTitle: ViewModifier {
    let title: String
    var threshold: CGFloat = 300

    @State private var isShown = false

    func body(content: Content) -> some View {
        let limit = threshold
        return content
            .navigationTitle(isShown ? title : "")
            .inlineTitle()
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > limit
            } action: { _, isPast in
                isShown = isPast
            }
    }
}

extension View {
    func libraryScrolledTitle(_ title: String, after threshold: CGFloat = 300) -> some View {
        modifier(LibraryScrolledTitle(title: title, threshold: threshold))
    }
}

/// songs and length are in LibraryIndex.swift, shared with Linux.
extension LibraryText {
    /// "12 songs, 48 minutes".
    static func summary(count: Int, duration: TimeInterval) -> String {
        let spoken = duration.spoken
        return duration >= 60 && !spoken.isEmpty ? "\(songs(count)), \(spoken)" : songs(count)
    }

    static func totalDuration(_ tracks: [Track]) -> TimeInterval {
        tracks.reduce(0) { $0 + $1.duration }
    }
}
