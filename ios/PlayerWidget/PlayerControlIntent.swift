import AppIntents

@available(iOS 17.0, *)
struct PlayerControlIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Control music playback"
    static var openAppWhenRun = false

    @Parameter(title: "Action") var action: String

    init() { action = "toggle" }
    init(_ action: String) { self.action = action }

    func perform() async throws -> some IntentResult {
        #if !PLAYER_WIDGET_EXTENSION
        _ = await PlayerWidgetBridge.shared.perform(action)
        #endif
        return .result()
    }
}

/// The Play or Pause control: on plays, off pauses.
@available(iOS 18.0, *)
struct PlaybackToggleIntent: SetValueIntent, AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause"
    static let isDiscoverable = false

    @Parameter(title: "Playing") var value: Bool

    func perform() async throws -> some IntentResult {
        #if !PLAYER_WIDGET_EXTENSION
        // Without the app group the control never learns what plays.
        let command = PlayerWidgetState.container == nil ? "toggle" : value ? "play" : "pause"
        _ = await PlayerWidgetBridge.shared.perform(command)
        #endif
        return .result()
    }
}
