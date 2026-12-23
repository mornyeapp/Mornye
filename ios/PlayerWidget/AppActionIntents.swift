import AppIntents

/// App actions that Siri, the Shortcuts app and the controls of the widget
/// extension share. The system runs them in the app, not in the extension.
@available(iOS 16.0, *)
struct ShuffleLibraryIntent: AudioStartingIntent {
    static let title: LocalizedStringResource = "Shuffle the Library"
    static let description: IntentDescription? = IntentDescription("Plays the songs in your Library in random order.")

    func perform() async throws -> some IntentResult {
        #if !PLAYER_WIDGET_EXTENSION
        guard await AppActionsBridge.shared.run("shuffle") else { throw AppActionError.nothingPlayed }
        #endif
        return .result()
    }
}

@available(iOS 17.0, *)
extension ShuffleLibraryIntent: AudioPlaybackIntent {}

@available(iOS 16.0, *)
struct IdentifySongIntent: AppIntent {
    static let title: LocalizedStringResource = "Identify a Song"
    static let description: IntentDescription? = IntentDescription("Opens the app and listens for the song playing nearby.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        #if !PLAYER_WIDGET_EXTENSION
        _ = await AppActionsBridge.shared.run("recognize")
        #endif
        return .result()
    }
}

/// What Siri says when an action did not start any music.
@available(iOS 16.0, *)
enum AppActionError: Error, CustomLocalizedStringResourceConvertible {
    case nothingPlayed

    var localizedStringResource: LocalizedStringResource {
        "No music started. Open the app to see if your Library has songs."
    }
}
