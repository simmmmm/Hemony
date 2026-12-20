// Which account an id belongs to, while several are on at once
// (docs/MULTI-SERVER.md, "Identity"). Ids collide across servers (Emby's "378", Plex's "150"),
// so in memory an id carries its account: "3fa9c1d2:378". On disk and to
// the server it stays the server's own: MergedServer strips the tag before
// a member is asked and adds it to what comes back.

import Foundation

public struct AccountTag: Hashable, Sendable, CustomStringConvertible {
    /// 8 lower-case hex digits. A fixed length, so splitting never has to
    /// guess where the tag ends, whatever a Subsonic id contains.
    public let value: String

    /// FNV-1a of the server's id and the user's (SavedAccounts.stableHash):
    /// the same on every launch and platform. The server's id, not its
    /// address, so a Jellyfin reached at home and away is one account.
    public init(_ credentials: ServerCredentials) {
        value = SavedAccounts.stableHash(credentials.serverID + "\n" + credentials.userID)
    }

    init?(value: Substring) {
        guard value.count == 8, value.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else { return nil }
        self.value = String(value)
    }

    public var description: String { value }

    /// "3fa9c1d2:<id>".
    public func wrap(_ id: ItemID) -> ItemID { value + ":" + id }

    /// The server's own id, when `id` is this account's; nil for another's
    /// or an untagged one. Checked against this tag, not any 8 hex digits
    /// and a colon: a bare Subsonic id may look like that.
    public func unwrap(_ id: ItemID) -> ItemID? {
        guard id.count > 9, id.hasPrefix(value + ":") else { return nil }
        return String(id.dropFirst(9))
    }

    /// The tag and the server's own id of a tagged id; nil when it is not
    /// tagged.
    public static func split(_ id: ItemID) -> (tag: AccountTag, bare: ItemID)? {
        guard id.count > 9, id[id.index(id.startIndex, offsetBy: 8)] == ":",
              let tag = AccountTag(value: id.prefix(8)) else { return nil }
        return (tag, String(id.dropFirst(9)))
    }
}

/// One account's ids as a store keeps them in memory: tagged while several
/// accounts are on, bare with one, so one account on stays today's path.
/// Its files and its server keep the bare id (docs/MULTI-SERVER.md,
/// "Identity": "nothing on disk changes shape").
public struct AccountIDs: Hashable, Sendable {
    /// Nil with one account on: nothing is tagged.
    public let tag: AccountTag?

    public init(_ tag: AccountTag?) { self.tag = tag }

    /// An id read from the account's files, as memory keeps it.
    public func load(_ id: ItemID) -> ItemID { tag?.wrap(id) ?? id }

    /// An id from memory as the account's files keep it; nil for another
    /// account's, which goes to that account's files instead.
    public func save(_ id: ItemID) -> ItemID? {
        guard let tag else { return id }
        return tag.unwrap(id)
    }

    /// This account's of the open accounts' joined `items`, each under its
    /// own id as its files keep it; another account's are left out. Every
    /// per-account file is written through it (the history, the marks, the
    /// plays not yet told).
    public func own<Item>(_ items: [Item], id: WritableKeyPath<Item, ItemID>) -> [Item] {
        items.compactMap { item in
            save(item[keyPath: id]).map { bare in
                var item = item
                item[keyPath: id] = bare
                return item
            }
        }
    }
}

extension MusicServer {
    /// The accounts behind this server, each with how memory keeps its ids:
    /// a merged server's members, tagged; a plain server, bare.
    public var accountIDs: [(server: any MusicServer, ids: AccountIDs)] {
        guard let merged = self as? MergedServer else { return [(self, AccountIDs(nil))] }
        return merged.members.map { ($0, AccountIDs(AccountTag($0.credentials))) }
    }

    /// The tags of the accounts behind this server, in its order: which set
    /// is open, for telling two sets apart.
    public var accountTags: [AccountTag] {
        accountIDs.map { AccountTag($0.server.credentials) }
    }
}
