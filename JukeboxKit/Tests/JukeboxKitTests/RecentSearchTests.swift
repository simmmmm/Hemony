// RecentSearches: what is chosen is kept, once, ten at most, per account;
// the typed lists from before still read.

import Foundation
import Testing
@testable import JukeboxKit

@Suite("Search: the recent searches")
struct RecentSearchTests {
    let account = SavedAccountsTests.account("home", "listener")

    @Test("The chosen item on top, kept once; text alike but for case once; ten at most")
    func adding() {
        let fleetwood = RecentSearch(artist: Artist(id: "a1", name: "Fleetwood Mac"))
        var items = RecentSearches.adding(.text("radiohead"), to: [])
        items = RecentSearches.adding(fleetwood, to: items)
        items = RecentSearches.adding(.text("Radiohead "), to: items)
        #expect(items.map(\.name) == ["Radiohead", "Fleetwood Mac"])
        items = RecentSearches.adding(fleetwood, to: items)
        #expect(items.map(\.kind) == [.artist, .text])
        #expect(RecentSearches.adding(.text("  "), to: items) == items)
        for n in 0..<20 { items = RecentSearches.adding(.text("q\(n)"), to: items) }
        #expect(items.count == RecentSearches.limit && items.first?.name == "q19")
    }

    @Test("Saved per account; the typed list from before reads as text; an unknown entry is skipped")
    func storing() throws {
        let defaults = try #require(UserDefaults(suiteName: "recents-\(UUID().uuidString)"))
        let key = RecentSearches.key(for: account)
        defaults.set(["fle"], forKey: key)
        #expect(RecentSearches.load(for: account, defaults: defaults) == [.text("fle")])

        let album = RecentSearch(album: Album(id: "b1", name: "Rumours", artists: [ArtistRef(id: "a1", name: "Fleetwood Mac")]))
        RecentSearches.save([album, .text("fle")], for: account, defaults: defaults)
        #expect(RecentSearches.load(for: account, defaults: defaults) == [album, .text("fle")])
        #expect(RecentSearches.load(for: nil, defaults: defaults).isEmpty)

        // A kind this build does not know: a later one's, or a station an
        // earlier one kept.
        let later = #"[{"kind":"podcast","id":"p","name":"P"},{"kind":"station","id":"s","name":"S","seed":{"personal":{}}},{"kind":"text","id":"fle","name":"fle"}]"#
        defaults.set(Data(later.utf8), forKey: key)
        #expect(RecentSearches.load(for: account, defaults: defaults) == [.text("fle")])

        // Kept by the user's id alone before: taken over once.
        defaults.removeObject(forKey: key)
        defaults.set(["old"], forKey: "recentSearches.listener")
        #expect(RecentSearches.load(for: account, defaults: defaults) == [.text("old")])
        #expect(defaults.object(forKey: "recentSearches.listener") == nil)
        #expect(RecentSearches.load(for: account, defaults: defaults) == [.text("old")])
    }
}
