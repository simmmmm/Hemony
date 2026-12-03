// Albums: the grid of covers, sorted as the listener chose (kept between
// launches), and an album's page as Music draws it — the cover large, the
// artist under it to go to them, Play and Shuffle, the album's station
// under them (as an artist's page has it), the songs by disc, how long it all is, and More by the
// artist at the end. Download in the bar puts it on the phone
// (OfflineDownloadButton); offline, a downloaded album the library has not
// indexed shows the songs it was downloaded with.
//
// In a wide window, as Linux's (04-albums, 05-album): the grid of the
// page's tiles under the title, the sort at its end; an album's cover 224
// at the left with its title at the foot, its songs numbered under a
// hairline, More by the artist in tiles.

import JukeboxKit
import SwiftUI

struct AlbumsView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.isWide) private var isWide
    @AppStorage("library.albumSort") private var sort: LibraryAlbumSort = .title
    @State private var query = ""

    var body: some View {
        if isWide {
            wide
        } else {
            compact
        }
    }

    private var wide: some View {
        let searching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let albums = searching ? library.matchingAlbums(query) : library.albums(sortedBy: sort)
        return WidePage(title: "Albums") { page, width in
            HStack(alignment: .bottom, spacing: Theme.Space.m) {
                PageTitle("Albums")
                Spacer(minLength: 0)
                // The sort at the title's end, as Linux's drop-down: the
                // one chosen and a chevron, bold 15 on a faint fill.
                Menu {
                    Picker("Sort By", selection: $sort) {
                        ForEach(LibraryAlbumSort.allCases) { option in
                            Text(Self.name(of: option)).tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    HStack(spacing: Theme.Space.s) {
                        Text(Self.name(of: sort))
                        Image(systemName: "chevron.down")
                            .desktopFont(11, weight: .bold)
                    }
                    .desktopFont(Tokens.Size.body15.size, weight: .bold)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, Theme.Space.m)
                    .frame(height: 32)
                    .background(Color.primary.opacity(0.1), in: .rect(cornerRadius: Theme.Space.s))
                    .contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Sort By")
                // The label above replaces the shown order: say it as the value.
                .accessibilityValue(Text(Self.name(of: sort)))
                .disabled(searching)
            }
            .padding(.horizontal, page.side)
            if albums.isEmpty {
                Group {
                    if searching {
                        PagePlainLine("Nothing in Albums matches “\(query)”.")
                    } else {
                        PageEmptyLine("Albums on your \(library.serverKind) server appear here.")
                    }
                }
                .padding(.horizontal, page.side)
            } else {
                LibraryAlbumGrid(albums: albums, page: page, width: width)
                    .padding(.top, Theme.Space.xl)
            }
        }
        // No find field when wide: Linux's pages have none, Search is a place.
        .refreshable { await library.refresh() }
    }

    private static func name(of sort: LibraryAlbumSort) -> LocalizedStringKey {
        switch sort {
        case .title: "Title"
        case .artist: "Artist"
        case .year: "Year"
        case .recentlyAdded: "Recently Added"
        }
    }

    private var compact: some View {
        let searching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let albums = searching ? library.matchingAlbums(query) : library.albums(sortedBy: sort)
        return ScrollView {
            LibraryAlbumGrid(albums: albums)
                .padding(.vertical, Theme.Space.l)
        }
        .navigationTitle("Albums")
        .searchable(text: $query, prompt: "Find in Albums")
        .toolbar {
            ToolbarItem(placement: .barTrailing) {
                Menu {
                    Picker("Sort By", selection: $sort) {
                        Text("Title").tag(LibraryAlbumSort.title)
                        Text("Artist").tag(LibraryAlbumSort.artist)
                        Text("Year").tag(LibraryAlbumSort.year)
                        Text("Recently Added").tag(LibraryAlbumSort.recentlyAdded)
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
            }
        }
        .overlay {
            if albums.isEmpty {
                LibraryEmptyState(query: query, emptyTitle: "No Albums", emptySymbol: "square.stack",
                                  emptyMessage: "Albums on your \(library.serverKind) server appear here.")
            }
        }
        .refreshable { await library.refresh() }
    }
}

struct AlbumDetailView: View {
    let album: Album

    init(album: Album) {
        self.album = album
    }

    @Environment(LibraryStore.self) private var library
    @Environment(AudioPlayer.self) private var player
    @Environment(OfflineStore.self) private var offline
    @Environment(\.isWide) private var isWide
    /// The album's songs from the server, for an album the library has not
    /// indexed (found by search before the library has loaded).
    @State private var fetched: [Track]?
    /// Why the server did not give them: said where the songs would be,
    /// with Try Again, as a playlist's page does (the audit's #209).
    @State private var fetchError: String?
    @State private var isConfirmingRemoval = false
    /// The versions turned off in the filter (LibraryVersionMenu); none is all.
    @State private var off: Set<TrackVersion> = []

    var body: some View {
        let shown = library.album(id: album.id) ?? album
        let found = shownSongs()
        let all = found.tracks
        let kinds = TrackVersion.kinds(of: all)
        // Play, Shuffle, the rows and the counts take the version's songs,
        // in the album's order; the download and the "…" the whole album.
        let tracks = TrackVersion.tracks(all, without: off)
        let isLoading = found.isLoading
        let discs = Self.splitIntoDiscs(tracks)
        // The file's own numbers, from the whole album, so a version's
        // songs keep theirs (AlbumNumbers).
        let numbers = AlbumNumbers.of(all)
        let moreBy = isLoading ? nil : moreByArtist(shown)

        Group {
            if isWide {
                wide(shown, all: all, kinds: kinds, tracks: tracks, discs: discs, numbers: numbers,
                     isLoading: isLoading, moreBy: moreBy)
            } else {
                compact(shown, kinds: kinds, tracks: tracks, discs: discs, numbers: numbers, isLoading: isLoading, moreBy: moreBy)
            }
        }
        .environment(\.hidesVersion, TrackVersion.only(kinds, without: off) != nil)
        // Its own songs' titles lead nowhere new here (NameLinks).
        .environment(\.pageItemID, album.id)
        // Albums lights in the sidebar, wherever it was opened from (LitPlace).
        .lightsPlace(.library(.albums))
        // Kinds no song has any more are forgotten; none left on is all.
        .onChange(of: kinds) {
            off = off.filter(kinds.contains)
            if kinds.allSatisfy(off.contains) { off = [] }
        }
        .toolbar {
            // Not when the server does not let this account download,
            // unless the album is on the phone already, to remove it. Wide,
            // in the head's row.
            if !isWide && offline.offersDownload(for: .album(album.id)) {
                ToolbarItem(placement: .barTrailing) {
                    OfflineDownloadButton(collection: OfflineCollection(album: shown, tracks: all),
                                          isConfirmingRemoval: $isConfirmingRemoval)
                }
            }
            // Wide, the head has its own "…".
            if !isWide {
                ToolbarItem(placement: .barTrailing) {
                    Menu {
                        LibraryAlbumMenu(album: shown, tracks: all, onPage: true)
                    } label: {
                        Label("More", systemImage: "ellipsis")
                    }
                }
            }
        }
        .offlineRemovalDialog($isConfirmingRemoval, for: .album(album.id), name: shown.name)
        .task(id: album.id) { await fetchIfNeeded() }
    }

    /// Linux's album page (05-album): the head, a hairline, the songs
    /// numbered (a guest artist after the title), then More by the artist
    /// in tiles. "Disc 2" over a second disc's songs.
    private func wide(_ shown: Album, all: [Track], kinds: [TrackVersion], tracks: [Track], discs: [Disc],
                      numbers: [ItemID: Int], isLoading: Bool, moreBy: Artist?) -> some View {
        WidePage(title: shown.name, hasHead: true) { page, _ in
            PageHead(page: page, title: shown.name, lead: shown.artistLine,
                     leadArtists: shown.artists, facts: player.notCounted.fact(Self.facts(shown, tracks: tracks), .album, shown.id)) { size in
                ArtworkView(shown.artwork, size: size, sleeve: TitleSleeve.Words(album: shown))
            } actions: {
                PagePlayButtons(play: { play(tracks, from: 0, album: shown, shuffled: false) },
                                shuffle: { play(tracks, from: 0, album: shown, shuffled: true) })
                    .disabled(tracks.isEmpty)
                // Then squares of one kind: the filter, the download, the
                // heart, the "…", as Linux's head.
                HStack(spacing: Theme.Space.s) {
                    if !kinds.isEmpty {
                        LibraryVersionMenu(kinds: kinds, off: $off)
                    }
                    if offline.offersDownload(for: .album(shown.id)) {
                        OfflineDownloadButton(collection: OfflineCollection(album: shown, tracks: all),
                                              isConfirmingRemoval: $isConfirmingRemoval, inHead: true)
                    }
                    HeartButton(item: .album(shown.id))
                    MoreMenu {
                        LibraryAlbumMenu(album: shown, tracks: all, onPage: true)
                    }
                }
            }
            PageRule(page: page)
            Group {
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else if let fetchError, all.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        PagePlainLine("\(fetchError)")
                        WordButton("Try Again") { tryAgain() }
                    }
                } else {
                    ForEach(discs) { disc in
                        if discs.count > 1 {
                            PageSectionTitle("Disc \(disc.number)",
                                             above: disc.id == discs.first?.id ? 0 : Theme.Space.xl,
                                             below: Theme.Space.s)
                        }
                        // Only the guests after a title ("June Hollow" on a
                        // Willow & Pine album), Linux's rule.
                        PageTrackRows(tracks: disc.tracks, numbers: numbers,
                                      subtitle: { UpNextList.guests($0, besides: shown.artists.map(\.name).joined(separator: "; ")) },
                                      play: { track in
                                          let i = tracks.firstIndex(where: { $0.id == track.id }) ?? 0
                                          play(tracks, from: i, album: shown, shuffled: false)
                                      })
                    }
                }
            }
            .padding(.horizontal, page.side)
            if let artist = moreBy {
                let others = library.albums(by: artist).filter { $0.id != shown.id }
                if !others.isEmpty {
                    PageSectionTitle("More by \(artist.name)")
                        .padding(.horizontal, page.side)
                    Shelf(items: others, width: CGFloat(page.tile), margin: page.side) { other in
                        LibraryAlbumLink(album: other, showsArtist: false)
                    }
                }
            }
        }
    }

    private func compact(_ shown: Album, kinds: [TrackVersion], tracks: [Track], discs: [Disc], numbers: [ItemID: Int],
                         isLoading: Bool, moreBy: Artist?) -> some View {
        List {
            Group {
                header(shown, kinds: kinds, tracks: tracks)
                    .listRowInsets(EdgeInsets(top: Theme.Space.l, leading: Theme.margin,
                                              bottom: Theme.Space.l, trailing: Theme.margin))
                    .listRowSeparator(.hidden)

                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowSeparator(.hidden)
                } else if let fetchError, tracks.isEmpty {
                    ContentUnavailableView {
                        Label("Could not load the album", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(fetchError)
                    } actions: {
                        Button("Try Again") { tryAgain() }
                    }
                    .listRowSeparator(.hidden)
                } else if discs.count > 1 {
                    ForEach(discs) { disc in
                        Section {
                            ForEach(disc.tracks) { track in
                                row(track, in: tracks, numbers: numbers, album: shown)
                            }
                            // In a Section: not left to the Group's.
                            .groundRow()
                        } header: {
                            ListHeading("Disc \(disc.number)")
                                .groundHeader()
                        }
                    }
                } else {
                    ForEach(tracks) { track in
                        row(track, in: tracks, numbers: numbers, album: shown)
                    }
                }

                if !tracks.isEmpty {
                    footer(shown, tracks: tracks)
                        .listRowSeparator(.hidden)
                }

                if let artist = moreBy {
                    NavigationLink(value: Route.artist(artist)) {
                        HStack(spacing: Theme.Space.m) {
                            ArtistAvatar(artist: artist, size: 44)
                            Text("More by \(artist.name)")
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .listRowSeparator(.hidden, edges: .top)
                }
            }
            .groundRow()
        }
        .listStyle(.plain)
        .pageGround()
        .libraryScrolledTitle(shown.name)
    }

    private func header(_ shown: Album, kinds: [TrackVersion], tracks: [Track]) -> some View {
        VStack(spacing: Theme.Space.s) {
            ArtworkView(shown.artwork, size: 260, sleeve: TitleSleeve.Words(album: shown))
                .padding(.bottom, Theme.Space.m)
            Text(shown.name)
                .font(.serif(.title))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if !shown.artistLine.isEmpty {
                // Plain, as wide and Linux show it, each artist still a
                // link.
                ArtistWords(shown.artistLine, artists: shown.artists)
                    .font(.title3)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            if let detail = Self.detailLine(shown) {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            // Start Radio is in the "…" above. The version filter right
            // after Shuffle.
            HStack(spacing: Theme.Space.s) {
                PagePlayButtons(play: { play(tracks, from: 0, album: shown, shuffled: false) },
                                shuffle: { play(tracks, from: 0, album: shown, shuffled: true) })
                    .disabled(tracks.isEmpty)
                if !kinds.isEmpty {
                    LibraryVersionMenu(kinds: kinds, off: $off)
                        .frame(height: 36)
                }
            }
            .padding(.top, Theme.Space.m)
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ track: Track, in tracks: [Track], numbers: [ItemID: Int], album shown: Album) -> some View {
        // The file's own number on its disc (AlbumNumbers).
        TrackRow(track, leading: .number(numbers[track.id]), subtitle: Self.subtitle(of: track, on: shown))
            .songRowClicks {
                guard !player.refusesOffline(track) else { return }
                let i = tracks.firstIndex(where: { $0.id == track.id }) ?? 0
                play(tracks, from: i, album: shown, shuffled: false)
            }
            .trackListRow()
    }

    private func footer(_ shown: Album, tracks: [Track]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            if let year = shown.year {
                Text(String(year))
            }
            Text(player.notCounted.fact(LibraryText.summary(count: tracks.count,
                                                            duration: LibraryText.totalDuration(tracks)),
                                        .album, shown.id))
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Theme.Space.s)
    }

    private func play(_ tracks: [Track], from index: Int, album shown: Album, shuffled: Bool) {
        guard !tracks.isEmpty else { return }
        player.play(tracks, startingAt: index, context: QueueContext(.album(shown.id), title: shown.name),
                    shuffled: shuffled)
    }

    /// The album artist, for More by at the end, when the library has them;
    /// not Various Artists, whose page is every compilation at once.
    private func moreByArtist(_ shown: Album) -> Artist? {
        guard let ref = shown.primaryArtist, let artist = library.artist(ref),
              artist.key != NameKey.artist("Various Artists") else { return nil }
        return artist
    }

    /// The album's songs: the library's; else those the server gave this
    /// page; else, offline, those it was downloaded with. Loading while none
    /// of them is there yet.
    private func shownSongs() -> (tracks: [Track], isLoading: Bool) {
        let own = library.tracks(inAlbum: album.id)
        if !own.isEmpty { return (own, false) }
        if let fetched, !fetched.isEmpty { return (fetched, false) }
        let saved = offline.collection(for: .album(album.id))?.tracks ?? []
        if !saved.isEmpty { return (saved, false) }
        return (fetched ?? [], fetched == nil && fetchError == nil)
    }

    private func tryAgain() {
        fetchError = nil
        Task { await fetchIfNeeded() }
    }

    private func fetchIfNeeded() async {
        guard library.tracks(inAlbum: album.id).isEmpty, fetched == nil else { return }
        guard let server = library.server else {
            fetched = []
            return
        }
        do {
            let tracks = try await server.albumTracks(albumID: album.id)
            fetched = tracks.sorted(by: LibraryIndex.inDiscOrder)
            fetchError = nil
        } catch {
            // Cancelled (the page left before the server answered): still
            // nil, so the page asks again when it comes back.
            guard !Task.isCancelled else { return }
            // Still nil too, so Try Again (or the page shown again) asks.
            fetchError = error.localizedDescription
        }
    }

    /// "1985 · Classical · 7 songs, 27 min": the year, the first genre
    /// (a joined tag split), the songs and how long, as Linux's head says it.
    private static func facts(_ album: Album, tracks: [Track]) -> String {
        var parts: [String] = []
        if let year = album.year { parts.append(String(year)) }
        if let genre = LibraryIndex.genreNames(album.genres).first { parts.append(genre) }
        if !tracks.isEmpty {
            parts.append(LibraryText.length(count: tracks.count, duration: LibraryText.totalDuration(tracks)))
        }
        return parts.joined(separator: " · ")
    }

    /// "Rock, Shoegaze · 1997": the album's genres, a joined tag split as
    /// Genres lists them (two at most), and its year, when known.
    private static func detailLine(_ album: Album) -> String? {
        var parts: [String] = []
        let genres = LibraryIndex.genreNames(album.genres).prefix(2)
        if !genres.isEmpty { parts.append(genres.joined(separator: ", ")) }
        if let year = album.year { parts.append(String(year)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// A song's artists only when they are not the album's (a guest, a
    /// compilation), as Music shows them.
    private static func subtitle(of track: Track, on album: Album) -> String? {
        let trackKeys = Set(track.artists.map(\.key))
        guard !trackKeys.isEmpty, trackKeys != Set(album.artists.map(\.key)) else { return nil }
        return track.artistLine
    }

    private static func splitIntoDiscs(_ tracks: [Track]) -> [Disc] {
        var result: [Disc] = []
        for track in tracks {
            let number = track.discNumber ?? 1
            if let last = result.indices.last, result[last].number == number {
                result[last].tracks.append(track)
            } else {
                result.append(Disc(number: number, tracks: [track]))
            }
        }
        return result
    }

    private struct Disc: Identifiable {
        let number: Int
        var tracks: [Track]
        var id: Int { number }
    }
}
