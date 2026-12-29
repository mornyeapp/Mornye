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
        /// Songs of the run that have ended, and all of them; 0 when unknown.
        var done = 0
        var total = 0
        /// A letter for each song of a short run: d(one), f(ailed), n(ow) or
        /// w(aiting). ActivityKit takes 4 KB in all, so this stays small.
        var songs = ""
        /// Which of `songs` the cover belongs to.
        var current = 0
        /// Six hex digits for each of `songs`, or empty for a single color.
        var colors = ""
        /// Six hex digits for the current song, or empty.
        var tint = ""
        /// The app's cover shape: "shapes", "rounded" or "circle".
        var shape = ""
        /// What the numbers count: "songs", "percent" or "off".
        var count = ""
    }

    let kind: String
    /// Names of the buttons and states, in the app's language.
    let labels: [String: String]
}

@available(iOS 17.0, *)
extension WorkActivityAttributes.ContentState {
    /// An activity can outlive an update of the app, so every value may be missing.
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, into value: inout Value) {
            if let stored = try? values.decodeIfPresent(Value.self, forKey: key) { value = stored }
        }
        read(.title, into: &title)
        read(.detail, into: &detail)
        read(.short, into: &short)
        read(.status, into: &status)
        read(.percent, into: &percent)
        read(.phase, into: &phase)
        read(.cover, into: &cover)
        read(.done, into: &done)
        read(.total, into: &total)
        read(.songs, into: &songs)
        read(.current, into: &current)
        read(.colors, into: &colors)
        read(.tint, into: &tint)
        read(.shape, into: &shape)
        read(.count, into: &count)
    }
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
