import AppIntents
import SwiftUI
import WidgetKit

/// The player widget on the Lock Screen. The system draws it in one color, so
/// only weight and opacity set the parts apart.
struct AccessoryPlayerView: View {
    let entry: PlayerEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var state: PlayerWidgetState { entry.state }

    // Without the app group the song is unknown, but the button still works.
    private var knowsSong: Bool { state.canPlay || PlayerWidgetState.container != nil }
    private var title: String { state.title.isEmpty ? "Mornye" : state.title }
    private var detail: String {
        if state.canPlay { return entry.configuration.showArtist ? state.artist : state.album }
        return knowsSong ? "Choose music in the app" : "Play or pause"
    }
    private var symbol: String { !knowsSong ? "playpause.fill" : state.playing ? "pause.fill" : "play.fill" }

    var body: some View {
        content
            .containerBackground(for: .widget) { Color.clear }
            .widgetURL(URL(string: "mornye://player"))
    }

    @ViewBuilder private var content: some View {
        if family == .accessoryInline {
            Label(state.canPlay && !detail.isEmpty ? "\(title) • \(detail)" : title, systemImage: "music.note")
        } else if family == .accessoryCircular, entry.configuration.layout == .covers {
            playButton {
                ZStack {
                    AccessoryWidgetBackground().clipShape(Circle())
                    if state.canPlay { AccessoryRing(state: state) }
                    if state.playing || knowsSong && !state.canPlay {
                        MornyeMark().fill(.white).frame(width: 30, height: 30).widgetAccentable()
                    } else {
                        Image(systemName: symbol).font(.title2.weight(.semibold)).foregroundStyle(.white).widgetAccentable()
                    }
                }
            }
        } else if family == .accessoryRectangular, entry.configuration.layout == .covers {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline).lineLimit(state.canPlay && state.part == nil ? 2 : 1).widgetAccentable()
                if !detail.isEmpty {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(state.canPlay ? 1 : 2)
                }
                if state.canPlay, state.part != nil {
                    PlayerLine(state: state).tint(.white).padding(.top, 5)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else if family == .accessoryCircular {
            playButton {
                ZStack {
                    // A tinted widget would turn the cover into a plain disc.
                    if let image = entry.artworkImage, renderingMode != .accented {
                        Image(uiImage: image).resizable().scaledToFill()
                        Color.black.opacity(0.5)
                    } else {
                        AccessoryWidgetBackground()
                    }
                    Image(systemName: symbol)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .widgetAccentable()
                }
                .clipShape(Circle())
            }
        } else {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).lineLimit(state.canPlay ? 2 : 1).widgetAccentable()
                    if !detail.isEmpty {
                        Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(state.canPlay ? 1 : 2)
                    }
                }
                Spacer(minLength: 0)
                playButton {
                    ZStack {
                        AccessoryWidgetBackground()
                        Image(systemName: symbol).font(.body.weight(.semibold)).widgetAccentable()
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(Circle())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func playButton(@ViewBuilder label: () -> some View) -> some View {
        Button(intent: PlayerControlIntent("toggle"), label: label)
            .buttonStyle(.plain)
            .disabled(knowsSong && !state.canPlay)
            .accessibilityLabel(!knowsSong ? "Play or pause" : state.playing ? "Pause" : "Play")
    }
}

/// How far the song is, around the edge of the round size.
private struct AccessoryRing: View {
    let state: PlayerWidgetState

    var body: some View {
        Group {
            if let span = state.span {
                ProgressView(timerInterval: span, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            } else if let part = state.part {
                ProgressView(value: part)
            }
        }
        .progressViewStyle(.circular)
        .tint(.white)
        .accessibilityHidden(true)
    }
}
