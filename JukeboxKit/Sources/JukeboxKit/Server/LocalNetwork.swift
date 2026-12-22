// Whether the device is on the network an address belongs to. "Home" is
// where plain http may carry a password or a token without a question,
// since the traffic stays inside the home network. That is about the network the device is
// on, not the address's shape. 192.168.1.10 is home only while one of the
// device's own interfaces is in 192.168.1.0/24, a name like "nas" only
// while it resolves to such an address. That is the network's shape, not
// the network itself: a café or a friend's home on the same 192.168.1.0/24
// (many routers' default) has it too, and a name there may be answered by
// someone else's device over mDNS. So an account's own server is asked who
// it is first, without a credential (PlainHTTPGuard.expect): a Jellyfin or
// Emby by its /System/Info/Public Id, a Plex by its /identity
// machineIdentifier, which must be the account's serverID. Tailscale's 100.64/10 (and its
// fd7a:115c:a1e0::/48) is shared with carrier-grade NAT, so it counts only
// while a Tailscale-like interface (tailscale0, a utun) carries an address
// in it; its own address is a /32, so a subnet would never match a peer.
// getifaddrs on both platforms: Foundation alone, as the kit is.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif

public struct LocalNetwork: Sendable {
    public struct Interface: Sendable, Equatable {
        public var name: String
        /// 4 bytes for IPv4, 16 for IPv6.
        public var address: [UInt8]
        public var mask: [UInt8]

        public init(name: String, address: [UInt8], mask: [UInt8]) {
            self.name = name
            self.address = address
            self.mask = mask
        }
    }

    public var interfaces: [Interface]
    /// A name's addresses (getaddrinfo); a literal address is not resolved.
    public var resolve: @Sendable (String) -> [[UInt8]]
    /// The id a server gives of itself without a credential, asked at the
    /// address given (PlainHTTPGuard.expect): nil when nothing answers, ""
    /// for an answer without one. A test's network without it asks no
    /// server: there home is the address's alone.
    public var identify: (@Sendable (URL) -> String?)?

    public init(interfaces: [Interface], resolve: @escaping @Sendable (String) -> [[UInt8]] = { _ in [] },
                identify: (@Sendable (URL) -> String?)? = nil) {
        self.interfaces = interfaces
        self.resolve = resolve
        self.identify = identify
    }

    /// The device's interfaces now, names resolved by the system; a test's
    /// own network while it runs with `$standIn` set.
    public static var current: LocalNetwork {
        standIn ?? LocalNetwork(interfaces: upInterfaces(), resolve: resolved, identify: identified)
    }

    /// The interfaces as one text: a server's id confirmed on them is
    /// asked again once they change (another Wi-Fi, a cable).
    var signature: String {
        interfaces.map { "\($0.name) \($0.address) \($0.mask)" }.joined(separator: ";")
    }

    /// This device itself, which no other network can stand in for.
    static func isLoopback(_ host: String) -> Bool {
        let host = bare(host)
        guard host != "localhost" else { return true }
        guard let bytes = literal(host) else { return false }
        return (bytes.count == 4 && bytes[0] == 127) || bytes == [UInt8](repeating: 0, count: 15) + [1]
    }

    @TaskLocal public static var standIn: LocalNetwork?

    /// Whether `host` (a name, an IPv4 address or an IPv6 one, brackets or
    /// not) is on one of the device's own networks: the loopback always;
    /// a name only when every address it resolves to is.
    public func reaches(_ host: String) -> Bool {
        let host = Self.bare(host)
        if host == "localhost" { return true }
        if let bytes = Self.literal(host) { return reaches(bytes: bytes) }
        let addresses = resolve(host)
        return !addresses.isEmpty && addresses.allSatisfy(reaches(bytes:))
    }

    /// Whether `reaches` would look `host` up: a name, not an address
    /// and not localhost. Such a lookup may wait on DNS or mDNS.
    static func needsLookup(_ host: String) -> Bool {
        let host = bare(host)
        return host != "localhost" && literal(host) == nil
    }

    /// Lowercased, without brackets or an IPv6 zone.
    static func bare(_ host: String) -> String {
        var host = host.lowercased()
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if let zone = host.firstIndex(of: "%") { host = String(host[..<zone]) }
        return host
    }

    func reaches(bytes: [UInt8]) -> Bool {
        if bytes.count == 4, bytes[0] == 127 { return true }
        if bytes == [UInt8](repeating: 0, count: 15) + [1] { return true }
        if Self.isTailnet(bytes) {
            return interfaces.contains { Self.isTailscaleLike($0.name) && Self.isTailnet($0.address) }
        }
        return interfaces.contains { interface in
            interface.address.count == bytes.count && !interface.mask.allSatisfy({ $0 == 0 })
                && zip(zip(interface.address, interface.mask), bytes).allSatisfy { ($0.0 & $0.1) == ($1 & $0.1) }
        }
    }

    /// Whether an interface other than the loopback has an address beyond
    /// its own link (not 169.254/16, not fe80::/10): false with Wi-Fi off
    /// and no cable. Linux's sign-in asks it (ConnectionProblem.linux).
    /// ponytail: an interface that is up without a way out (docker0, a
    /// VPN's) counts as a network, so offline there reads as the address's
    /// own failure; a route check if that ever matters.
    var hasNetwork: Bool {
        interfaces.contains { interface in
            let a = interface.address
            if a.count == 4 { return a[0] != 127 && !(a[0] == 169 && a[1] == 254) }
            return a.count == 16 && a != [UInt8](repeating: 0, count: 15) + [1] && !(a[0] == 0xfe && (a[1] & 0xc0) == 0x80)
        }
    }

    static func isTailnet(_ bytes: [UInt8]) -> Bool {
        if bytes.count == 4 { return bytes[0] == 100 && (64...127).contains(bytes[1]) }
        return bytes.count == 16 && bytes.prefix(6) == [0xfd, 0x7a, 0x11, 0x5c, 0xa1, 0xe0]
    }

    static func isTailscaleLike(_ name: String) -> Bool {
        name.hasPrefix("tailscale") || name.hasPrefix("utun")
    }

    /// The bytes of a literal IPv4 or IPv6 address; nil for a name.
    static func literal(_ host: String) -> [UInt8]? {
        var v4 = in_addr()
        if inet_pton(AF_INET, host, &v4) == 1 { return withUnsafeBytes(of: &v4) { Array($0) } }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, host, &v6) == 1 { return withUnsafeBytes(of: &v6) { Array($0) } }
        return nil
    }

    /// `family`: the address's own, for a netmask, whose sa_family the BSDs
    /// leave 0 or 255.
    static func bytes(_ address: UnsafeMutablePointer<sockaddr>?, family: Int32? = nil) -> [UInt8]? {
        guard let address else { return nil }
        switch family ?? Int32(address.pointee.sa_family) {
        case AF_INET:
            return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { v4 in
                withUnsafeBytes(of: v4.pointee.sin_addr) { Array($0) }
            }
        case AF_INET6:
            return address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { v6 in
                withUnsafeBytes(of: v6.pointee.sin6_addr) { Array($0) }
            }
        default:
            return nil
        }
    }

    static func upInterfaces() -> [Interface] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var found: [Interface] = []
        var next = first
        while let entry = next {
            next = entry.pointee.ifa_next
            guard (Int32(entry.pointee.ifa_flags) & Int32(IFF_UP)) != 0,
                  let family = entry.pointee.ifa_addr.map({ Int32($0.pointee.sa_family) }),
                  let address = bytes(entry.pointee.ifa_addr), let mask = bytes(entry.pointee.ifa_netmask, family: family),
                  address.count == mask.count else { continue }
            found.append(Interface(name: String(cString: entry.pointee.ifa_name), address: address, mask: mask))
        }
        return found
    }

    /// getaddrinfo, which may wait on DNS or mDNS: called off the main
    /// thread (the sign-in asks from a detached task, the transport from
    /// its own).
    static func resolved(_ name: String) -> [[UInt8]] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        #if canImport(Darwin)
        hints.ai_socktype = SOCK_STREAM
        #else
        hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        #endif
        var first: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(name, nil, &hints, &first) == 0 else { return [] }
        defer { freeaddrinfo(first) }
        var found: [[UInt8]] = []
        var next = first
        while let entry = next {
            next = entry.pointee.ai_next
            if let address = bytes(entry.pointee.ai_addr), !found.contains(address) { found.append(address) }
        }
        return found
    }

    /// Who the server at `url` says it is, without a credential: a
    /// Jellyfin's or Emby's `Id`, a Plex's `MediaContainer.machineIdentifier`
    /// (as JSON with Accept: application/json). Waits up to 5 s, blocked,
    /// as `resolved` does: off the main thread. A redirect is not followed
    /// (RefusesRedirects): only the address asked may answer.
    static func identified(_ url: URL) -> String? {
        final class Answer: @unchecked Sendable { var id: String? }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let answer = Answer()
        let done = DispatchSemaphore(value: 0)
        identitySession.dataTask(with: request) { data, response, error in
            defer { done.signal() }
            guard error == nil, let http = response as? HTTPURLResponse else { return }
            guard http.statusCode == 200, let data,
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                answer.id = ""
                return
            }
            let plex = json["MediaContainer"] as? [String: Any]
            answer.id = (json["Id"] as? String) ?? (plex?["machineIdentifier"] as? String) ?? ""
        }.resume()
        // Not cancelled when late: Linux's URLSession may crash cancelling a
        // task as it ends (URLSessionTransport.uncancelledData). It ends by
        // its own 5 s timeout.
        guard done.wait(timeout: .now() + 6) == .success else { return nil }
        return answer.id
    }

    private static let identitySession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        return URLSession(configuration: configuration, delegate: RefusesRedirects.shared, delegateQueue: nil)
    }()
}

/// What URLSessionTransport asks before every request: a credential over
/// plain http to an address of the home's shape goes only while the device
/// is on that network, or where someone said Sign In Anyway for it. So an
/// account signed in at home at http://192.168.1.10:8096 sends nothing to
/// whoever has that address on a café's Wi-Fi of other addresses: it waits
/// until home. On a Wi-Fi of the same addresses, the server there must
/// first say it is the account's own (`expect`). The id it says is public,
/// so this tells a café's device from the home server, not someone who
/// learned the id and answers with it. A
/// request without credentials (detection's first questions) goes as it
/// is; sign-in asks "This Server Isn't Secure" there first (mustAsk).
/// The addresses that leave the transport ask it too, each where all its
/// callers pass: a song's stream and a cast's (PlayQueue), the remote
/// control's websocket (RemoteControl), a download (OfflineStore.pump),
/// a cover (ArtworkView, Linux's Artwork). A websocket's ws:// is plain
/// http here: it is an http request until it upgrades.
public enum PlainHTTPGuard {
    /// For an address fetched without URLSessionTransport: false where
    /// `refusal(for:)` would say why. May resolve a name: off the main
    /// thread.
    public static func mayFetch(_ url: URL) -> Bool {
        refusal(for: url) == nil
    }

    /// mayFetch for an async caller: whatever has to be asked is asked off
    /// the cooperative pool (`refusal(asking:)`).
    public static func mayFetchWaiting(_ url: URL) async -> Bool {
        await refusal(asking: URLRequest(url: url)) == nil
    }

    /// mayFetch without waiting, for the main thread: false also where a
    /// name would have to be looked up (none asked within 30 s), or the
    /// server asked its id on this network (`expect`). Then ask
    /// mayFetch off the main thread, which leaves its answer here for 30 s.
    /// Never an older answer: a laptop opened at a café is not at home
    /// because it was an hour ago.
    public static func mayFetchNow(_ url: URL) -> Bool {
        refusal(URLRequest(url: url), lookup: false) == nil
    }

    /// Why `url` is not fetched now, in the words a refused API call has;
    /// nil to fetch. May resolve a name: off the main thread.
    public static func refusal(for url: URL) -> String? {
        refusal(URLRequest(url: url))
    }

    /// `refusal` for an async caller. A home server that is down keeps its
    /// question waiting up to 6 s, and a library call with a grid of covers
    /// asks it many times at once: blocked on the cooperative pool, they
    /// held every thread of it, and nothing else async ran. Asked here one
    /// at a time on the origin's own queue, where those behind the first
    /// find its answer kept.
    static func refusal(asking request: URLRequest) async -> String? {
        guard refusal(request, lookup: false) != nil else { return nil }
        let queue = queue(for: request.url.map(asHTTP).flatMap(origin(of:)) ?? "")
        // A task's own value does not cross to a queue: handed over.
        let standIn = LocalNetwork.standIn
        return await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: LocalNetwork.$standIn.withValue(standIn) { refusal(request) })
            }
        }
    }

    private static func queue(for origin: String) -> DispatchQueue {
        lock.withLock {
            if let one = queues[origin] { return one }
            let one = DispatchQueue(label: "PlainHTTPGuard \(origin)")
            queues[origin] = one
            return one
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: (home: Bool, at: Date)] = [:]
    /// Each host's lookup, and each origin's question of its id, held while
    /// it runs (`oneAtATime`).
    nonisolated(unsafe) private static var lookups: [String: NSLock] = [:]
    /// Each origin's queue for its async askers (`refusal(asking:)`).
    nonisolated(unsafe) private static var queues: [String: DispatchQueue] = [:]

    /// The server each origin must say it is: where its id is asked, and
    /// the id. ponytail: one an origin, the account opened last; two
    /// accounts at one address with two ids (a server installed anew)
    /// leave the older one refused at home until it signs in again.
    nonisolated(unsafe) private static var expected: [String: (question: URL, id: String)] = [:]
    /// What each origin said it is, on which interfaces, when.
    nonisolated(unsafe) private static var identities: [String: (id: String, network: String, answer: String?, at: Date)] = [:]

    /// An account opened (MusicServers.open): from now on a credential
    /// goes over plain http to its addresses at home only once the server
    /// there said it is this one. A Jellyfin or an Emby is asked its
    /// /System/Info/Public, a Plex (every address plex.tv gave) its
    /// /identity. A Subsonic server says nothing of itself without a
    /// credential (its id is its address and a hash of its music folders,
    /// read signed in: SubsonicSignIn.identity), so it stays on the
    /// address rule; so does a sign-in, before any account is opened.
    static func expect(_ credentials: ServerCredentials) {
        let path: String
        switch credentials.kind {
        case .jellyfin, .emby: path = "System/Info/Public"
        case .plex: path = "identity"
        case .subsonic: return
        }
        lock.withLock {
            for base in [credentials.serverURL] + credentials.addresses {
                guard let origin = Self.origin(of: base) else { continue }
                expected[origin] = (base.appendingPathComponent(path), credentials.serverID)
            }
        }
    }

    /// "http://host:port", lower-cased, the port always written.
    static func origin(of url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else { return nil }
        return "\(scheme)://\(host):\(url.port ?? (scheme == "https" ? 443 : 80))"
    }

    /// Nil to send; else why not. `lookup` false: a name not asked lately,
    /// or a server not asked its id on this network, is refused rather
    /// than asked.
    static func refusal(_ request: URLRequest, consent: PlainHTTPConsent = PlainHTTPConsent(),
                        lookup: Bool = true) -> String? {
        guard let url = request.url.map(asHTTP), url.scheme?.lowercased() == "http", let host = url.host?.lowercased(),
              ServerAddress.isHomeNetwork(url), carriesCredentials(request), !consent.isAcceptedOrigin(url) else { return nil }
        let away = "This device isn't on the network of \(host) now, so Hemony sends nothing there over plain http. Connect to that network, or sign in again."
        guard reaches(host, lookup: lookup) == true else { return away }
        return identityRefusal(url, host: host, lookup: lookup, away: away)
    }

    /// On the server's network by its addresses: nil when the server there
    /// says it is the account's (or none is expected: Subsonic, the
    /// loopback, a test's network that asks no server). Asked once a
    /// network: again when the interfaces change, and after 10 minutes, as
    /// a café may hand this device the very address it has at home. No
    /// answer is asked again after 30 s, as a lookup is: a server at home
    /// that is down is not taken for a stranger.
    private static func identityRefusal(_ url: URL, host: String, lookup: Bool, away: String) -> String? {
        guard !LocalNetwork.isLoopback(host), let origin = Self.origin(of: url),
              let wanted = lock.withLock({ expected[origin] }) else { return nil }
        let network = LocalNetwork.current
        guard let identify = network.identify else { return nil }
        func verdict(_ answer: String?) -> String? {
            guard let answer else { return "\(host) isn't answering now, so Hemony sends nothing there yet." }
            return answer.lowercased() == wanted.id.lowercased() ? nil : away
        }
        // A test's own network is asked each time, as `reaches` does.
        guard LocalNetwork.standIn == nil else { return lookup ? verdict(identify(wanted.question)) : away }
        let signature = network.signature
        func fresh() -> String?? {
            guard let seen = lock.withLock({ identities[origin] }), seen.id == wanted.id, seen.network == signature,
                  Date().timeIntervalSince(seen.at) < (seen.answer == nil ? 30 : 600) else { return nil }
            return .some(seen.answer)
        }
        if let seen = fresh() { return verdict(seen) }
        guard lookup else { return away }
        return oneAtATime("id " + origin).withLock {
            if let seen = fresh() { return verdict(seen) }
            let answer = identify(wanted.question)
            lock.withLock { identities[origin] = (wanted.id, signature, answer, Date()) }
            return verdict(answer)
        }
    }

    /// The lock one key's question is held under while it runs.
    private static func oneAtATime(_ key: String) -> NSLock {
        lock.withLock {
            if let one = lookups[key] { return one }
            let one = NSLock()
            lookups[key] = one
            return one
        }
    }

    /// ws:// as the http:// it starts as; wss:// is left, as https is.
    static func asHTTP(_ url: URL) -> URL {
        guard url.scheme?.lowercased() == "ws", var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        parts.scheme = "http"
        return parts.url ?? url
    }

    /// Asked again after 30 s: a laptop moves between networks. Nil: not
    /// known without a lookup, and `lookup` was false. A test's own
    /// network (`LocalNetwork.standIn`) is asked each time, never cached,
    /// so one test's network is not another's answer.
    /// One lookup a host at a time: a grid of covers asking at once, just
    /// as the answer turned 30 s old, waits for the first one's answer
    /// rather than each asking DNS or mDNS itself.
    /// ponytail: a cache by host, no network-change signal; one if 30 s is
    /// ever too slow. The asker waits blocked on its own thread; the
    /// transport and the covers wait without one (`refusal(asking:)`).
    private static func reaches(_ host: String, lookup: Bool) -> Bool? {
        let cached = LocalNetwork.standIn == nil
        func fresh() -> Bool? {
            guard let seen = lock.withLock({ known[host] }), Date().timeIntervalSince(seen.at) < 30 else { return nil }
            return seen.home
        }
        if cached, let home = fresh() { return home }
        guard lookup || !LocalNetwork.needsLookup(host) else { return nil }
        guard cached else { return LocalNetwork.current.reaches(host) }
        return oneAtATime(host).withLock {
            // Answered while this one waited.
            if let home = fresh() { return home }
            let home = LocalNetwork.current.reaches(host)
            // Stamped once the lookup is done: a slow one is not born old.
            lock.withLock { known[host] = (home, Date()) }
            return home
        }
    }

    static func carriesCredentials(_ request: URLRequest) -> Bool {
        if request.httpBody != nil || request.httpBodyStream != nil { return true }
        for header in ["Authorization", "X-Emby-Authorization"] {
            if request.value(forHTTPHeaderField: header)?.contains("Token=") == true { return true }
        }
        for header in ["X-Emby-Token", "X-Plex-Token", "X-MediaBrowser-Token"]
        where request.value(forHTTPHeaderField: header)?.isEmpty == false { return true }
        let names: Set<String> = ["t", "s", "p", "apikey", "api_key", "x-plex-token"]
        let items = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        return items.contains { names.contains($0.name.lowercased()) && $0.value?.isEmpty == false }
    }
}
