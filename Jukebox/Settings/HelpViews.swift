// Help & Feedback on Apple's clients: Settings › About on the iPhone and
// the iPad, the Help menu on the Mac (and an iPad's keyboard), and quiet
// words under the sign-in form, where several users needed help first.
// Linux's are in Linux/App/Help.swift;
// what they all point at is Jukebox/App/Support.swift.

import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The entries, the same in Settings and in the Help menu: the website's
/// help page, GitHub's issues, the way to reach the developer once
/// `Support.contact` has one, and Copy Diagnostic Info.
struct HelpItems: View {
    let app: AppModel

    var body: some View {
        Link("Jukebox Help", destination: Support.help)
        Link("Report a Problem", destination: Support.issues)
        if let contact = Support.contactURL {
            Link("Contact Support", destination: contact)
        }
        CopyDiagnosticsButton(app: app)
    }
}

/// Copy Diagnostic Info: the version and build, the client, the system, the
/// kind of server and Enhance Radio on or off (Support.diagnostics), to paste
/// into a report. It says "Copied" for a moment.
struct CopyDiagnosticsButton: View {
    let app: AppModel
    @State private var isCopied = false

    var body: some View {
        Button(isCopied ? "Copied" : "Copy Diagnostic Info") {
            let info = Bundle.main.infoDictionary
            let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
            let build = info?["CFBundleVersion"] as? String ?? "1"
            let text = Support.diagnostics(version: "\(short) (\(build))", client: Device.model,
                                           account: app.credentials, enhanceRadio: app.settings.enhancesRadio)
            #if os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            #else
            UIPasteboard.general.string = text
            #endif
            isCopied = true
            Task {
                try? await Task.sleep(for: .seconds(2))
                isCopied = false
            }
        }
    }
}

/// Under the sign-in form, on every step: grey words, never a second
/// button beside Sign In. On the first page also "No server yet?", for
/// whoever came without one (`noServer`).
struct SignInHelp: View {
    var noServer = false

    @Environment(AppModel.self) private var app
    @Environment(\.isWide) private var isWide
    @State private var isExplaining = false

    var body: some View {
        // One line, "No server yet? · Trouble signing in? · Copy Diagnostic
        // Info", where it fits, so the page fits a 900 high window; two
        // where the page is narrow (the iPhone), as Linux's label wraps.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.s) {
                firstWords
                dot
                copy
            }
            VStack(spacing: 0) {
                HStack(spacing: Theme.Space.s) {
                    firstWords
                }
                copy
            }
        }
        .buttonStyle(.plain)
        .desktopFont(Tokens.Size.fact13.size, phone: .footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $isExplaining) {
            NoServerView()
        }
    }

    @ViewBuilder private var firstWords: some View {
        if noServer {
            Button("No server yet?") { isExplaining = true }
                .tappable(isWide)
            dot
        }
        Link("Trouble signing in?", destination: Support.signInHelp)
            .tappable(isWide)
    }

    private var copy: some View {
        CopyDiagnosticsButton(app: app)
            .tappable(isWide)
    }

    private var dot: some View {
        Text(verbatim: "·")
            .accessibilityHidden(true)
    }
}

private extension View {
    /// A finger's 44 on the iPhone; a pointer needs less.
    func tappable(_ isWide: Bool) -> some View {
        frame(minHeight: isWide ? 28 : 44)
            .contentShape(.rect)
            .fixedSize()
    }
}

/// "No server yet?": what a music server is, and where to get one, for the
/// many who open Jukebox and go no further than the sign-in. The same words as Linux's dialog
/// (SignInPage.explainServers); laid out as Better Radio's sheet.
private struct NoServerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isWide) private var isWide

    var body: some View {
        VStack(spacing: Theme.Space.l) {
            Text("No Server Yet?")
                .desktopFont(Tokens.Size.pageTitle.size, design: .serif, phone: .serif(.largeTitle))
                .accessibilityAddTraits(.isHeader)
            // The links in the brand's accent, as the page under the sheet.
            Text("Jukebox plays music from your own music server: a program that runs on your computer or NAS and holds your music files. [Jellyfin](https://jellyfin.org) and [Navidrome](https://www.navidrome.org) are free, and Plex and Emby work too.")
                .desktopFont(Tokens.Size.body15.size, phone: .body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .tint(Color(AccentTokens.brand.accent))
            Button("Done") { dismiss() }
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .padding(.top, Theme.Space.s)
        }
        .padding(isWide ? Theme.Space.xxl : Theme.Space.xl)
        .frame(maxWidth: isWide ? 440 : .infinity)
        #if os(iOS)
        .presentationDetents([.medium])
        #endif
    }
}
