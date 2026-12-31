import AppIntents
import SwiftUI
import WidgetKit

enum PlayerWidgetAppearance: String, AppEnum {
    case artwork, light, dark
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Appearance"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .artwork: "Artwork colors", .light: "Light", .dark: "Dark",
    ]
}

enum PlayerWidgetLayout: String, AppEnum {
    case covers, classic
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Layout"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .covers: "Covers", .classic: "Classic",
    ]
}

enum PlayerWidgetCoverShape: String, AppEnum {
    case app, soft, rounded, circle
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Cover shape"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .app: "App setting", .soft: "Soft shape", .rounded: "Rounded", .circle: "Circle",
    ]
}

struct PlayerWidgetConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Player appearance"
    static var description = IntentDescription("Choose the colors and details shown in your music widget.")
    // iOS lists the options in this order.
    @Parameter(title: "Layout", default: .covers) var layout: PlayerWidgetLayout
    @Parameter(title: "Appearance", default: .artwork) var appearance: PlayerWidgetAppearance
    @Parameter(title: "Cover shape", default: .app) var coverShape: PlayerWidgetCoverShape
    @Parameter(title: "Show artist name", default: true) var showArtist: Bool
    @Parameter(title: "Show next songs", default: true) var showNext: Bool

    static var parameterSummary: some ParameterSummary {
        When(\.$layout, .equalTo, .classic) {
            Summary {
                \.$layout
                \.$appearance
                \.$showArtist
            }
        } otherwise: {
            Summary {
                \.$layout
                \.$appearance
                \.$coverShape
                \.$showArtist
                \.$showNext
            }
        }
    }
}

struct PlayerEntry: TimelineEntry {
    let date: Date
    let state: PlayerWidgetState
    let configuration: PlayerWidgetConfiguration
    let artworkImage: UIImage?
    var nextImages: [UIImage?] = []
    var recentImages: [UIImage?] = []

    /// Reads the covers from the shared folder.
    static func made(of state: PlayerWidgetState, _ configuration: PlayerWidgetConfiguration) -> PlayerEntry {
        func image(_ url: URL?) -> UIImage? { url.flatMap { try? Data(contentsOf: $0) }.flatMap { UIImage(data: $0) } }
        func images(_ entries: [any PlayerWidgetCovered]) -> [UIImage?] { entries.map { image(PlayerWidgetState.file($0.cover)) } }
        var (state, artwork) = (state, image(state.artworkURL))
        // The state of an earlier version of the app has no tone.
        if state.tone == nil { state.tone = artwork?.cgImage.flatMap { CoverTone($0) } }
        let hasCovers = configuration.layout == .covers
        return PlayerEntry(date: .now, state: state, configuration: configuration, artworkImage: artwork,
                           nextImages: hasCovers && configuration.showNext ? images(state.next) : [],
                           recentImages: hasCovers && state.isMornye ? images(state.recent) : [])
    }
}

struct PlayerTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PlayerEntry {
        PlayerEntry(date: .now, state: preview(like: .read()), configuration: PlayerWidgetConfiguration(), artworkImage: nil)
    }

    func snapshot(for configuration: PlayerWidgetConfiguration, in context: Context) async -> PlayerEntry {
        let state = PlayerWidgetState.read()
        let isEmpty = !state.canPlay && !(state.isMornye && !state.recent.isEmpty)
        return PlayerEntry.made(of: context.isPreview && isEmpty ? preview(like: state) : state, configuration)
    }

    private func preview(like state: PlayerWidgetState) -> PlayerWidgetState {
        var value = PlayerWidgetState.preview
        value.style = state.style
        return value
    }

    func timeline(for configuration: PlayerWidgetConfiguration, in context: Context) async -> Timeline<PlayerEntry> {
        Timeline(entries: [PlayerEntry.made(of: .read(), configuration)], policy: .never)
    }
}

/// The classic layout: the cover beside or above the names, on a plain card.
struct PlayerWidgetView: View {
    let entry: PlayerEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetContentMargins) private var margins
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var hasBackground

    /// CarPlay and StandBy leave the card out, so dark names would lie on their dark screen.
    private var bare: Bool { renderingMode == .fullColor && !hasBackground }
    private var isLight: Bool { entry.configuration.appearance == .light && !bare }
    private var foreground: Color { isLight ? Color(red: 0.10, green: 0.09, blue: 0.12) : .white }
    private var background: Color {
        switch entry.configuration.appearance {
        case .light: return Color(red: 0.96, green: 0.95, blue: 0.97)
        case .dark: return Color(red: 0.11, green: 0.10, blue: 0.13)
        case .artwork:
            let value = entry.state.background
            return Color(red: Double((value >> 16) & 255) / 255,
                         green: Double((value >> 8) & 255) / 255,
                         blue: Double(value & 255) / 255)
        }
    }

    var body: some View {
        GeometryReader { bounds in
            if family.isWide {
                let side = family == .systemMedium ? min(116, bounds.size.height) : bounds.size.height
                HStack(spacing: 16) {
                    artwork.frame(width: side, height: side)
                    VStack(alignment: .leading, spacing: 8) {
                        metadata
                        Spacer(minLength: 0)
                        controls
                    }
                }
            } else if family.isLarge {
                VStack(alignment: .leading, spacing: 12) {
                    artwork.frame(maxWidth: .infinity, maxHeight: .infinity)
                    metadata
                    controls
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top) {
                        artwork.frame(width: max(44, bounds.size.height - 76), height: max(44, bounds.size.height - 76))
                        Spacer(minLength: 4)
                        Image(systemName: "music.note").font(.system(size: 19, weight: .semibold)).opacity(0.8)
                    }
                    Spacer(minLength: 0)
                    HStack(alignment: .bottom, spacing: 6) {
                        metadata
                        Spacer(minLength: 0)
                        control(entry.state.playing ? "pause" : "play", symbol: entry.state.playing ? "pause.fill" : "play.fill", prominent: true, enabled: entry.state.canPlay)
                    }
                }
            }
        }
        .padding(margins)
        .foregroundStyle(foreground)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [background.opacity(0.88), background], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .widgetURL(URL(string: "mornye://player"))
    }

    private var artwork: some View {
        Group {
            if let image = entry.artworkImage {
                if #available(iOS 18.0, *) {
                    Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFit()
                } else {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            } else {
                RoundedRectangle(cornerRadius: 12).fill(foreground.opacity(0.08))
                    .overlay(Image(systemName: "music.note").font(.system(size: 32, weight: .medium)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(entry.state.title.isEmpty ? "Mornye Player" : entry.state.title)
                .font(.system(size: family == .systemSmall ? 14 : 17, weight: .semibold))
                .lineLimit(family == .systemMedium ? 2 : 1)
                .minimumScaleFactor(0.85)
            if entry.configuration.showArtist {
                Text(entry.state.canPlay ? entry.state.artist : "Choose music in the app")
                    .font(.system(size: family == .systemSmall ? 12 : 14))
                    .foregroundStyle(foreground.opacity(0.7)).lineLimit(1)
            }
        }
    }

    private var controls: some View {
        HStack {
            control("previous", symbol: "backward.fill", enabled: entry.state.canPlay && entry.state.canPrevious)
            Spacer(minLength: 4)
            control(entry.state.playing ? "pause" : "play", symbol: entry.state.playing ? "pause.fill" : "play.fill", prominent: true, enabled: entry.state.canPlay)
            Spacer(minLength: 4)
            control("next", symbol: "forward.fill", enabled: entry.state.canPlay && entry.state.canNext)
        }
    }

    private func control(_ action: String, symbol: String, prominent: Bool = false, enabled: Bool) -> some View {
        Button(intent: PlayerControlIntent(action == "play" || action == "pause" ? "toggle" : action)) {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 19 : 20, weight: .semibold))
                .frame(width: family == .systemSmall ? 36 : 44, height: family == .systemSmall ? 36 : 44)
                // A tinted widget draws both in one color, which would hide the symbol.
                .foregroundStyle(prominent && renderingMode != .accented ? bare ? .black : background : foreground)
                .background(prominent ? foreground.opacity(renderingMode == .accented ? 0.25 : 1) : .clear, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(action == "previous" ? "Previous track" : action == "next" ? "Next track" : action == "pause" ? "Pause" : "Play")
    }
}

extension WidgetFamily {
    /// The medium size and the extra large one of an iPad.
    var isWide: Bool { self == .systemMedium || self == .systemExtraLarge }

    /// The large size and the tall extra large one.
    var isLarge: Bool {
        if #available(iOS 27.0, *), self == .systemExtraLargePortrait { return true }
        return self == .systemLarge
    }
}

/// The Lock Screen sizes have their own layout.
struct PlayerWidgetContent: View {
    let entry: PlayerEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryRectangular, .accessoryCircular, .accessoryInline: AccessoryPlayerView(entry: entry)
        default:
            if entry.configuration.layout == .classic {
                PlayerWidgetView(entry: entry)
            } else if entry.state.isMornye {
                MornyePlayerView(entry: entry)
            } else {
                CoverPlayerView(entry: entry)
            }
        }
    }
}

@main
struct MornyeWidgets: WidgetBundle {
    var body: some Widget {
        MornyePlayerWidget()
        WorkLiveActivity()
        if #available(iOS 18.0, *) {
            PlaybackControl()
            ShuffleLibraryControl()
            IdentifySongControl()
        }
    }
}

struct MornyePlayerWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: PlayerWidgetState.kind, intent: PlayerWidgetConfiguration.self, provider: PlayerTimelineProvider()) { entry in
            PlayerWidgetContent(entry: entry)
        }
        .configurationDisplayName("Mornye Player")
        .description("Your music, artwork, and playback controls.")
        .supportedFamilies(families)
        // Covers reach the edges; the classic layout keeps its margins itself.
        .contentMarginsDisabled()
    }

    private var families: [WidgetFamily] {
        let all: [WidgetFamily] = [
            .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline,
        ]
        if #available(iOS 27.0, *) { return all + [.systemExtraLargePortrait] }
        return all
    }
}
