// Add Songs, from a playlist's page: a playlist was a dead end without it —
// made with New Playlist…, it could only be filled from other screens'
// menus, one album or song at a time. The library's songs by title, or what
// the search finds (ranked as Songs' filter ranks it); a tap on a row (its +)
// adds the song at the end of the playlist and turns the + into a
// checkmark; Done closes. The songs the playlist already has are checked
// from the start: Jellyfin 12.4 keeps a song added twice, so a second +
// by mistake would put it in twice.

import JukeboxKit
import SwiftUI

struct LibraryAddSongsSheet: View {
    let playlist: Playlist
    /// The songs in the playlist when the sheet opened.
    let songsInPlaylist: Set<ItemID>

    init(playlist: Playlist, songsInPlaylist: Set<ItemID>) {
        self.playlist = playlist
        self.songsInPlaylist = songsInPlaylist
    }

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isWide) private var isWide
    @State private var query = ""
    /// What the search found (findsSongs); the whole list till then.
    @State private var found: SongsFound?
    /// Added while the sheet is open.
    @State private var added: Set<ItemID> = []
    /// On their way to the server.
    @State private var adding: Set<ItemID> = []
    @State private var errorMessage: String?

    var body: some View {
        // Every match, as Songs' filter (SongsView).
        let filtered = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : found
        let shown = filtered?.tracks ?? library.songsByTitle
        NavigationStack {
            List {
                ForEach(shown) { track in
                    LibraryAddSongRow(track: track, state: state(of: track)) {
                        add(track)
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Add Songs")
            .inlineTitle()
            // Always showing: finding the song is what the sheet is for.
            .searchable(text: $query, placement: .alwaysShown,
                        prompt: "Find in Songs")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .overlay {
                if shown.isEmpty {
                    LibraryEmptyState(query: filtered?.term ?? "", emptyTitle: "No Songs", emptySymbol: "music.note",
                                      emptyMessage: "Songs on your \(library.serverKind) server appear here.")
                }
            }
            .sensoryFeedback(.success, trigger: added)
            .libraryErrorAlert("Could Not Add to the Playlist", message: $errorMessage)
        }
        .findsSongs(query, found: $found)
        // A Mac's sheet is only as big as its list asks: room for the list.
        .frame(minWidth: isWide ? 480 : nil, minHeight: isWide ? 560 : nil)
    }

    private func state(of track: Track) -> LibraryAddSongState {
        if added.contains(track.id) || songsInPlaylist.contains(track.id) { return .added }
        if adding.contains(track.id) { return .adding }
        return .add
    }

    private func add(_ track: Track) {
        guard case .add = state(of: track) else { return }
        adding.insert(track.id)
        Task {
            do {
                let leftOut = try await library.add([track], to: playlist)
                // No copy on the playlist's server: left out, and said
                // (docs/MULTI-SERVER.md, section 5).
                if leftOut > 0, let name = library.accountNames(of: playlist.id).first {
                    errorMessage = String(localized: "1 song isn’t on \(name), so it was left out.")
                } else {
                    added.insert(track.id)
                }
                Stats.track(.playlistSongsAdded, ["from": "add_songs"])
            } catch {
                errorMessage = error.localizedDescription
            }
            adding.remove(track.id)
        }
    }
}

private enum LibraryAddSongState {
    case add
    case adding
    case added
}

/// A song in Add Songs: cover, title, artist, and at the end the + that
/// becomes a spinner while the server adds it, then a checkmark. The whole
/// row is the button, so the target is the row rather than the small glyph;
/// not a TrackRow, whose menu (Go to Album…) would open pages behind the
/// sheet.
private struct LibraryAddSongRow: View {
    let track: Track
    let state: LibraryAddSongState
    let add: () -> Void

    var body: some View {
        Button(action: add) {
            HStack(spacing: Theme.Space.m) {
                ArtworkView(track.artwork, size: 48, cornerRadius: Theme.Radius.artwork, sleeve: TitleSleeve.Words(track: track))
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(track.name)
                        .desktopFont(Tokens.Size.body15.size, phone: nil)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if !track.artistLine.isEmpty {
                        Text(track.artistLine)
                            .desktopFont(Tokens.Size.fact13.size, phone: .subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                mark
                    .frame(width: 32, height: 32)
            }
            .contentShape(.rect)
        }
    }

    @ViewBuilder
    private var mark: some View {
        switch state {
        case .add:
            Image(systemName: "plus.circle")
                .desktopFont(Tokens.Size.panelHead.size, phone: .title2)
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("Add")
        case .adding:
            ProgressView()
        case .added:
            Image(systemName: "checkmark.circle.fill")
                .desktopFont(Tokens.Size.panelHead.size, phone: .title2)
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("Added")
        }
    }
}
