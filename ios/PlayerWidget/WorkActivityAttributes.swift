import ActivityKit
import AppIntents

enum WorkKind {
    /// The download queue; actions and transfers bring their own names.
    static let downloads = "downloads"
}

/// What a Live Activity of downloads, an action on many songs or a
/// Mornye Link transfer shows. The app writes it, the widget extension draws it.
@available(iOS 17.0, *)
struct WorkActivityAttributes: ActivityAttributes {
    enum Phase: String, Codable {
        case running
        /// The person paused it.
        case paused
        /// iOS put the app to sleep.
        case waiting
    }

    struct ContentState: Codable, Hashable {
        var title = ""
        /// The artist, or the song a longer run is at.
        var detail = ""
        /// How far it is in a few letters: "78%", or "12/25" songs.
        var short = ""
        /// Speed and time left, when known.
        var status = ""
        var percent = 0
        var phase = Phase.running
        /// The cover's file in the folder shared with the widgets, or empty.
        var cover = ""
    }

    let kind: String
    /// Names of the buttons and states, in the app's language.
    let labels: [String: String]
}

/// A button of the activity. The system runs it in the app.
@available(iOS 17.0, *)
struct WorkControlIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause, resume or cancel"
    static let isDiscoverable = false

    @Parameter(title: "Action") var action: String
    @Parameter(title: "Work") var kind: String

    init() {}
    init(_ action: String, kind: String) {
        self.action = action
        self.kind = kind
    }

    func perform() async throws -> some IntentResult {
        #if !PLAYER_WIDGET_EXTENSION
        await WorkActivities.shared.control(action, kind: kind)
        #endif
        return .result()
    }
}
