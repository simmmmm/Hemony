// Songs: every track by title in letter sections, Shuffle All at the top, and a filter that
// ranks what it finds as search does. A tap plays the list as it is shown,
// from that song on.
//
// In a wide window, as Linux's (07-songs): the title, how many, Shuffle as a
// word, then the rows with their covers and lengths.

import JukeboxKit
import SwiftUI

struct SongsView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(AudioPlayer.self) private var player
    @Environment(\.isWide) private var isWide
    @State private var query = ""
    /// What the filter found (findsSongs): nil until the first letter's
    /// matches are in, and the whole list shows till then.
    @State private var found: SongsFound?

    var body: some View {
        Group {
            if isWide {
                wide
            } else {
                compact
            }
        }
        .findsSongs(query, found: $found)
    }

    /// The matches to show; nil with nothing typed, at once.
    private var filtered: SongsFound? {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : found
    }

    private var wide: some View {
        let filtered = self.filtered
        let searching = filtered != nil
        // Every match, not search's first 500: the rows are lazy, and
        // Shuffle These plays all that the filter found.
        let shown = filtered?.tracks ?? library.songsByTitle
        return WidePage(title: "Songs") { page, _ in
            Group {
                PageTitle("Songs", fact: shown.isEmpty ? nil : LibraryText.songs(shown.count))
                if shown.isEmpty {
                    if let filtered {
                        PagePlainLine("Nothing in Songs matches “\(filtered.term)”.")
                    } else {
                        PageEmptyLine("Songs on your \(library.serverKind) server appear here.")
                    }
                } else {
                    // The quiet Shuffle of a playlist's head, not a word that
                    // read as a stray button on the Mac.
                    Button(searching ? "Shuffle These" : "Shuffle") {
                        player.play(shown, context: context(searching: searching), shuffled: true)
                    }
                    .buttonStyle(.quietAction)
                    .padding(.top, Theme.Space.m)
                    PageTrackRows(tracks: shown, play: { track in
                        let i = shown.firstIndex(where: { $0.id == track.id }) ?? 0
                        player.play(shown, startingAt: i, context: context(searching: searching))
                    })
                    .padding(.top, Theme.Space.xl)
                }
            }
            .padding(.horizontal, page.side)
        }
        // No find field when wide: Linux's pages have none, Search is a place.
        .refreshable { await library.refresh() }
    }

    private var compact: some View {
        let filtered = self.filtered
        let searching = filtered != nil
        // By letter, as Artists, with the index at the side to scrub; a
        // search's matches flat, best first. A tap plays them in this
        // order. The letters are made once a load (LibraryIndex): a long
        // library has tens of thousands of titles.
        let sections: [LibraryLetterSection<Track>] = searching ? []
            : library.songSections.map { LibraryLetterSection(letter: $0.letter, items: $0.tracks) }
        let shown = filtered?.tracks ?? []
        let isEmpty = shown.isEmpty && sections.isEmpty
        // The list as it is shown, "#" last, joined only when it is played.
        let queue = { searching ? shown : sections.flatMap(\.items) }
        return List {
            Group {
                // None: Linux's line where the rows would start, as the wide
                // page's; the library loading, or not loaded, keeps its status.
                if isEmpty && !searching && settled {
                    EmptyLine("Songs on your \(library.serverKind) server appear here.")
                        .listRowSeparator(.hidden)
                }
                if !isEmpty {
                    Button {
                        player.play(queue(), context: context(searching: searching), shuffled: true)
                    } label: {
                        Label(searching ? "Shuffle These" : "Shuffle All", systemImage: "shuffle")
                            .font(.body.weight(.semibold))
                    }
                }
                if searching {
                    rows(shown, queue: queue, searching: true)
                }
            }
            .groundRow()
            ForEach(sections) { section in
                Section {
                    rows(section.items, queue: queue, searching: false)
                } header: {
                    ListHeading(section.letter)
                        .groundHeader()
                }
                .indexLetter(section.letter)
            }
        }
        .listStyle(.plain)
        .pageGround()
        .showsLetterIndex()
        .navigationTitle("Songs")
        .searchable(text: $query, prompt: "Find in Songs")
        .overlay {
            if isEmpty && (searching || !settled) {
                LibraryEmptyState(query: filtered?.term ?? "")
            }
        }
        .refreshable { await library.refresh() }
    }

    /// Songs' rows; a tap plays `queue`, the list as it is shown, from
    /// that song on.
    private func rows(_ tracks: [Track], queue: @escaping () -> [Track], searching: Bool) -> some View {
        ForEach(tracks) { track in
            TrackRow.standard(track)
                .songRowClicks {
                    // Offline, a song not on the phone says why rather than play.
                    guard !player.refusesOffline(track) else { return }
                    let all = queue()
                    let i = all.firstIndex(where: { $0.id == track.id }) ?? 0
                    player.play(all, startingAt: i, context: context(searching: searching))
                }
            .trackListRow()
        }
        .groundRow()
    }

    /// Loaded, or loaded with nothing: not loading and not failed.
    private var settled: Bool {
        library.state == .loaded || library.state == .empty
    }

    private func context(searching: Bool) -> QueueContext {
        searching ? QueueContext(.search, title: filtered?.term ?? "") : QueueContext(.songs, title: "Songs")
    }
}
