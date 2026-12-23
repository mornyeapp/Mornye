import AppIntents

@available(iOS 16.0, *)
struct PlayMusicIntent: AudioStartingIntent {
    static let title: LocalizedStringResource = "Play Music"
    static let description: IntentDescription? = IntentDescription("Plays a song, album, artist or playlist by its name.")
    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$name)") }

    @Parameter(title: "Name", description: "A song, album, artist or playlist",
               requestValueDialog: "What do you want to hear?")
    var name: String

    func perform() async throws -> some IntentResult {
        guard await AppActionsBridge.shared.play(name) else { throw AppActionError.nothingPlayed }
        return .result()
    }
}

@available(iOS 17.0, *)
extension PlayMusicIntent: AudioPlaybackIntent {}

@available(iOS 16.0, *)
struct ContinuePlayingIntent: AudioStartingIntent {
    static let title: LocalizedStringResource = "Continue Playing"
    static let description: IntentDescription? = IntentDescription("Goes on with the music you played last.")

    func perform() async throws -> some IntentResult {
        guard await AppActionsBridge.shared.play("") else { throw AppActionError.nothingPlayed }
        return .result()
    }
}

@available(iOS 17.0, *)
extension ContinuePlayingIntent: AudioPlaybackIntent {}

@available(iOS 16.0, *)
struct PlayLovedIntent: AudioStartingIntent {
    static let title: LocalizedStringResource = "Play Loved"
    static let description: IntentDescription? = IntentDescription("Plays the songs you loved.")

    func perform() async throws -> some IntentResult {
        guard await AppActionsBridge.shared.run("loved") else { throw AppActionError.nothingPlayed }
        return .result()
    }
}

@available(iOS 17.0, *)
extension PlayLovedIntent: AudioPlaybackIntent {}

@available(iOS 16.0, *)
struct IdentifySongIntent: AppIntent {
    static let title: LocalizedStringResource = "Identify a Song"
    static let description: IntentDescription? = IntentDescription("Opens the app and listens for the song playing nearby.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        _ = await AppActionsBridge.shared.run("recognize")
        return .result()
    }
}

@available(iOS 16.0, *)
struct SearchMusicIntent: AppIntent {
    static let title: LocalizedStringResource = "Search Music"
    static let description: IntentDescription? = IntentDescription("Opens the app and searches for the words you give.")
    static let openAppWhenRun = true
    static var parameterSummary: some ParameterSummary { Summary("Search for \(\.$words)") }

    @Parameter(title: "Words", requestValueDialog: "What do you want to find?")
    var words: String

    func perform() async throws -> some IntentResult {
        _ = await AppActionsBridge.shared.search(words)
        return .result()
    }
}

/// The phrases Siri knows without any setup. They also fill the app's row in
/// the Shortcuts app and the choices of the Action button.
@available(iOS 16.0, *)
struct MornyeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayMusicIntent(),
            phrases: [
                "Play music with \(.applicationName)", "Play music in \(.applicationName)",
                "Play a song in \(.applicationName)", "Play something in \(.applicationName)",
            ],
            shortTitle: "Play Music", systemImageName: "music.note"
        )
        AppShortcut(
            intent: ContinuePlayingIntent(),
            phrases: [
                "Continue playing in \(.applicationName)", "Resume \(.applicationName)",
                "Resume my music in \(.applicationName)",
            ],
            shortTitle: "Continue Playing", systemImageName: "play.fill"
        )
        AppShortcut(
            intent: ShuffleLibraryIntent(),
            phrases: [
                "Shuffle my Library in \(.applicationName)", "Shuffle my music in \(.applicationName)",
                "Shuffle \(.applicationName)",
            ],
            shortTitle: "Shuffle the Library", systemImageName: "shuffle"
        )
        AppShortcut(
            intent: PlayLovedIntent(),
            phrases: [
                "Play Loved in \(.applicationName)", "Play my loved songs in \(.applicationName)",
            ],
            shortTitle: "Play Loved", systemImageName: "heart.fill"
        )
        AppShortcut(
            intent: IdentifySongIntent(),
            phrases: [
                "Identify a song with \(.applicationName)", "Identify this song with \(.applicationName)",
                "Recognize this song with \(.applicationName)",
            ],
            shortTitle: "Identify a Song", systemImageName: "waveform"
        )
        AppShortcut(
            intent: SearchMusicIntent(),
            phrases: [
                "Search in \(.applicationName)", "Search \(.applicationName)",
                "Find music in \(.applicationName)",
            ],
            shortTitle: "Search Music", systemImageName: "magnifyingglass"
        )
    }
}
