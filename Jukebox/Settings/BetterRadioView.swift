// Better Radio: the one step after the first sign-in, and once after the
// update for those who never chose: on by default, said briefly during
// onboarding, ListenBrainz and AcousticBrainz both on or both off. Turn On is the default and the prominent one; Not Now
// turns Enhance Radio off. Either way it is not asked again: Settings ›
// Radio changes it later. As Linux's dialog (BetterRadio.swift there): the
// arch, the title in the sleeves' serif, three short sentences, two buttons.

import SwiftUI

struct BetterRadioView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(RadioController.self) private var radio
    @Environment(\.isWide) private var isWide
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        layout
            .frame(maxWidth: isWide ? 440 : .infinity)
            // Asked, not dismissed: a swipe would leave it unanswered.
            .interactiveDismissDisabled()
            #if os(iOS)
            .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
            #endif
    }

    /// On the iPhone and the iPad the words scroll and the buttons stay under
    /// them: the sheet closes by its buttons alone, so they have to be in
    /// reach at every text size. A Mac's sheet is as tall as what is in it.
    @ViewBuilder private var layout: some View {
        #if os(iOS)
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ScrollView {
                    words
                        .padding(isWide ? Theme.Space.xxl : Theme.Space.xl)
                        // In the middle of the space over the buttons while
                        // they fit it.
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            buttons
                .padding(.top, Theme.Space.s)
                .padding([.horizontal, .bottom], isWide ? Theme.Space.xxl : Theme.Space.xl)
        }
        #else
        VStack(spacing: Theme.Space.l) {
            words
            buttons
                .padding(.top, Theme.Space.s)
        }
        .padding(isWide ? Theme.Space.xxl : Theme.Space.xl)
        #endif
    }

    private var words: some View {
        VStack(spacing: Theme.Space.l) {
            // The station's light: the radio is what this is about.
            ArchMark(size: isWide ? 56 : 64)
            Text("Better Radio")
                .desktopFont(Tokens.Size.pageTitle.size, design: .serif, phone: .serif(.largeTitle))
                .accessibilityAddTraits(.isHeader)
            Text("To find music that sounds alike, Hemony sends the artist, song and album names in your library to ListenBrainz, and asks MusicBrainz for genres and AcousticBrainz how each song sounds. Nothing about your music server, your sign-in or this device is sent.")
                .desktopFont(Tokens.Size.body15.size, phone: .body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var buttons: some View {
        VStack(spacing: Theme.Space.s) {
            Button {
                choose(true)
            } label: {
                Text("Turn On")
                    .frame(maxWidth: isWide ? 200 : .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("betterRadio.turnOn")
            Button("Not Now") { choose(false) }
                .controlSize(.large)
                .accessibilityIdentifier("betterRadio.notNow")
        }
    }

    /// Both together, ListenBrainz and AcousticBrainz, and the choice kept: the
    /// sheet's binding (radioChoiceMade) then closes it.
    private func choose(_ on: Bool) {
        settings.enhanceRadio = on
        settings.radioChoiceMade = true
        radio.enhanceRadioChanged()
    }
}
