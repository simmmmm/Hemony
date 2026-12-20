// The accounts kept on one device, one of them signed in: a home server and
// a shared one, or two people on one server. Self-hosters often have more
// than one, and every comparable player keeps them side by side.
//
// The keychain keeps two things (the app's Keychain.swift, Linux's
// Platform.swift): the active session as it always did, one item, which is
// what a build from before the list still reads, and the list beside it.
// This is how the two are put together at a launch. Before the list there
// was the one session only: it becomes the list's only entry, and nobody
// signs in again.

import Foundation

public struct SavedAccounts: Hashable, Sendable {
    /// Every account, in the order they were added.
    public private(set) var all: [ServerCredentials]
    /// The one signed in; nil when signed out. With several on, the one
    /// signed in last: the keychain's session, which a build from before
    /// several were on still reads. Always one of those on.
    public private(set) var active: ServerCredentials?
    /// The accounts on, by their tags (AccountTag): several on are one
    /// library (docs/MULTI-SERVER.md). At least the active one while any is
    /// signed in. Kept beside the list as tags only, no secret in them.
    public private(set) var onTags: Set<String>
    /// The list read differs from `all`: it is written back once, so the
    /// next launch reads what this one made.
    public let needsSaving: Bool

    /// From the keychain's two items. `saved` is nil when there is no list
    /// yet (every install from before it). The active session joins the
    /// list, in its own copy's place: it is the newer of the two, as a
    /// build from before the list signs in again without touching the
    /// list. With no active session and a list (a launch after one ended
    /// between the two writes), the first saved account is the active
    /// one. Made again from its own result, nothing changes.
    /// `on`: the tags kept of the accounts on, nil before there were any
    /// (every install from before several could be on): then only the
    /// active one is on, and the listener turns the rest on
    /// (docs/MULTI-SERVER.md section 10, answer 3).
    public init(active: ServerCredentials?, saved: [ServerCredentials]?, on: [String]? = nil) {
        var all = saved ?? []
        if let active {
            Self.keep(active, in: &all)
        }
        self.all = all
        let active = active.flatMap { active in all.first { $0.isSameAccount(as: active) } } ?? all.first
        self.active = active
        let known = Set(all.map { AccountTag($0).value })
        onTags = Set(on ?? []).intersection(known)
        if let active { onTags.insert(AccountTag(active).value) }
        needsSaving = all != (saved ?? [])
    }

    /// The accounts on, in the list's order: a merged server's members,
    /// the first of them shown where two copies are one song.
    public var on: [ServerCredentials] {
        all.filter { onTags.contains(AccountTag($0).value) }
    }

    public func isOn(_ account: ServerCredentials) -> Bool {
        onTags.contains(AccountTag(account).value)
    }

    /// Turned on or off in Settings. The last one on cannot go off. Two
    /// users of one server are never on together: "hearts and plays are
    /// one person's" (section 10, answer 5), so the other goes off. False
    /// when nothing changed.
    @discardableResult
    public mutating func setOn(_ account: ServerCredentials, _ isOn: Bool) -> Bool {
        guard let listed = all.first(where: { $0.isSameAccount(as: account) }) else { return false }
        let tag = AccountTag(listed).value
        if isOn {
            guard !onTags.contains(tag) else { return false }
            turnOn(listed)
            return true
        }
        guard onTags.contains(tag), onTags.count > 1 else { return false }
        onTags.remove(tag)
        if active?.isSameAccount(as: listed) == true { active = on.first }
        return true
    }

    private mutating func turnOn(_ account: ServerCredentials) {
        for other in all where other.serverID == account.serverID && other.userID != account.userID {
            onTags.remove(AccountTag(other).value)
        }
        onTags.insert(AccountTag(account).value)
        if let active, !isOn(active) { self.active = account }
    }

    /// The keychain's list as kept, read an account at a time: one this
    /// build cannot read (a server kind or a secret a newer build has, after
    /// a downgrade from TestFlight to the App Store) is passed over, not the
    /// whole list lost, and comes back in `unknown` as it was, for `encode`
    /// to write back after the others: the newer build finds it again. Nil
    /// when it is not a list at all.
    public static func decode(_ data: Data) -> (accounts: [ServerCredentials], unknown: [Data])? {
        guard let elements = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return nil }
        let read = StoredList.decode(ServerCredentials.self, from: elements)
        return (read.items, read.unknown)
    }

    /// The list as the keychain keeps it: these accounts, then the ones
    /// this build could not read, unchanged.
    public static func encode(_ accounts: [ServerCredentials], keeping unknown: [Data]) -> Data? {
        StoredList.elements(accounts, keeping: unknown).flatMap { try? JSONSerialization.data(withJSONObject: $0) }
    }

    /// An account from before the list: the one session the device had.
    /// Its files from then (the history, the stations started) become
    /// this account's.
    public static func isMigrating(active: ServerCredentials?, saved: [ServerCredentials]?) -> Bool {
        active != nil && saved == nil
    }

    /// Signed in, perhaps again to an account already here (a new token):
    /// it is kept in its place, or added at the end, and is the active one.
    /// True when it was not here before.
    @discardableResult
    public mutating func activate(_ account: ServerCredentials) -> Bool {
        let added = Self.keep(account, in: &all)
        // The list's copy: with the folder name it was given, or kept.
        let listed = all.first { $0.isSameAccount(as: account) } ?? account
        // On, beside those on already: "the new account comes on, merged"
        // (docs/MULTI-SERVER.md section 8).
        turnOn(listed)
        active = listed
        return added
    }

    /// The same account with what its server said of itself since (a new
    /// version, its capabilities), in its place.
    public mutating func update(_ account: ServerCredentials) {
        guard let at = all.firstIndex(where: { $0.isSameAccount(as: account) }) else { return }
        var account = account
        if account.folderName == nil { account.folderName = all[at].folderName }
        all[at] = account
        if active?.isSameAccount(as: account) == true { active = account }
    }

    /// A Subsonic account keyed by its address alone, given the key its
    /// server's music folders make (`SubsonicClient.identity`), once: its
    /// folders' name stays the one it had, so its history, library cache
    /// and songs stay its own. Not when another saved account has that key
    /// already. True when it changed: the list and the session are written
    /// again then.
    @discardableResult
    public mutating func rekey(_ account: ServerCredentials, to serverID: String) -> Bool {
        guard let at = all.firstIndex(where: { $0.isSameAccount(as: account) }), all[at].isKeyedByAddressAlone,
              !all.contains(where: { $0.serverID == serverID && $0.userID == account.userID }) else { return false }
        let wasActive = active?.isSameAccount(as: all[at]) == true
        // Its tag is of its key: on stays on under the new one.
        let wasOn = onTags.remove(AccountTag(all[at]).value) != nil
        all[at].folderName = all[at].folder
        all[at].serverID = serverID
        if wasOn { onTags.insert(AccountTag(all[at]).value) }
        if wasActive { active = all[at] }
        return true
    }

    /// Dragged to `index` in Settings. The order decides which copy of a
    /// song plays when nothing else does (docs/MULTI-SERVER.md section 4)
    /// and which copy a merged library shows. False when nothing moved.
    @discardableResult
    public mutating func move(_ account: ServerCredentials, to index: Int) -> Bool {
        guard let from = all.firstIndex(where: { $0.isSameAccount(as: account) }) else { return false }
        let to = min(max(index, 0), all.count - 1)
        guard from != to else { return false }
        all.insert(all.remove(at: from), at: to)
        return true
    }

    /// Signed out of. When it was the active one, the first that is left
    /// becomes active (nil when none is).
    public mutating func remove(_ account: ServerCredentials) {
        all.removeAll { $0.isSameAccount(as: account) }
        onTags.remove(AccountTag(account).value)
        if active?.isSameAccount(as: account) != false { active = on.first ?? all.first }
        if let active { onTags.insert(AccountTag(active).value) }
    }

    /// In its place when it is there (true: it was not, and is added).
    /// A new account whose folder name another saved account has already
    /// gets one of its own; one already here keeps the one it had. A
    /// Subsonic account keyed by its folders always gets a name of its
    /// own, from its whole key, so no account ever reads the files another
    /// left at a sign-out (#141).
    @discardableResult
    private static func keep(_ account: ServerCredentials, in list: inout [ServerCredentials]) -> Bool {
        var account = account
        if let at = list.firstIndex(where: { $0.isSameAccount(as: account) }) {
            if account.folderName == nil { account.folderName = list[at].folderName }
            list[at] = account
            return false
        }
        // Signed in again to a Subsonic account keyed by its address alone
        // (one not rekeyed yet, its old session refused): the same server
        // and user, as that key always took it. It takes that one's place
        // and folders, so "its downloads stay".
        if account.isSubsonic, !account.isKeyedByAddressAlone, let at = list.firstIndex(where: {
            $0.isKeyedByAddressAlone && $0.serverURL == account.serverURL && $0.userID == account.userID
        }) {
            if account.folderName == nil { account.folderName = list[at].folder }
            list[at] = account
            return false
        }
        if account.folderName == nil, account.isSubsonic, !account.isKeyedByAddressAlone {
            account.folderName = account.baseFolder + "-" + Self.stableHash(account.serverID + "\n" + account.userID)
        } else if account.folderName == nil, list.contains(where: { $0.folder == account.folder }) {
            account.folderName = account.baseFolder + "-" + Self.stableHash(account.serverURL.absoluteString + "\n" + account.userID)
        }
        list.append(account)
        return true
    }

    /// FNV-1a, 32 bits, in hex: the same on every launch and platform, as
    /// Swift's own hash is not.
    static func stableHash(_ text: String) -> String {
        var hash: UInt32 = 2_166_136_261
        for byte in text.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 8 - hex.count) + hex
    }
}

/// A list the device keeps (the accounts, the Don't Count Plays marks), read
/// an element at a time. What a newer build wrote and this one cannot read
/// is kept as it was and written back after the rest: a downgrade from
/// TestFlight to the App Store loses none of it, and the older build can
/// still add to the list and take from it.
public enum StoredList {
    /// The elements of a JSON array: those that decode, and the others as
    /// their JSON (an element that is not even an object is no one's, and
    /// is left out).
    public static func decode<T: Decodable>(_ type: T.Type, from elements: [Any]) -> (items: [T], unknown: [Data]) {
        var items: [T] = []
        var unknown: [Data] = []
        for element in elements {
            guard let object = element as? [String: Any], JSONSerialization.isValidJSONObject(object),
                  let json = try? JSONSerialization.data(withJSONObject: object) else { continue }
            if let item = try? JSONDecoder().decode(T.self, from: json) {
                items.append(item)
            } else {
                unknown.append(json)
            }
        }
        return (items, unknown)
    }

    /// `items` as JSON values, then the unknown ones as they were read.
    public static func elements<T: Encodable>(_ items: [T], keeping unknown: [Data]) -> [Any]? {
        guard let json = try? JSONEncoder().encode(items),
              let known = (try? JSONSerialization.jsonObject(with: json)) as? [Any] else { return nil }
        return known + unknown.compactMap { try? JSONSerialization.jsonObject(with: $0) }
    }
}

extension ServerCredentials {
    /// The same server and user: a new token, version or capabilities do
    /// not make another account. What the library cache and the downloads'
    /// folder are named by, too.
    public func isSameAccount(as other: ServerCredentials) -> Bool {
        serverID == other.serverID && userID == other.userID
    }

    var isSubsonic: Bool {
        if case .subsonic = kind { return true }
        return false
    }

    /// A Subsonic account keyed by its address alone, as every one was
    /// before its key had its music folders (SubsonicSignIn.identity), or
    /// one whose server did not list them at the sign-in.
    public var isKeyedByAddressAlone: Bool {
        isSubsonic && !serverID.contains("#")
    }

    /// The name of the account's own folders and files on the device (its
    /// songs, its history; the app's OfflinePaths and AccountFiles).
    public var folder: String { folderName ?? baseFolder }

    /// The server's id and the user's, letters and digits only, as every
    /// account's folders were named before there was a list: Jellyfin's
    /// hex GUIDs, or a Subsonic server's URL and the user's name.
    public var baseFolder: String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return "\(String(serverID.filter { allowed.contains($0) }))-\(String(userID.filter { allowed.contains($0) }))"
    }
}
