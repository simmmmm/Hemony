// An account kept, as a card in Settings › Accounts: the server's mark,
// its name, the kind and the user, the address, on every client. The cards
// first worked as radio buttons, with always one server active. Several on
// at once now (docs/MULTI-SERVER.md,
// step 4, "Ja"): the card is a switch's label (SettingsAccountSection),
// the switch at its end as on every settings row, the last one on unable
// to go off. Linux's twin is Preferences.swift's accountRow, an
// AdwSwitchRow, in the same order and words (docs/design/settings.md,
// SYSTEM.md's "Account cards").

import JukeboxKit
import SwiftUI

struct AccountCard: View {
    let account: ServerCredentials
    let isActive: Bool

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            KindMark(account: account, isActive: isActive)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                // The name in the serif, as a sleeve's title (tells 3).
                Text(verbatim: ServerWords.name(of: account))
                    .font(.serif(.body))
                    .foregroundStyle(.primary)
                Text(verbatim: "\(ServerWords.product(account.kind, version: account.serverVersion)) · \(account.userName)")
                    .desktopFont(Tokens.Size.fact13.size, phone: .footnote)
                    .foregroundStyle(.secondary)
                Text(verbatim: account.serverURL.absoluteString)
                    .desktopFont(Tokens.Size.fact13.size, phone: .footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                // Plain http away from home, said once at sign-in
                // ("This Server Isn't Secure") and kept in view here.
                if account.isInsecure {
                    Label(InsecureServerWords.note, systemImage: "lock.open")
                        .desktopFont(Tokens.Size.fact13.size, phone: .footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, Theme.Space.xs)
    }
}

/// The server's own mark in a round label (ServerWords.logo): in its
/// colours on the cards on, grey on the others, as the sign-in page
/// shows the marks.
private struct KindMark: View {
    let account: ServerCredentials
    let isActive: Bool

    var body: some View {
        let ink = isActive ? Theme.accent : Color.secondary
        Image("Server\(ServerWords.logo(of: account))")
            .resizable()
            .scaledToFit()
            .frame(width: 18, height: 18)
            .grayscale(isActive ? 0 : 1)
            .opacity(isActive ? 1 : 0.65)
            .frame(width: 32, height: 32)
            .background(Circle().fill(ink.opacity(0.12)))
            .accessibilityHidden(true)
    }
}
