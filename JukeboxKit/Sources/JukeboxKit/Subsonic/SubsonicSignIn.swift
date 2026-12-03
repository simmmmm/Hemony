// Signing in to a Subsonic server (docs/SERVERS.md, "Signing in, and what
// the keychain keeps"):
//
// 1. A salt of 16 random hex digits, t = md5(password + salt), and a ping
//    with u, t and s. The pair is the session from then on, for every call
//    and in every image and stream URL — one salt, so the URLs stay the
//    same and the image cache keeps working (Navidrome accepts the same
//    salt on every call, measured; Feishin does the same). The password is
//    kept nowhere.
// 2. Error 40: the wrong user name or password.
// 3. Error 41 or 42 (the server keeps only a hash of the password, so it
//    cannot check a token; or this way is off): an API key, if the server
//    offers them (OpenSubsonic's `apiKeyAuthentication`), since a key can
//    be revoked and a password is often the person's everywhere; else the
//    password itself (`p=enc:`), as it then goes with every request: only
//    after "This Server Gets Your Password" and Sign In Anyway, everywhere
//    (`passwordItself`), and over plain http away from home also after
//    "This Server Isn't Secure" (PlainHTTPConsent).
//    Plain http servers are allowed, with a clear warning.
// 4. A server older than API 1.13.0 has no tokens: step 3 at once.
// 5. The account's key (`identity`): the address and a hash of the
//    server's music folders, so another server later at the same address
//    is another account, never this one's history and songs.

import Foundation

public struct SubsonicSignIn: ServerSignIn {
    public let server: DetectedServer
    let identity: ClientIdentity
    let transport: any HTTPTransport
    let consent: PlainHTTPConsent

    public init(server: DetectedServer, identity: ClientIdentity,
                transport: any HTTPTransport = URLSessionTransport(), consent: PlainHTTPConsent = PlainHTTPConsent()) {
        self.server = server
        self.identity = identity
        self.transport = transport
        self.consent = consent
    }

    /// The server, with no credentials yet.
    var anonymous: SubsonicConnection {
        SubsonicConnection(baseURL: server.url, serverAPIVersion: server.apiVersion,
                           clientName: identity.clientName, transport: transport)
    }

    public func signIn(username: String, password: String) async throws -> ServerCredentials {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty else { throw MusicServerError.unauthorized }

        // Tokens came with API 1.13.0. A server that does not say its
        // version is asked anyway: the ping says.
        if server.apiVersion == nil || SubsonicConnection.atLeast(server.apiVersion, "1.13.0") {
            let salt = SubsonicConnection.makeSalt()
            let secret = ServerSecret.subsonicToken(token: SubsonicConnection.token(password: password, salt: salt),
                                                    salt: salt)
            let ping = try await anonymous.with(auth: SubsonicConnection.auth(secret, user: user)).answer("ping", timeout: 15)
            if ping.isOK { return try await session(secret, user: user, ping: ping) }
            guard let code = ping.error?.code, code == 41 || code == 42 else {
                throw SubsonicConnection.error(ping.error)
            }
            if server.capabilities.contains(.apiKeySignIn) {
                throw MusicServerError.needsAPIKey(helpURL: ping.error?.helpURL)
            }
        } else if server.capabilities.contains(.apiKeySignIn) {
            throw MusicServerError.needsAPIKey(helpURL: nil)
        }

        // THE PLAIN-HTTP PATH. Away from home over plain http the password
        // would go readable with every request: asked first ("This Server
        // Isn't Secure", Cancel or Sign In Anyway), and only sent once
        // the person said Sign In Anyway for this address.
        guard !consent.mustAsk(server.url) else {
            throw MusicServerError.passwordNeedsHTTPS
        }
        // And over https or at home too, its own question: it is the
        // password itself that goes, to whichever server this is.
        guard consent.sendsPasswordItself(server.url) else { throw MusicServerError.passwordItself }
        let secret = ServerSecret.subsonicPassword(password)
        let ping = try await anonymous.with(auth: SubsonicConnection.auth(secret, user: user)).answer("ping", timeout: 15)
        guard ping.isOK else { throw SubsonicConnection.error(ping.error) }
        return try await session(secret, user: user, ping: ping)
    }

    /// The signed-in session: who the server says it is now, and what it
    /// can do. getUser once, so a user who may not stream hears so now
    /// rather than at the first song (a server without getUser, or one that
    /// will not tell, is taken at its word).
    func session(_ secret: ServerSecret, user: String, ping: SubsonicBody) async throws -> ServerCredentials {
        let apiVersion = ping.version ?? server.apiVersion
        let connection = anonymous.with(auth: SubsonicConnection.auth(secret, user: user), serverAPIVersion: apiVersion)
        async let account = try? await connection.call("getUser", [URLQueryItem(name: "username", value: user)], timeout: 15)
        async let folders = try? await connection.call("getMusicFolders", timeout: 15)
        let openSubsonic = ping.openSubsonic == true
        let extensions = openSubsonic ? await connection.extensions() : []
        if await account?.user?.streamRole == false { throw MusicServerError.notAllowed }
        let kind = ping.type.map { ServerKind.subsonic(flavour: SubsonicFlavour(type: $0)) } ?? server.kind
        let capabilities = SubsonicConnection.capabilities(apiVersion: apiVersion, openSubsonic: openSubsonic,
                                                           extensions: extensions)
        // Not answered: keyed by the address alone, as before, and rekeyed
        // once it answers (Accounts.restore).
        let listed = await folders
        let serverID = listed.map { Self.identity(server.url, folders: $0.musicFolders) } ?? server.id
        return ServerCredentials(kind: kind, serverURL: server.url, serverID: serverID, serverName: server.name,
                                 serverVersion: ping.serverVersion ?? server.version, apiVersion: apiVersion,
                                 userID: user, userName: user, secret: secret,
                                 capabilities: capabilities.subtracting(ServerCapability.signingInOnly))
    }
}

extension SubsonicSignIn {
    /// A Subsonic account's key: its address, "#", and a hash of the music
    /// folders the server listed at the first sign-in (their ids and names,
    /// sorted). A Subsonic server has no id of its own, and its address
    /// alone made two servers on one address one account, the second
    /// reading the first's history (#141). Kept as it was made: a folder
    /// added later does not change it. ponytail: two fresh installs with
    /// the same single folder ("Music Library") on one address still hash
    /// alike; a server id from the server, should OpenSubsonic ever give
    /// one, would tell them apart.
    static func identity(_ address: URL, folders: [SubsonicMusicFolder]) -> String {
        let listed = folders.map { "\($0.id)\t\($0.name)" }.sorted().joined(separator: "\n")
        return address.absoluteString + "#" + SavedAccounts.stableHash(listed)
    }
}

extension SubsonicClient {
    /// This account's key as a sign-in would make it now
    /// (`SubsonicSignIn.identity`), for an account keyed by its address
    /// alone (`ServerCredentials.isKeyedByAddressAlone`); nil when the
    /// server does not answer.
    public func identity() async -> String? {
        guard let body = try? await connection.call("getMusicFolders", timeout: 15) else { return nil }
        return SubsonicSignIn.identity(credentials.serverURL, folders: body.musicFolders)
    }
}

/// A Subsonic server that lists `apiKeyAuthentication`: a key made in its
/// own settings instead of the password (`MusicServers.signIn(to:)` gives
/// this one then).
public struct SubsonicAPIKeySignIn: APIKeySignIn {
    let base: SubsonicSignIn

    public init(server: DetectedServer, identity: ClientIdentity,
                transport: any HTTPTransport = URLSessionTransport()) {
        base = SubsonicSignIn(server: server, identity: identity, transport: transport)
    }

    public var server: DetectedServer { base.server }

    public func signIn(username: String, password: String) async throws -> ServerCredentials {
        try await base.signIn(username: username, password: password)
    }

    /// A ping with `apiKey` and no `u` (with `u` the spec makes it error
    /// 43), then tokenInfo for whose key it is. A wrong key is 44:
    /// .unauthorized.
    public func signIn(apiKey: String) async throws -> ServerCredentials {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw MusicServerError.unauthorized }
        let secret = ServerSecret.subsonicAPIKey(key)
        let connection = base.anonymous.with(auth: SubsonicConnection.auth(secret, user: ""))
        let ping = try await connection.answer("ping", timeout: 15)
        guard ping.isOK else { throw SubsonicConnection.error(ping.error) }
        let info = try await connection.call("tokenInfo", timeout: 15)
        guard let user = info.tokenInfo?.username, !user.isEmpty else {
            throw MusicServerError.decoding("tokenInfo names no user")
        }
        return try await base.session(secret, user: user, ping: ping)
    }
}
