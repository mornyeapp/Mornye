import AppIntents
import SwiftUI
import WidgetKit

/// Controls for Control Center, the Lock Screen and the Action button.
@available(iOS 18.0, *)
struct PlaybackControl: ControlWidget {
    private struct Provider: ControlValueProvider {
        let previewValue = false
        func currentValue() async throws -> Bool { PlayerWidgetState.read().playing }
    }

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: PlayerWidgetState.playbackControlKind, provider: Provider()) { playing in
            ControlWidgetToggle("Mornye", isOn: playing, action: PlaybackToggleIntent()) { isOn in
                Label(isOn ? "Playing" : "Paused", systemImage: isOn ? "pause.fill" : "play.fill")
            }
        }
        .displayName("Play or Pause")
        .description("Plays or pauses your music.")
    }
}

@available(iOS 18.0, *)
struct ShuffleLibraryControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "MornyeShuffleLibrary") {
            ControlWidgetButton(action: ShuffleLibraryIntent()) {
                Label("Shuffle the Library", systemImage: "shuffle")
            }
        }
        .displayName("Shuffle the Library")
        .description("Plays the songs in your Library in random order.")
    }
}

@available(iOS 18.0, *)
struct IdentifySongControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "MornyeIdentifySong") {
            ControlWidgetButton(action: OpenAppActionIntent(.identify)) {
                Label("Identify a Song", systemImage: "waveform")
            }
        }
        .displayName("Identify a Song")
        .description("Opens the app and listens for the song playing nearby.")
    }
}
