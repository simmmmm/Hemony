// On Your Hemony (first Your Year) on the iPhone, the iPad and the Mac:
// This Week, This Month or This Year in the system's segmented control, the
// period in serif as on a sleeve, the minutes and plays as a fact, where
// they come from, its days or months as bars, the artist and the song it
// was most, then the songs, artists, albums and genres it was made of.
// By week, month or year, and not styled like Spotify's: rows on the
// ground, no cards. A page of the library's
// (Route.yourYear): a row in the iPhone's Library, a place in the wide
// window's sidebar, the Mac's Account › On Your Hemony. The music is
// content, not a setting. YourYearLoader has the
// sources and the words. Linux's is YourYearPage, in its sidebar and
// primary menu.

import JukeboxKit
import SwiftUI

struct YourYearView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(HistoryStore.self) private var history
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    /// Compact: the iPhone, where names are plain words, as its rows.
    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }
    @State private var period = YourYearLoader.firstPeriod
    @State private var made: YourYear?

    var body: some View {
        content
            .navigationTitle(YourYearLoader.title)
            .lightsPlace(.library(.yourYear))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            // Each time it shows and each period chosen: a page kept in the
            // sidebar's stack would otherwise keep the morning's week all
            // day. A period chosen again before the last came in wins.
            .task(id: period) {
                let loaded = await YourYearLoader.load(period: period, server: app.server,
                                                       history: history.history, library: library)
                if !Task.isCancelled { made = loaded }
            }
    }

    @ViewBuilder private var content: some View {
        if let made {
            // A grouped form, so every client has the same structure: the
            // head in its section with the source under it, then the
            // groups, as the iPhone's inset list draws them and Linux's
            // boxed groups do. A List on the Mac drew no sections at all.
            Form {
                // On the ground above the head's section, not in it and not
                // in a bar over the page: where Linux's page has its linked
                // buttons.
                Section {
                    Picker("Period", selection: $period) {
                        ForEach(YourYear.Period.allCases, id: \.self) { period in
                            Text(verbatim: YourYearLoader.name(period)).tag(period)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    VStack(alignment: .leading, spacing: Theme.Space.s) {
                        Text(verbatim: YourYearLoader.heading(made))
                            .font(.serif(.largeTitle))
                        // Nothing played: the head as Linux's, its facts the
                        // one line, not a status page.
                        Text(made.isEmpty ? String(localized: "Nothing played yet") : YourYearLoader.facts(made))
                            .foregroundStyle(.secondary)
                        SpreadBars(minutes: made.spread, labels: YourYearLoader.spreadLabels(made),
                                   names: YourYearLoader.spreadNames(made),
                                   name: YourYearLoader.spreadName(made))
                            .padding(.top, Theme.Space.m)
                    }
                    .padding(.vertical, Theme.Space.s)
                } footer: {
                    Text(YourYearLoader.source(made))
                }
                if let artist = made.artists.first, let song = made.songs.first {
                    // The artist and the song it was most, larger than the
                    // lists' rows, each with its cover (an artist's is its
                    // most played song's, as YourYear keeps it).
                    Section("Most played") {
                        top(artist, kind: .artist, line: YourYearLoader.plays(artist))
                        top(song, kind: .song, line: [song.detail, YourYearLoader.plays(song)].compactMap { $0 }.joined(separator: " · "))
                    }
                }
                entries("Songs", made.songs, kind: .song, artwork: true)
                entries("Artists", made.artists, kind: .artist, artwork: false)
                entries("Albums", made.albums, kind: .album, artwork: true)
                entries("Genres", made.genres, kind: .genre, artwork: false)
            }
            .formStyle(.grouped)
        } else {
            ProgressView()
        }
    }

    /// What an entry is: its name and its artist lead where they would
    /// anywhere else (NameLinks).
    private enum Kind { case song, artist, album, genre }

    private func top(_ entry: YourYear.Entry, kind: Kind, line: String) -> some View {
        HStack(spacing: Theme.Space.m) {
            ArtworkView(entry.track?.artwork, size: 64, sleeve: entry.track.map(TitleSleeve.Words.init(track:)))
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                name(entry, kind: kind)
                    .font(.serif(.title2))
                    .lineLimit(2)
                words(line, of: entry)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, Theme.Space.xs)
    }

    /// A song's title opens its album, an album's name the album, an
    /// artist's name the artist; a genre's stays words.
    @ViewBuilder private func name(_ entry: YourYear.Entry, kind: Kind) -> some View {
        if isCompact {
            Text(verbatim: entry.name)
        } else if let track = entry.track, kind == .song || kind == .album {
            TitleLink(track: track, text: entry.name)
        } else if kind == .artist {
            ArtistWords(entry.name, artists: [ArtistRef(id: nil, name: entry.name)])
        } else {
            Text(verbatim: entry.name)
        }
    }

    /// A line under a name: the artists in it lead to them.
    @ViewBuilder private func words(_ line: String, of entry: YourYear.Entry) -> some View {
        if !isCompact, let track = entry.track {
            ArtistWords(line, of: track)
        } else {
            Text(verbatim: line)
        }
    }

    @ViewBuilder
    private func entries(_ title: LocalizedStringKey, _ list: [YourYear.Entry], kind: Kind, artwork: Bool) -> some View {
        if !list.isEmpty {
            Section(title) {
                ForEach(Array(list.enumerated()), id: \.element.id) { rank, entry in
                    HStack(spacing: Theme.Space.m) {
                        Text(verbatim: "\(rank + 1)")
                            .font(.serif(.body))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, alignment: .trailing)
                        if artwork {
                            ArtworkView(entry.track?.artwork, size: 40, sleeve: entry.track.map(TitleSleeve.Words.init(track:)))
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            name(entry, kind: kind).lineLimit(1)
                            if let detail = entry.detail {
                                words(detail, of: entry).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: Theme.Space.s)
                        Text(YourYearLoader.plays(entry))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// A bar a day of the week or the month, or a month of the year, each as
/// tall as its minutes; flat ground, the accent for the bars.
private struct SpreadBars: View {
    let minutes: [Int]
    let labels: [String]
    /// Each bar's day or month in full, for VoiceOver.
    let names: [String]
    let name: String

    var body: some View {
        let most = max(1, minutes.max() ?? 1)
        HStack(alignment: .bottom, spacing: minutes.count > 12 ? 2 : Theme.Space.xs) {
            ForEach(minutes.indices, id: \.self) { index in
                VStack(spacing: Theme.Space.xs) {
                    Rectangle()
                        .fill(Theme.accent)
                        .frame(height: max(1, 64 * CGFloat(minutes[index]) / CGFloat(most)))
                    // A month's day numbers stand under their bar and may
                    // be wider than it.
                    Text(verbatim: labels.indices.contains(index) ? labels[index] : "")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .frame(maxWidth: .infinity, alignment: minutes.count > 12 ? .leading : .center)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: names.indices.contains(index) ? names[index] : ""))
                .accessibilityValue(Text(verbatim: YourYearLoader.minutes(minutes[index])))
            }
        }
        .frame(height: 88, alignment: .bottom)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: name))
    }
}
