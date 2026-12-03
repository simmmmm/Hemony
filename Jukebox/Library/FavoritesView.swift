// Favorites: the songs, albums and artists the listener has hearted, in
// Jellyfin (so every Jellyfin app shares them), one kind at a time. Spelled
// as Apple's Music spells it, "Favorite", in every string the listener sees.
//
// In a wide window, as Linux's: one page, the artists and the albums in
// shelves of tiles and the songs in rows, under one title.

import JukeboxKit
import SwiftUI

struct FavoritesView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(AudioPlayer.self) private var player
    @AppStorage("library.favoritesKind") private var kind: LibraryFavoritesKind = .songs
    @Environment(\.isWide) private var isWide

    var body: some View {
        if isWide {
            wide
        } else {
            compact
        }
    }

    /// Linux's Favorites: Artists, Albums and Songs, each under its heading
    /// when there is any; one line when there is none.
    private var wide: some View {
        let artists = library.favoriteArtists
        let albums = library.favoriteAlbums
        let tracks = library.favoriteTracks
        return WidePage(title: "Favorites") { page, _ in
            PageTitle("Favorites")
                .padding(.horizontal, page.side)
            if artists.isEmpty && albums.isEmpty && tracks.isEmpty {
                PageEmptyLine(LocalizedStringKey(Self.emptyWords))
                    .padding(.horizontal, page.side)
            }
            if !artists.isEmpty {
                PageSectionTitle(String(localized: "Artists"))
                    .padding(.horizontal, page.side)
                Shelf(items: artists, width: CGFloat(page.tile), margin: page.side) { artist in
                    NavigationLink(value: Route.artist(artist)) {
                        ArtistTile(artist: artist)
                    }
                    .buttonStyle(.plain)
                }
            }
            if !albums.isEmpty {
                PageSectionTitle(String(localized: "Albums"))
                    .padding(.horizontal, page.side)
                Shelf(items: albums, width: CGFloat(page.tile), margin: page.side) { album in
                    LibraryAlbumLink(album: album)
                }
            }
            if !tracks.isEmpty {
                Group {
                    PageSectionTitle(String(localized: "Songs"), below: Theme.Space.s)
                    PageTrackRows(tracks: tracks, play: { track in
                        let i = tracks.firstIndex(where: { $0.id == track.id }) ?? 0
                        player.play(tracks, startingAt: i, context: context)
                    })
                }
                .padding(.horizontal, page.side)
            }
        }
        .refreshable { await library.refresh() }
    }

    private var compact: some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                Picker("Show", selection: $kind) {
                    Text("Songs").tag(LibraryFavoritesKind.songs)
                    Text("Albums").tag(LibraryFavoritesKind.albums)
                    Text("Artists").tag(LibraryFavoritesKind.artists)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Theme.margin)
                .padding(.vertical, Theme.Space.s)
                .background(.bar)
            }
            .navigationTitle("Favorites")
            .refreshable { await library.refresh() }
    }

    @ViewBuilder
    private var content: some View {
        switch kind {
        case .songs: songs
        case .albums: albums
        case .artists: artists
        }
    }

    private var songs: some View {
        let favorites = library.favoriteTracks
        return List {
            if favorites.isEmpty {
                emptyRow
            } else {
                Button {
                    player.play(favorites, context: context, shuffled: true)
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                        .font(.body.weight(.semibold))
                }
            }
            ForEach(favorites) { track in
                TrackRow.standard(track)
                    .songRowClicks {
                        guard !player.refusesOffline(track) else { return }
                        let i = favorites.firstIndex(where: { $0.id == track.id }) ?? 0
                        player.play(favorites, startingAt: i, context: context)
                    }
                .trackListRow()
            }
        }
        .listStyle(.plain)
    }

    private var albums: some View {
        let favorites = library.favoriteAlbums
        return ScrollView {
            if favorites.isEmpty {
                EmptyLine(Self.emptyWords)
                    .padding(.horizontal, Theme.margin)
            }
            LibraryAlbumGrid(albums: favorites)
                .padding(.vertical, Theme.Space.l)
        }
    }

    private var artists: some View {
        let favorites = library.favoriteArtists
        return List {
            if favorites.isEmpty {
                emptyRow
            }
            ForEach(favorites) { artist in
                NavigationLink(value: Route.artist(artist)) {
                    LibraryArtistRow(artist: artist)
                }
            }
        }
        .listStyle(.plain)
    }

    /// Nothing hearted: Linux's one line, on the margin where the rows
    /// would start, not a notice in the middle.
    private static let emptyWords = "Mark a song, album or artist with ♡ and it appears here."

    private var emptyRow: some View {
        EmptyLine(Self.emptyWords)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private var context: QueueContext {
        QueueContext(.favorites, title: String(localized: "Favorite Songs"))
    }
}

/// Which favourites are shown, kept between launches.
nonisolated enum LibraryFavoritesKind: String, CaseIterable, Sendable {
    case songs
    case albums
    case artists
}
