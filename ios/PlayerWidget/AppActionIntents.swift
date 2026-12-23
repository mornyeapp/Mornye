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

/// A control can open the app only through an OpenIntent.
@available(iOS 18.0, *)
struct OpenAppActionIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open in Mornye"
    static let isDiscoverable = false

    @Parameter(title: "Action") var target: OpenAppAction

    init() {}
    init(_ target: OpenAppAction) { self.target = target }

    func perform() async throws -> some IntentResult {
        #if !PLAYER_WIDGET_EXTENSION
        _ = await AppActionsBridge.shared.run(target.rawValue)
        #endif
        return .result()
    }
}

/// The raw values are ids of lib/services/app_actions.dart.
@available(iOS 18.0, *)
enum OpenAppAction: String, AppEnum {
    case identify = "recognize"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Action"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.identify: "Identify a Song"]
}

/// What Siri says when an action did not start any music.
@available(iOS 16.0, *)
enum AppActionError: Error, CustomLocalizedStringResourceConvertible {
    case nothingPlayed

    var localizedStringResource: LocalizedStringResource {
        "No music started. Open the app to see if your Library has songs."
    }
}
