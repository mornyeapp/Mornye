import AppIntents
import SwiftUI
import WidgetKit

/// How a cover is cut. The raw values are the app's names for its setting.
enum CoverCut: String {
    case soft = "shapes"
    case rounded
    case circle

    /// The app's choice; rounded until it has said one.
    init(app name: String) { self = Self(rawValue: name) ?? .rounded }

    func shape(corner: CGFloat) -> AnyShape {
        switch self {
        case .soft: AnyShape(SoftCookie())
        case .rounded: AnyShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        case .circle: AnyShape(Circle())
        }
    }
}

/// A round shape with nine soft lobes.
struct SoftCookie: Shape {
    func path(in rect: CGRect) -> Path {
        let count = 96, depth = 0.08
        let radius = min(rect.width, rect.height) / 2
        let points = (0..<count).map { index -> CGPoint in
            let angle = Double(index) / Double(count) * 2 * .pi
            let reach = (1 - depth + depth * cos(9 * angle)) * radius
            return CGPoint(x: rect.midX + sin(angle) * reach, y: rect.midY - cos(angle) * reach)
        }
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        var path = Path()
        path.move(to: middle(points[count - 1], points[0]))
        for index in 0..<count {
            path.addQuadCurve(to: middle(points[index], points[(index + 1) % count]), control: points[index])
        }
        path.closeSubpath()
        return path
    }
}

/// The app's mark, the sign of its icon.
struct MornyeMark: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 60
        var lines = Path()
        for line in [[(30, 9), (30, 50)], [(18, 39), (30, 51), (42, 39)], [(15, 18), (15, 28)], [(45, 18), (45, 28)]] {
            lines.addLines(line.map { CGPoint(x: rect.midX + CGFloat($0.0 - 30) * scale, y: rect.midY + CGFloat($0.1 - 30) * scale) })
        }
        return lines.strokedPath(StrokeStyle(lineWidth: 7 * scale, lineCap: .round, lineJoin: .round))
    }
}

/// The colors of the player widget, from the cover or from the chosen appearance.
struct PlayerPalette {
    let card: Color
    let text: Color
    let quiet: Color
    let accent: Color
    let onAccent: Color
    let tonal: Color

    init(_ tone: CoverTone, _ appearance: PlayerWidgetAppearance) {
        let dark = appearance != .light
        text = tone.text(dark: dark)
        quiet = tone.quiet(dark: dark)
        accent = tone.accent(dark: dark)
        onAccent = tone.onAccent(dark: dark)
        switch appearance {
        case .artwork: (card, tonal) = (tone.card(dark: true), tone.tonal(dark: true))
        case .light: (card, tonal) = (Color(red: 0.96, green: 0.95, blue: 0.97), Color(red: 0.88, green: 0.87, blue: 0.90))
        case .dark: (card, tonal) = (Color(red: 0.11, green: 0.10, blue: 0.13), Color(red: 0.23, green: 0.22, blue: 0.26))
        }
    }
}

/// A cover cut to shape, or a quiet tile where there is none.
struct CoverTile<Empty: View>: View {
    let image: UIImage?
    let side: CGFloat
    let cut: CoverCut
    let fill: Color
    var corner: CGFloat?
    var isGray = false
    @ViewBuilder let empty: Empty
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Group {
            if let image {
                CoverImage(image: image, isGray: isGray)
            } else {
                // A tinted widget draws every color as one, so there the fill is thin.
                Rectangle().fill(fill).opacity(mode == .accented ? 0.2 : 1).overlay { empty }
            }
        }
        .frame(width: side, height: side)
        .clipShape(cut.shape(corner: corner ?? side * 0.2))
        .accessibilityHidden(true)
    }
}

/// The picture itself, which a tinted or clear widget shows in its colors or in gray.
struct CoverImage: View {
    let image: UIImage
    var isGray = false
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Color.clear.overlay {
            if #available(iOS 18.0, *) {
                // The system's own gray leaves the dark parts see-through.
                Image(uiImage: isGray && mode == .accented ? image.gray : image)
                    .resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill()
            } else {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .clipped()
    }
}

private extension UIImage {
    var gray: UIImage {
        guard let picture = cgImage, let context = CGContext(
            data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return self }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        return context.makeImage().map { UIImage(cgImage: $0, scale: scale, orientation: imageOrientation) } ?? self
    }
}

/// Moves by itself while the song plays; nothing without a duration.
struct PlayerLine: View {
    let state: PlayerWidgetState

    var body: some View {
        Group {
            if let span = state.span {
                ProgressView(timerInterval: span, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            } else if let part = state.part {
                ProgressView(value: part)
            }
        }
        .progressViewStyle(.linear)
        .accessibilityHidden(true)
    }
}

/// The player widget made of covers: the song fills it or lies on the next ones.
struct CoverPlayerView: View {
    let entry: PlayerEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.showsWidgetContainerBackground) private var hasBackground

    private var state: PlayerWidgetState { entry.state }
    /// Without the card, a tinted widget or the night stand, the cover is part of the content.
    private var bare: Bool { mode != .fullColor || !hasBackground }

    var body: some View {
        GeometryReader { bounds in
            if family == .systemSmall, mode == .fullColor, !hasBackground, state.canPlay {
                GlancePlayerContent(entry: entry, size: bounds.size)
            } else {
                CoverPlayerContent(entry: entry, family: family, size: bounds.size, bare: bare)
            }
        }
        .containerBackground(for: .widget) { CoverPlayerBackground(entry: entry, family: family) }
        .widgetURL(URL(string: "mornye://player"))
    }
}

/// The measures the card and its content share.
private struct CoverPlayerLayout {
    let family: WidgetFamily
    let size: CGSize
    let songs: Int

    var scale: CGFloat { min(1, size.height / (family.isLarge ? 382 : 170)) }
    var row: CGFloat { 42 * scale }
    /// The cover at the top of the large size, down to the progress line.
    var header: CGFloat { size.height - (songs == 0 ? 34 : CGFloat(songs) * 52 + 50) * scale }
}

private extension WidgetFamily {
    /// How many of the next songs the size lists.
    var rows: Int { isLarge && self != .systemLarge ? 4 : 3 }
}

extension PlayerEntry {
    /// The Mornye look has one shape of its own until another is picked by hand.
    var cut: CoverCut {
        switch configuration.coverShape {
        case .app: state.isMornye ? .rounded : CoverCut(app: state.shape)
        case .soft: .soft
        case .rounded: .rounded
        case .circle: .circle
        }
    }
}

private extension PlayerEntry {
    var palette: PlayerPalette { PlayerPalette(state.canPlay ? state.tone ?? .app : .app, configuration.appearance) }
    func nextSongs(_ most: Int) -> [PlayerWidgetState.Song] {
        configuration.showNext && state.canPlay ? Array(state.next.prefix(most)) : []
    }
    func nextImage(_ index: Int) -> UIImage? { index < nextImages.count ? nextImages[index] : nil }
}

/// The full card behind the content, with the cover melting into its tone.
struct CoverPlayerBackground: View {
    let entry: PlayerEntry
    let family: WidgetFamily

    var body: some View {
        let palette = entry.palette
        GeometryReader { bounds in
            let layout = CoverPlayerLayout(family: family, size: bounds.size, songs: entry.nextSongs(family.rows).count)
            let isLarge = family.isLarge
            palette.card.overlay(alignment: .top) {
                if entry.state.canPlay, !family.isWide {
                    CoverBackdrop(entry: entry)
                        .overlay {
                            LinearGradient(stops: [
                                .init(color: palette.card.opacity(0), location: isLarge ? 0.25 : 0.3),
                                .init(color: palette.card.opacity(isLarge ? 0.8 : 0.85), location: isLarge ? 0.78 : 0.72),
                                .init(color: palette.card, location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                        }
                        .frame(height: isLarge ? layout.header : bounds.size.height)
                }
            }
        }
    }
}

/// The cover from edge to edge, or the mark on a tone of its own.
private struct CoverBackdrop: View {
    let entry: PlayerEntry

    var body: some View {
        if let image = entry.artworkImage {
            CoverImage(image: image)
        } else {
            LinearGradient(colors: [entry.palette.accent.opacity(0.55), entry.palette.tonal], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay {
                    GeometryReader { bounds in
                        MornyeMark().fill(entry.palette.text.opacity(0.85))
                            .frame(width: bounds.size.height * 0.4, height: bounds.size.height * 0.4)
                            .position(x: bounds.size.width / 2, y: bounds.size.height * 0.32)
                    }
                }
        }
    }
}

struct CoverPlayerContent: View {
    let entry: PlayerEntry
    let family: WidgetFamily
    let size: CGSize
    let bare: Bool
    @Environment(\.widgetRenderingMode) private var mode

    private var state: PlayerWidgetState { entry.state }
    private var palette: PlayerPalette { entry.palette }
    private var text: Color { bare ? .white : palette.text }
    private var quiet: Color { bare ? .white.opacity(0.75) : palette.quiet }
    private var layout: CoverPlayerLayout { CoverPlayerLayout(family: family, size: size, songs: entry.nextSongs(family.rows).count) }
    // Without the app group the song is unknown, but the button still works.
    private var knowsSong: Bool { state.canPlay || PlayerWidgetState.container != nil }

    var body: some View {
        Group {
            if !state.canPlay {
                nothing
            } else if family == .systemMedium {
                medium
            } else if family == .systemExtraLarge {
                wide
            } else if family.isLarge {
                large
            } else {
                small
            }
        }
        .frame(width: size.width, height: size.height)
        .tint(bare ? .white : palette.accent)
        .environment(\.colorScheme, entry.configuration.appearance == .light && !bare ? .light : .dark)
    }

    private var small: some View {
        HStack(spacing: 8) {
            names(15, 12, spacing: 1)
            Spacer(minLength: 0)
            playButton(38 * layout.scale)
        }
        .padding(14 * layout.scale)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .background { if bare { fadingCover } }
    }

    private var medium: some View {
        let songs = entry.nextSongs(2).count
        let side = size.height - 32
        return HStack(spacing: 16) {
            ZStack(alignment: .leading) {
                if songs > 1 { nextCover(1, side * 0.68).opacity(0.6).offset(x: side * 0.594) }
                if songs > 0 { nextCover(0, side * 0.84).opacity(0.9).offset(x: side * 0.304) }
                CoverTile(image: entry.artworkImage, side: side, cut: entry.cut, fill: palette.tonal, corner: side * 0.138) {
                    MornyeMark().fill(text.opacity(0.85)).padding(side * 0.26)
                }
                .shadow(color: .black.opacity(mode == .accented ? 0 : 0.35), radius: 8, x: 4)
            }
            .frame(width: side * (songs > 1 ? 1.274 : songs > 0 ? 1.144 : 1), height: side, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                names(18, 14, spacing: 2, lines: state.part == nil ? 2 : 1)
                Spacer(minLength: 4)
                PlayerLine(state: state)
                Spacer(minLength: 4)
                HStack(spacing: 0) {
                    skipButton("previous")
                    Spacer(minLength: 0)
                    playButton(46 * layout.scale)
                    Spacer(minLength: 0)
                    skipButton("next")
                }
            }
            .padding(.vertical, 4)
        }
        .padding(16)
    }

    /// The medium size with room for a large cover and the next songs.
    private var wide: some View {
        let side = size.height - 32
        return HStack(spacing: 20) {
            CoverTile(image: entry.artworkImage, side: side, cut: entry.cut, fill: palette.tonal, corner: 20) {
                MornyeMark().fill(text.opacity(0.85)).padding(side * 0.26)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    names(21, 15, spacing: 2)
                    Spacer(minLength: 4)
                    skipButton("previous")
                    playButton(48)
                    skipButton("next").padding(.trailing, -8)
                }
                PlayerLine(state: state).padding(.vertical, 12)
                nextRows
            }
        }
        .padding(16)
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                names(21, 15, spacing: 2)
                Spacer(minLength: 4)
                skipButton("previous")
                playButton(48 * layout.scale)
                // The symbol, not its touch area, ends where the line does.
                skipButton("next").padding(.trailing, -8)
            }
            .padding(.bottom, 6)
            .frame(height: layout.header, alignment: .bottom)
            PlayerLine(state: state).padding(.top, 10 * layout.scale)
            nextRows.padding(.top, 14 * layout.scale)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .background(alignment: .top) { if bare { fadingCover.frame(height: layout.header) } }
    }

    private var nextRows: some View {
        let songs = entry.nextSongs(family.rows)
        return VStack(alignment: .leading, spacing: 10 * layout.scale) {
            ForEach(songs.indices, id: \.self) { index in
                HStack(spacing: 12) {
                    nextCover(index, layout.row)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(songs[index].title).font(.system(size: 15, weight: .semibold)).foregroundStyle(text)
                        if entry.configuration.showArtist, !songs[index].artist.isEmpty {
                            Text(songs[index].artist).font(.system(size: 13)).foregroundStyle(quiet)
                        }
                    }
                    .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// No song: the mark and where to find music.
    private var nothing: some View {
        let isMedium = family.isWide, isLarge = family.isLarge
        let side = isMedium ? size.height - 32 : size.height * (isLarge ? 0.5 : 0.42)
        let cover = CoverTile(image: nil, side: side, cut: entry.cut, fill: palette.tonal) {
            MornyeMark().fill(bare ? .white : palette.accent).padding(side * 0.24)
        }
        let words = VStack(alignment: isLarge ? .center : .leading, spacing: 3) {
            Text("Mornye Player").font(.system(size: family == .systemSmall ? 15 : 18, weight: .semibold)).foregroundStyle(text)
            Text(knowsSong ? "Choose music in the app" : "Play or pause")
                .font(.system(size: family == .systemSmall ? 12 : 14, weight: .medium)).foregroundStyle(quiet)
        }
        .lineLimit(2)
        .minimumScaleFactor(0.85)
        .layoutPriority(1)
        return Group {
            if isLarge {
                VStack(spacing: 20) {
                    cover
                    words
                    if !knowsSong { playButton(48) }
                }
            } else if isMedium {
                HStack(spacing: 18) {
                    cover
                    words
                    Spacer(minLength: 0)
                    if !knowsSong { playButton(46) }
                }
                .padding(16)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    cover
                    Spacer(minLength: 8)
                    HStack(spacing: 8) {
                        words
                        Spacer(minLength: 0)
                        if !knowsSong { playButton(38) }
                    }
                }
                .padding(14)
            }
        }
    }

    /// White names need more of the cover gone where no dark card is behind it.
    private var fadingCover: some View {
        CoverBackdrop(entry: entry).mask {
            LinearGradient(stops: [
                .init(color: .black, location: 0.15), .init(color: .black.opacity(0.15), location: 0.65), .init(color: .clear, location: 0.9),
            ], startPoint: .top, endPoint: .bottom)
        }
        .accessibilityHidden(true)
    }

    private func names(_ title: CGFloat, _ artist: CGFloat, spacing: CGFloat, lines: Int = 1) -> some View {
        let shows = entry.configuration.showArtist && !state.artist.isEmpty
        return VStack(alignment: .leading, spacing: spacing) {
            Text(state.title.isEmpty ? "Mornye Player" : state.title)
                .font(.system(size: title, weight: family == .systemSmall ? .semibold : .bold))
                .foregroundStyle(text)
                .lineLimit(shows ? lines : 2)
                .minimumScaleFactor(0.85)
                .widgetAccentable()
            if shows {
                Text(state.artist).font(.system(size: artist, weight: .medium)).foregroundStyle(quiet).lineLimit(1)
            }
        }
    }

    private func nextCover(_ index: Int, _ side: CGFloat) -> some View {
        let song = state.next[index]
        // A cover still on its way already has a color of its own.
        let fill = song.tone?.tonal(dark: entry.configuration.appearance != .light) ?? palette.tonal
        return CoverTile(image: entry.nextImage(index), side: side, cut: entry.cut, fill: fill, corner: side * (family == .systemMedium ? 0.15 : 0.21)) {
            Image(systemName: "music.note").font(.system(size: side * 0.4, weight: .medium)).foregroundStyle(quiet)
        }
    }

    private func playButton(_ side: CGFloat) -> some View {
        Button(intent: PlayerControlIntent("toggle")) {
            Image(systemName: !knowsSong ? "playpause.fill" : state.playing ? "pause.fill" : "play.fill")
                .font(.system(size: side * 0.42, weight: .bold))
                .foregroundStyle(mode == .accented ? .white : palette.onAccent)
                .frame(width: side, height: side)
                .background(palette.accent.opacity(mode == .accented ? 0.25 : 1), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(!knowsSong ? "Play or pause" : state.playing ? "Pause" : "Play")
    }

    private func skipButton(_ action: String) -> some View {
        let enabled = action == "previous" ? state.canPrevious : state.canNext
        return Button(intent: PlayerControlIntent(action)) {
            Image(systemName: action == "previous" ? "backward.fill" : "forward.fill")
                .font(.system(size: 17))
                .foregroundStyle(text)
                .frame(width: 40 * layout.scale, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(action == "previous" ? "Previous track" : "Next track")
    }
}

/// The small size in CarPlay and StandBy, which show it large, in full color and
/// without its card: big names and big buttons for a glance, in both styles.
struct GlancePlayerContent: View {
    let entry: PlayerEntry
    let size: CGSize

    private var state: PlayerWidgetState { entry.state }
    private var side: CGFloat { min(size.width, size.height) }
    private var showsArtist: Bool { entry.configuration.showArtist && !state.artist.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                CoverTile(image: entry.artworkImage, side: side * 0.415, cut: entry.cut, fill: .white.opacity(0.17), corner: side * 0.055) {
                    MornyeMark().fill(.white.opacity(0.85)).padding(side * 0.1)
                }
                Spacer(minLength: 0)
                VStack(spacing: side * 0.025) {
                    button("toggle", symbol: state.playing ? "pause.fill" : "play.fill", color: .black, fill: .white)
                        .accessibilityLabel(state.playing ? "Pause" : "Play")
                    button("next", symbol: "forward.end.fill", color: .white, fill: .white.opacity(0.2))
                        .disabled(!state.canNext)
                        .opacity(state.canNext ? 1 : 0.4)
                        .accessibilityLabel("Next track")
                }
            }
            Spacer(minLength: 0)
            Text(state.title.isEmpty ? "Mornye" : state.title)
                .font(.system(size: side * 0.098, weight: .bold))
                .lineLimit(showsArtist ? 1 : 2)
                .minimumScaleFactor(0.85)
            if showsArtist {
                Text(state.artist).font(.system(size: side * 0.073)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            PlayerLine(state: state).padding(.top, side * 0.045)
        }
        .padding(side * 0.077)
        .frame(width: size.width, height: size.height)
        .foregroundStyle(.white)
        .tint(.white)
        .environment(\.colorScheme, .dark)
    }

    private func button(_ action: String, symbol: String, color: Color, fill: Color) -> some View {
        Button(intent: PlayerControlIntent(action)) {
            Image(systemName: symbol)
                .font(.system(size: side * 0.08, weight: .bold))
                .foregroundStyle(color)
                .frame(width: side * 0.244, height: side * 0.195)
                .background(fill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
