// Names that lead somewhere: wherever an artist's name stands it opens the
// artist, and a song's title opens its album, the same everywhere.
// Quiet, as the words around them: their font and ink,
// no tint, no underline at rest; under the pointer or with the keys an
// underline, and on the Mac the hand. One helper, so every place looks and
// reads the same; Linux has its own (Linux/App), docs/design/SYSTEM.md the
// list of places. A row that plays on a tap still plays: only the name
// itself is the link.

import JukeboxKit
import SwiftUI

extension EnvironmentValues {
    /// The album or artist whose own page this is: a name of it there
    /// would lead nowhere new, so it stays words.
    @Entry var pageItemID: ItemID? = nil
    /// Told when the pointer is over a link: the player bar's song keeps
    /// its own light off then, as the link is a target of its own.
    @Entry var nameLinkHover: Binding<Bool>? = nil
}

/// One name as a link. VoiceOver reads `spoken` ("Artist, Hania Rani").
struct NameLink: View {
    let text: String
    let spoken: Text
    let action: () -> Void

    @Environment(\.nameLinkHover) private var nameLinkHover
    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    // Spelled out: the private state would make the memberwise one private.
    init(text: String, spoken: Text, action: @escaping () -> Void) {
        self.text = text
        self.spoken = spoken
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(verbatim: text)
                .underline(isHovered || isFocused)
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .onHover { inside in
            isHovered = inside
            nameLinkHover?.wrappedValue = inside
        }
        #if os(macOS)
        .pointerStyle(.link)
        #endif
        .accessibilityLabel(spoken)
    }
}

/// A song's title, opening its album when the library has it and this is
/// not the album's own page; else the title as words.
struct TitleLink: View {
    let track: Track
    /// The words shown, when not the song's full name (a version's marker
    /// left out under its filter).
    var text: String?

    @Environment(LibraryStore.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(\.pageItemID) private var pageItemID

    var body: some View {
        let words = text ?? track.name
        if let id = track.albumID, id != pageItemID, let album = library.album(id: id) {
            NameLink(text: words, spoken: Text(verbatim: words)) {
                navigator.open(.album(album))
            }
            .accessibilityHint(Text("Opens \(album.name)"))
        } else {
            Text(verbatim: words)
                .allowsHitTesting(false)
        }
    }
}

/// A line of words with every artist in it its own link: "Hania Rani,
/// Dobrawa Czocher", a song's guests on its album's page, "Artist ·
/// Album", where the album's name opens the album, as on Linux. The rest
/// stays words. A name the library does not know, or the item of this
/// page, stays words too.
struct ArtistWords: View {
    let line: String
    /// Who and what may be named in it: a song's or an album's artists, a
    /// song's album.
    private let leads: [(String, Lead)]

    @Environment(LibraryStore.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(\.pageItemID) private var pageItemID

    private enum Lead {
        case artist(ArtistRef)
        case album(ItemID)
    }

    init(_ line: String, artists: [ArtistRef]) {
        self.line = line
        leads = artists.map { ($0.name, .artist($0)) }
    }

    /// A line about a song: its performers, its album artist and its album
    /// may be in it.
    init(_ line: String, of track: Track) {
        self.line = line
        let artists = track.artists + [track.albumArtist].compactMap { $0 }
        var leads: [(String, Lead)] = artists.map { ($0.name, .artist($0)) }
        if let id = track.albumID, let name = track.albumName { leads.append((name, .album(id))) }
        self.leads = leads
    }

    /// A song's performers, as its `artistLine` names them.
    init(track: Track) {
        self.init(track.artistLine, of: track)
    }

    var body: some View {
        // Each name a joined tag holds ("Blue Room Trio; MC Polder") is
        // an artist of its own, by its name.
        // A tag the library does not know as a whole ("Justice, Tame
        // Impala, SZA") leads by each of its names it does know, as Linux's.
        let known: [(String, Lead)] = leads.flatMap { name, lead -> [(String, Lead)] in
            guard case let .artist(ref) = lead, library.artist(ref) == nil else { return [(name, lead)] }
            return NamesInLine.names(in: name)
                .filter { library.artist(ArtistRef(id: nil, name: $0)) != nil }
                .map { ($0, Lead.artist(ArtistRef(id: nil, name: $0))) }
        }
        let pieces = NamesInLine.pieces(line, known, part: { name in
            library.artist(ArtistRef(id: nil, name: name)) == nil ? nil : Lead.artist(ArtistRef(id: nil, name: name))
        })
        HStack(spacing: 0) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                if let destination = destination(of: piece.lead, named: piece.text) {
                    NameLink(text: piece.text, spoken: destination.spoken, action: destination.open)
                } else {
                    // A click on mere words goes to what is under them:
                    // the row that plays, the bar's song.
                    Text(verbatim: piece.text)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    /// Where a name leads: nowhere when the library does not know it, or
    /// on its own page.
    private func destination(of lead: Lead?, named name: String) -> (spoken: Text, open: () -> Void)? {
        switch lead {
        case let .artist(ref)?:
            guard let artist = library.artist(ref), artist.id != pageItemID else { return nil }
            return (Text("Artist, \(name)"), { navigator.open(.artist(artist)) })
        case let .album(id)?:
            guard id != pageItemID, let album = library.album(id: id) else { return nil }
            return (Text("Album, \(name)"), { navigator.open(.album(album)) })
        case nil:
            return nil
        }
    }
}
