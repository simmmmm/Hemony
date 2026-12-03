// Search: the library in memory, so results come with each letter typed and
// without the network — artists, albums, songs and playlists, as Music lays
// them out. A song plays and goes on as its station: search is how one asks
// for a song, and the radio's way keeps the music going after it, as Music's
// Autoplay does. With nothing typed: the last searches, and the genres to
// browse.
//
// In a wide window (the iPad, the Mac) the field is the window bar's, on
// every page, and this is the page it searches on,
// the same as Linux's: its title; with nothing typed the recent searches;
// with something, shelves of artists, albums and playlists, then the songs,
// at the page's margin and tile (DesktopMeasures, by the page's own width).

import JukeboxKit
import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator
    @Environment(LibraryStore.self) private var library
    @Environment(AudioPlayer.self) private var player
    @Environment(RadioController.self) private var radio
    @Environment(\.isWide) private var isWide

    /// The iPhone's field. Wide, the bar's: `navigator.searchQuery`.
    @State private var query = ""
    /// What was chosen from a search, or typed and searched for without a
    /// choice: the same list on every client (RecentSearches).
    @State private var recents: [RecentSearch] = []
    @FocusState private var isFieldFocused: Bool

    init() {}

    var body: some View {
        Group {
            if isWide {
                widePage
            } else {
                compact
                    .navigationTitle("Search")
            }
        }
        .task(id: app.credentials?.folder) {
            recents = RecentSearches.load(for: app.credentials)
        }
    }

    private var term: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @ViewBuilder private var content: some View {
        if term.isEmpty {
            SearchBrowse(recents: recents,
                         pick: { picked in reopen(picked) },
                         remove: { removed in forget(removed) },
                         clear: { clearRecents() })
        } else {
            SearchResultsList(term: term, remember: { chosen in remember(chosen) })
        }
    }

    private var compact: some View {
        content
            #if os(iOS)
            // Always shown under the title, not tucked away until the page
            // is pulled down.
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Artists, albums, songs")
            #else
            .searchable(text: $query, prompt: "Artists, albums, songs")
            #endif
            // Search's tab tapped again on its first page (Navigator.select):
            // the field, and the keyboard. The first tap leaves it down.
            .searchFocused($isFieldFocused)
            .onChange(of: navigator.searchRequests) { _, _ in
                isFieldFocused = true
            }
            // Searched for without a choice: the text is kept.
            .onSubmit(of: .search) { remember(.text(query)) }
    }

    /// The page the bar's field searches on, one spec with Linux's. A result opened is kept as a
    /// recent search; Return in the field keeps the text.
    private var widePage: some View {
        let typed = navigator.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return WidePage(title: "Search") { page, _ in
            PageTitle("Search")
                .padding(.horizontal, page.side)
            if typed.isEmpty {
                recentRows(page)
            } else {
                SearchResultsList(term: typed, page: page, remember: { chosen in remember(chosen) })
            }
        }
        .onChange(of: navigator.searchSubmits) { _, _ in
            remember(.text(navigator.searchQuery))
        }
    }

    /// The last searches, newest first, as plain rows: one chosen opens
    /// again (RecentSearchRow); one typed fills the bar's field with it,
    /// and so searches. None yet: what the field is for.
    @ViewBuilder private func recentRows(_ page: DesktopMeasures.Page) -> some View {
        if recents.isEmpty {
            PagePlainLine("Search your artists, albums, songs and playlists.")
                .padding(.horizontal, page.side)
        } else {
            HStack(alignment: .firstTextBaseline) {
                PageSectionTitle(String(localized: "Recent searches"), below: Theme.Space.s)
                Spacer(minLength: Theme.Space.m)
                Button("Clear") { clearRecents() }
                    .buttonStyle(.plain)
                    .desktopFont(Tokens.Size.body15.size)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Clear Recent Searches")
            }
            .padding(.horizontal, page.side)
            ForEach(recents, id: \.self) { term in
                Button {
                    reopen(term)
                } label: {
                    RecentSearchRow(item: term)
                        .desktopFont(Tokens.Size.body15.size)
                        // 40 a row, as Linux's; 48 with a cover.
                        .frame(maxWidth: .infinity, minHeight: term.kind == .text ? 40 : 48, alignment: .leading)
                        .contentShape(.rect)
                        // Lit 8 past the margin under the pointer, as
                        // Linux's flat button.recent.
                        .pointerHover(.row)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Remove", systemImage: "xmark", role: .destructive) {
                        forget(term)
                    }
                    .menuIcons()
                }
                .padding(.horizontal, page.side)
            }
        }
    }

    private func remember(_ item: RecentSearch) {
        let updated = RecentSearches.adding(item, to: recents)
        guard updated != recents else { return }
        recents = updated
        RecentSearches.save(updated, for: app.credentials)
    }

    private func forget(_ item: RecentSearch) {
        recents.removeAll { $0 == item }
        RecentSearches.save(recents, for: app.credentials)
    }

    private func clearRecents() {
        recents = []
        RecentSearches.save([], for: app.credentials)
    }

    /// A recent search tapped: what was typed is searched again; what was
    /// chosen opens as it did from the results, and comes to the top. One
    /// the library no longer has is searched for by its name, as Linux's.
    private func reopen(_ item: RecentSearch) {
        let route: Route?
        switch item.kind {
        case .text: route = nil
        case .song:
            // As a song result: it plays, and goes on as its station.
            if let track = library.track(id: item.id) {
                guard !player.refusesOffline(track) else { return }
                remember(RecentSearch(song: track))
                Stats.track(.stationStarted, ["seed": "track", "from": "search"])
                radio.start(.track(track.id))
                return
            }
            route = nil
        case .artist: route = library.artist(id: item.id).map(Route.artist)
        case .album: route = library.album(id: item.id).map(Route.album)
        case .playlist: route = library.playlists.first { $0.id == item.id }.map(Route.playlist)
        }
        guard let route else {
            if isWide { navigator.searchQuery = item.name } else { query = item.name }
            return
        }
        remember(item)
        navigator.open(route)
    }
}

/// A recent search's row: a chosen item's cover (an artist's round) or the
/// glass for typed text, its name, and what it is over an album's or a
/// song's artists ("Album · Fleetwood Mac"), as Linux's.
private struct RecentSearchRow: View {
    let item: RecentSearch

    private var line: String {
        let kind = switch item.kind {
        case .text: ""
        case .artist: String(localized: "Artist")
        case .album: String(localized: "Album")
        case .song: String(localized: "Song")
        case .playlist: String(localized: "Playlist")
        }
        return [kind, item.subtitle ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            switch item.kind {
            case .text:
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            case .artist:
                ArtworkView(item.artwork, size: 36, cornerRadius: 0, placeholder: "music.mic")
                    .clipShape(.circle)
            case .playlist:
                ArtworkView(item.artwork, size: 36, placeholder: "music.note.list")
            case .album, .song:
                ArtworkView(item.artwork, size: 36)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: item.name)
                    .foregroundStyle(.primary)
                if !line.isEmpty {
                    Text(verbatim: line)
                        .desktopFont(Tokens.Size.fact13.size, phone: .footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Results

private struct SearchResultsList: View {
    let term: String
    /// The wide page's measures: its sections, in the page's scroll. Nil:
    /// the iPhone's list.
    let page: DesktopMeasures.Page?
    /// The result chosen, kept as a recent search.
    let remember: (RecentSearch) -> Void

    @Environment(LibraryStore.self) private var library
    @Environment(AudioPlayer.self) private var player
    @Environment(RadioController.self) private var radio
    @Environment(Navigator.self) private var navigator
    /// This search has been counted (Stats): once, when the typing first
    /// rests, not at every letter. These results go when the field is
    /// emptied, and with them this; the next search counts again.
    @State private var isCounted = false
    /// What was found, and for which term: worked out in a task, not in
    /// the body, which ran it at every letter and again at every song
    /// ended or heart given while the results showed. A search is a pass
    /// over every name in the library, on the main actor.
    @State private var results = SearchResults()
    @State private var searched: String?

    /// What the results are made from: the term, and the library as last
    /// loaded (its songs, or its playlists).
    private struct Asked: Equatable {
        var term: String
        var loaded: Date?
        var playlists: Int
    }

    init(term: String, page: DesktopMeasures.Page? = nil, remember: @escaping (RecentSearch) -> Void) {
        self.term = term
        self.page = page
        self.remember = remember
    }

    var body: some View {
        Group {
            if let page {
                sections(results, page)
            } else {
                list(results)
                    .overlay {
                        // Not "no results" for a term not yet searched.
                        if results.isEmpty, searched == term {
                            if isFirstLoad {
                                // Nothing found because nothing is here yet, not
                                // because the library lacks it.
                                ContentUnavailableView("Loading your music", systemImage: "square.stack",
                                                       description: Text("Search finds your music once it has loaded."))
                            } else {
                                ContentUnavailableView.search(text: term)
                            }
                        }
                    }
            }
        }
        .task(id: Asked(term: term, loaded: library.lastLoaded, playlists: library.playlists.count)) {
            // The first letter at once; after it, once the typing rests.
            if searched != nil {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
            }
            // Wide, 20 of each, as Linux's; the iPhone's list as it was.
            results = page == nil ? library.search(term) : library.search(term, limit: 20)
            searched = term
        }
        // How much a search finds, in buckets; never what was typed.
        .task(id: term) {
            guard !isCounted else { return }
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            isCounted = true
            Stats.track(.searchUsed, ["results": Stats.resultCount(results.artists.count + results.albums.count + results.tracks.count + results.playlists.count)])
        }
    }

    // MARK: Wide

    /// The wide page's: each kind only when it has matches, at most 20 of
    /// each, Artists, Albums and Playlists as shelves at the page's tile,
    /// then the songs as every wide page's rows, all at the page's margin
    /// (one spec with Linux's). A result opens through the navigator, which
    /// keeps the search as it goes.
    private func sections(_ results: SearchResults, _ page: DesktopMeasures.Page) -> some View {
        let margin = page.side
        let tile = CGFloat(page.tile)
        return VStack(alignment: .leading, spacing: 0) {
            if results.isEmpty, searched == term {
                // While the library still loads, its status.
                PageEmptyLine("Nothing found for “\(term)”.")
                    .padding(.horizontal, margin)
            }
            if !results.artists.isEmpty {
                PageSectionTitle(String(localized: "Artists"))
                    .padding(.horizontal, margin)
                Shelf(items: results.artists, width: tile, margin: margin) { artist in
                    Button {
                        open(.artist(artist), RecentSearch(artist: artist))
                    } label: {
                        // Round, and the name alone, as Linux's Search.
                        WideTile(name: artist.name) {
                            ArtistAvatar(artist: artist)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu { artistMenu(artist).menuIcons() }
                }
            }
            if !results.albums.isEmpty {
                PageSectionTitle(String(localized: "Albums"))
                    .padding(.horizontal, margin)
                Shelf(items: results.albums, width: tile, margin: margin) { album in
                    Button {
                        open(.album(album), RecentSearch(album: album))
                    } label: {
                        AlbumTile(album: album)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { albumMenu(album) }
                }
            }
            if !results.playlists.isEmpty {
                PageSectionTitle(String(localized: "Playlists"))
                    .padding(.horizontal, margin)
                Shelf(items: results.playlists, width: tile, margin: margin) { playlist in
                    Button {
                        open(.playlist(playlist), RecentSearch(playlist: playlist))
                    } label: {
                        PlaylistTile(playlist: playlist)
                    }
                    .buttonStyle(.plain)
                }
            }
            if !results.tracks.isEmpty {
                // TrackRow's 64, 8 under their heading; the artist and the
                // album under the title, as Linux's.
                PageSectionTitle(String(localized: "Songs"), below: Theme.Space.s)
                    .padding(.horizontal, margin)
                PageTrackRows(tracks: results.tracks,
                              subtitle: { [$0.artistLine, $0.albumName ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") },
                              play: { track in
                    startStation(from: track)
                })
                .padding(.horizontal, margin)
            }
        }
    }

    /// A result chosen: kept as a recent search, then opened.
    private func open(_ route: Route, _ chosen: RecentSearch) {
        remember(chosen)
        navigator.open(route)
    }

    // MARK: Compact

    private func list(_ results: SearchResults) -> some View {
        List {
            if !results.artists.isEmpty {
                Section {
                    ForEach(results.artists) { artist in
                        ResultLink {
                            open(.artist(artist), RecentSearch(artist: artist))
                        } label: {
                            HStack(spacing: Theme.Space.m) {
                                ArtistAvatar(artist: artist, size: 44)
                                Text(artist.name)
                                    .lineLimit(1)
                            }
                        }
                        .contextMenu {
                            artistMenu(artist).menuIcons()
                        }
                    }
                } header: {
                    ListHeading("Artists")
                }
            }

            if !results.albums.isEmpty {
                Section {
                    ForEach(results.albums) { album in
                        ResultLink {
                            open(.album(album), RecentSearch(album: album))
                        } label: {
                            SearchAlbumRow(album: album)
                        }
                        .contextMenu {
                            albumMenu(album)
                        }
                    }
                } header: {
                    ListHeading("Albums")
                }
            }

            if !results.tracks.isEmpty {
                Section {
                    ForEach(results.tracks) { track in
                        TrackRow.standard(track)
                            .songRowClicks {
                                startStation(from: track)
                            }
                        .trackListRow()
                    }
                } header: {
                    ListHeading("Songs")
                }
            }

            if !results.playlists.isEmpty {
                Section {
                    ForEach(results.playlists) { playlist in
                        ResultLink {
                            open(.playlist(playlist), RecentSearch(playlist: playlist))
                        } label: {
                            SearchPlaylistRow(playlist: playlist)
                        }
                    }
                } header: {
                    ListHeading("Playlists")
                }
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
    }

    // MARK: Both

    private func startStation(from track: Track) {
        // Offline, a song not on the phone says why: its station would not
        // open with it.
        guard !player.refusesOffline(track) else { return }
        remember(RecentSearch(song: track))
        // The song first, then what sounds like it: the station of a song
        // opens with that song.
        Stats.track(.stationStarted, ["seed": "track", "from": "search"])
        radio.start(.track(track.id))
    }

    /// Start Radio, then the link, as an artist's tile in Artists.
    @ViewBuilder private func artistMenu(_ artist: Artist) -> some View {
        Section {
            Button("Start Radio", systemImage: "dot.radiowaves.left.and.right") {
                remember(RecentSearch(artist: artist))
                Stats.track(.stationStarted, ["seed": "artist", "from": "search"])
                radio.start(.artist(key: artist.key, name: artist.name, id: artist.id))
            }
        }
        Section {
            ShareMenuItem(item: .artist(artist))
        }
    }

    /// The one album menu every tile and row has, as Linux's albumMenu.
    private func albumMenu(_ album: Album) -> some View {
        LibraryAlbumMenu(album: album)
    }

    private var isFirstLoad: Bool {
        guard library.tracks.isEmpty else { return false }
        if case .loading = library.state { return true }
        return false
    }
}

/// A result in the iPhone's list that opens a page: a row with the
/// list's chevron, as a NavigationLink's, but a button, so the choice is
/// kept as a recent search before it opens (RecentSearches).
private struct ResultLink<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s) {
                label
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.primary)
            .contentShape(.rect)
        }
    }
}

private struct SearchAlbumRow: View {
    let album: Album

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            ArtworkView(album.artwork, size: 48, cornerRadius: Theme.Radius.artwork, sleeve: TitleSleeve.Words(album: album))
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(album.name)
                    .lineLimit(1)
                Text(verbatim: subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// "Radiohead · 2000"
    private var subtitle: String {
        var parts: [String] = []
        if !album.artistLine.isEmpty { parts.append(album.artistLine) }
        if let year = album.year { parts.append(String(year)) }
        return parts.joined(separator: " · ")
    }
}

private struct SearchPlaylistRow: View {
    let playlist: Playlist

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            ArtworkView(playlist.artwork, size: 48, cornerRadius: Theme.Radius.artwork,
                        placeholder: "music.note.list")
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(playlist.name)
                    .lineLimit(1)
                if let count = playlist.trackCount {
                    Text(count == 1 ? "1 song" : "\(count) songs")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Nothing typed

private struct SearchBrowse: View {
    let recents: [RecentSearch]
    let pick: (RecentSearch) -> Void
    let remove: (RecentSearch) -> Void
    let clear: () -> Void

    @Environment(LibraryStore.self) private var library
    @Environment(RadioController.self) private var radio

    init(recents: [RecentSearch], pick: @escaping (RecentSearch) -> Void, remove: @escaping (RecentSearch) -> Void,
         clear: @escaping () -> Void) {
        self.recents = recents
        self.pick = pick
        self.remove = remove
        self.clear = clear
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                if !recents.isEmpty {
                    recentSection
                }
                if !library.genres.isEmpty {
                    genreSection
                }
            }
            .padding(.vertical, Theme.Space.l)
        }
        .background(Theme.ground)
        .scrollDismissesKeyboard(.immediately)
        .overlay {
            if recents.isEmpty && library.genres.isEmpty {
                ContentUnavailableView {
                    Label("Search your library", systemImage: "magnifyingglass")
                } description: {
                    Text("Find artists, albums, songs and playlists on your \(library.serverKind) server.")
                }
            }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                // SectionHeader's look, with Clear where See All would be.
                Text("Recent searches")
                    .desktopFont(Tokens.Size.sectionTitle.size, design: .serif, phone: .serif(.title2))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Clear") { clear() }
                    .desktopFont(Tokens.Size.body15.size, phone: nil)
                    .accessibilityLabel("Clear Recent Searches")
            }
            .padding(.horizontal, margin)

            VStack(spacing: 0) {
                ForEach(recents, id: \.self) { term in
                    Button {
                        pick(term)
                    } label: {
                        RecentSearchRow(item: term)
                            .desktopFont(Tokens.Size.body15.size, phone: nil)
                            .padding(.vertical, Theme.Space.m)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Remove", systemImage: "xmark", role: .destructive) {
                            remove(term)
                        }
                        .menuIcons()
                    }
                    Divider()
                }
            }
            .padding(.leading, margin)
        }
    }

    private var genreSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionHeader("Genres", route: .genres)
            // Two across, as Music's categories.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.m), count: 2),
                      spacing: 0) {
                ForEach(library.genres) { genre in
                    NavigationLink(value: Route.genre(genre)) {
                        SearchGenreTile(name: genre.name)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Start Radio", systemImage: "dot.radiowaves.left.and.right") {
                            Stats.track(.stationStarted, ["seed": "genre", "from": "search"])
                            radio.start(.genre(key: genre.key, name: genre.name))
                        }
                        .menuIcons()
                    }
                }
            }
            .padding(.horizontal, margin)
        }
    }

    private var margin: CGFloat { Theme.margin }
}

/// A genre to browse: its name on the ground over a hairline, no tile
/// (tells.md, 6). No colours of its own — the accent (Copper, Glow) stays
/// the only one.
private struct SearchGenreTile: View {
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: name)
                .desktopFont(Tokens.Size.body15.size, phone: nil)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            Divider()
        }
        .contentShape(.rect)
    }
}
