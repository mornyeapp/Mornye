import AppIntents
import SwiftUI
import WidgetKit

/// The player widget in the Mornye look: a card in the cover's color, the
/// cover, its words and one button, and a list where there is room.
struct MornyePlayerView: View {
    let entry: PlayerEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.showsWidgetContainerBackground) private var hasBackground

    var body: some View {
        GeometryReader { bounds in
            if family == .systemSmall, mode == .fullColor, !hasBackground, entry.state.canPlay {
                GlancePlayerContent(entry: entry, size: bounds.size)
            } else {
                MornyePlayerContent(entry: entry, size: bounds.size, bare: mode != .fullColor || !hasBackground)
            }
        }
        .containerBackground(for: .widget) { MornyePlayerBackground(entry: entry) }
        .widgetURL(URL(string: "mornye://player"))
    }
}

struct MornyePlayerBackground: View {
    let entry: PlayerEntry

    var body: some View {
        LinearGradient(colors: MornyePalette(entry, bare: false).card, startPoint: .top, endPoint: .bottom)
    }
}

/// The colors of the card and of what lies on it.
private struct MornyePalette {
    let card: [Color]
    var text = Color.white
    let quiet: Color
    let fill: Color
    /// Black over the list, at its top and further down.
    var band = (top: 0.09, bottom: 0.0)

    init(_ entry: PlayerEntry, bare: Bool) {
        let gray = Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255)
        if bare {
            (card, quiet, fill) = ([], .white.opacity(0.84), .white.opacity(0.23))
            return
        }
        switch entry.configuration.appearance {
        case .light:
            card = [.white]
            text = .black
            quiet = Color(red: 60 / 255, green: 60 / 255, blue: 67 / 255).opacity(0.72)
            fill = Color(red: 120 / 255, green: 120 / 255, blue: 128 / 255).opacity(0.16)
            band = (0.043, 0.02)
        case .dark:
            (card, quiet, fill) = ([Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)], gray.opacity(0.66), gray.opacity(0.23))
        case .artwork:
            let tone = entry.state.canPlay ? entry.state.tone ?? .app : CoverTone(argb: entry.state.accent)
            let shades = entry.state.canPlay
                ? [tone.deep(0.085)]
                : [tone.deep(0.249, saturation: 0.8, from: 0.65), tone.deep(0.115, saturation: 0.8)]
            let pale = tone.pale(on: shades[shades.count - 1]).color
            (card, quiet, fill) = (shades.map(\.color), pale, pale.opacity(0.23))
        }
    }
}

/// A cover with its words and what its button does.
private struct MornyeItem {
    /// What it is, in small capitals.
    var label: String
    let title: String
    let detail: String
    let image: UIImage?
    /// Nil has no button.
    let command: String?
    var isPlaying = false
}

private extension PlayerEntry {
    /// What the widget is about: the loaded song, else what was played last.
    var main: MornyeItem? {
        guard state.canPlay else {
            var last = recent.first
            last?.label = "Recently Played"
            return last
        }
        return MornyeItem(label: state.playing ? "Now Playing" : "Recently Played", title: state.title.isEmpty ? "Mornye" : state.title,
                          detail: shown(state.artist), image: artworkImage, command: "toggle", isPlaying: state.playing)
    }

    /// The list below or beside it.
    var others: [MornyeItem] {
        guard configuration.showNext else { return [] }
        guard state.canPlay else { return Array(recent.dropFirst()) }
        return state.next.indices.map { index in
            let song = state.next[index]
            return MornyeItem(label: "Song", title: song.title, detail: shown(song.artist),
                              image: index < nextImages.count ? nextImages[index] : nil, command: song.at.map { "queue:\($0)" })
        }
    }

    var recent: [MornyeItem] {
        state.recent.indices.map { index in
            let one = state.recent[index]
            return MornyeItem(label: one.kind == "album" ? "Album" : "Song", title: one.title, detail: shown(one.detail),
                              image: index < recentImages.count ? recentImages[index] : nil, command: "recent:\(one.id)")
        }
    }

    /// What plays now and what was played before, each once.
    var history: [MornyeItem] {
        guard state.canPlay, var main else { return recent }
        // The list has that title already.
        if !main.isPlaying { main.label = "Song" }
        return [main] + zip(state.recent, recent)
            .filter { one, _ in one.kind != "song" || one.title != state.title || one.detail != state.artist }
            .map(\.1)
    }

    private func shown(_ artist: String) -> String { configuration.showArtist ? artist : "" }
}

struct MornyePlayerContent: View {
    let entry: PlayerEntry
    let size: CGSize
    let bare: Bool
    @Environment(\.widgetRenderingMode) private var mode

    private let margin: CGFloat = 16
    private var palette: MornyePalette { MornyePalette(entry, bare: bare) }
    private var hasHistory: Bool { size.height >= 480 && entry.history.count >= 3 }

    var body: some View {
        let edge = hasHistory ? 17 : margin
        ZStack(alignment: .topLeading) {
            Color.clear
            if let main = entry.main {
                if hasHistory {
                    history
                } else if size.width < 300, size.height < 300 {
                    small(main)
                } else if size.height < 240 || size.width > size.height * 1.5 && entry.others.isEmpty {
                    beside(main, height: size.height)
                } else if size.width >= 470 {
                    wide(main)
                } else {
                    large(main)
                }
            } else {
                nothing
            }
            MornyeMark().fill(palette.text).frame(width: 26.4, height: 26.4)
                .widgetAccentable()
                .accessibilityHidden(true)
                .place(x: size.width - edge - 22.7, y: edge - 2.2)
        }
        .frame(width: size.width, height: size.height)
        .foregroundStyle(palette.text)
        .lineLimit(1)
        // The lines stand on measured places, which larger text would leave.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    // MARK: The arrangements

    @ViewBuilder private func small(_ main: MornyeItem) -> some View {
        let foot = main.detail.isEmpty ? size.height - 52.5 : size.height - 69
        cover(main, foot - 33).place(x: margin, y: margin)
        MornyeWords(item: main, style: .small, quiet: palette.quiet, width: size.width - 2 * margin).place(x: margin, line: foot)
        pill(main).place(x: margin, y: size.height - 42)
    }

    /// The cover with the words beside it, which end 5 above its foot.
    @ViewBuilder private func beside(_ main: MornyeItem, height: CGFloat, label: Bool = true) -> some View {
        let side = height - 2 * margin, left = side + 2 * margin
        cover(main, side).place(x: margin, y: margin)
        words(main, x: left, foot: height - margin, width: size.width - left - margin, label: label)
    }

    /// The cover with the words below it, at the foot of `area`.
    @ViewBuilder private func above(_ main: MornyeItem, _ area: CGSize, most: CGFloat, label: Bool = true) -> some View {
        // A line that is not there leaves its room to the cover.
        let below: CGFloat = 114 - (main.detail.isEmpty ? 20 : 0) - (label ? 0 : 20)
        let side = min(most, area.height - margin - below)
        cover(main, side).place(x: margin, y: area.height - below - side)
        words(main, x: margin, foot: area.height - 11, width: area.width - 2 * margin, label: label)
    }

    @ViewBuilder private func large(_ main: MornyeItem) -> some View {
        let others = entry.others, label = entry.state.canPlay
        let full = size.width - 2 * margin
        // The cover stays clear of the mark, beside it or below it.
        let most = full - 31
        if others.isEmpty {
            above(main, size, most: size.height - 164 >= full ? full : most)
        } else if size.height >= 480 {
            let items = Array(others.prefix(3)), count = CGFloat(items.count)
            let top = size.height - 48 - count * 60 - (count - 1) * 11
            above(main, CGSize(width: size.width, height: top), most: most, label: label)
            band(items, CGSize(width: size.width, height: size.height - top), first: 32, side: 60, gap: 11).place(x: 0, y: top)
        } else {
            let isLow = size.height < 376, least: CGFloat = isLow ? 8.5 : 11
            let count = min(3, floor((size.height - 180) / 58))
            let side = count < 3 ? size.height - 76 - count * 56 - (count - 1) * least : isLow ? 112 : 116
            let top = side + 28, room = size.height - top - 32 - margin
            let row = min(60, (room - (count - 1) * least) / count)
            beside(main, height: side + 2 * margin, label: label)
            band(Array(others.prefix(Int(count))), CGSize(width: size.width, height: size.height - top),
                 first: 32, side: row, gap: (room - count * row) / max(1, count - 1)).place(x: 0, y: top)
        }
    }

    /// The extra large size of an iPad: the list stands beside the cover.
    @ViewBuilder private func wide(_ main: MornyeItem) -> some View {
        let left = (size.width * 0.44).rounded(), room = size.height - 40 - margin, row = min(56, (room - 27) / 4)
        above(main, CGSize(width: left, height: size.height), most: left - 2 * margin, label: entry.state.canPlay)
        band(Array(entry.others.prefix(4)), CGSize(width: size.width - left, height: size.height),
             first: 40, side: row, gap: (room - 4 * row) / 3).place(x: left, y: 0)
    }

    /// The tall extra large size: everything played lately, what plays now first.
    @ViewBuilder private var history: some View {
        let side: CGFloat = 74, room = size.height - 69.5 - side
        let count = (room / 90).rounded() + 1, step = room / (count - 1)
        let items = Array(entry.history.prefix(Int(count)))
        Text("Recently Played").font(.headline)
            .frame(width: size.width - 90, alignment: .leading).place(x: 19, line: 32.8)
        ForEach(items.indices, id: \.self) { index in
            let item = items[index], top = 51 + CGFloat(index) * step
            let line = top + side / 2 + (item.detail.isEmpty ? 12.5 : 3)
            cover(item, side, corner: 5).place(x: 19, y: top)
            MornyeWords(item: item, style: .labeled, quiet: palette.quiet, width: size.width - 167.5).place(x: 113.5, line: line)
            dot(item).place(x: size.width - 41, y: top + side / 2 - 14)
        }
    }

    /// Nothing loaded and nothing played yet.
    private var nothing: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Mornye").font(.headline)
            Text("Choose music in the app").font(.subheadline).foregroundStyle(palette.quiet).lineLimit(2)
        }
        .accessibilityElement(children: .combine)
        .padding(margin)
        .frame(width: size.width, height: size.height, alignment: .bottomLeading)
    }

    // MARK: The parts

    private func cover(_ item: MornyeItem, _ side: CGFloat, corner: CGFloat = 6.5) -> some View {
        CoverTile(image: item.image, side: side, cut: entry.cut, fill: palette.fill, corner: corner, isGray: true) {
            MornyeMark().fill(palette.quiet).padding(side * 0.26)
        }
        .shadow(color: .black.opacity(mode == .accented ? 0 : 0.14), radius: 5, y: 2)
    }

    @ViewBuilder private func words(_ item: MornyeItem, x: CGFloat, foot: CGFloat, width: CGFloat, label: Bool) -> some View {
        MornyeWords(item: item, style: label ? .main : .plain, quiet: palette.quiet, width: width)
            .place(x: x, line: foot - (item.detail.isEmpty ? 42.8 : 62.7))
        pill(item).place(x: x, y: foot - 31)
    }

    /// The slightly darker field with the list.
    private func band(_ items: [MornyeItem], _ field: CGSize, first: CGFloat, side: CGFloat, gap: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            MornyeBand(shade: palette.band)
            Text(entry.state.canPlay ? "Up Next" : "Recently Played")
                .font(.caption2.weight(.medium)).textCase(.uppercase).foregroundStyle(palette.quiet)
                .place(x: margin, line: first == 40 ? 27 : 21.4)
            ForEach(items.indices, id: \.self) { index in
                let item = items[index], top = first + CGFloat(index) * (side + gap), middle = top + side / 2
                let left = margin + side + 12
                cover(item, side, corner: 5).place(x: margin, y: top)
                MornyeWords(item: item, style: .row, quiet: palette.quiet, width: field.width - left - 48)
                    .place(x: left, line: middle + (item.detail.isEmpty ? 5.4 : -3.4))
                dot(item).place(x: field.width - 38, y: middle - 14)
            }
        }
        .frame(width: field.width, height: field.height)
    }

    private func pill(_ item: MornyeItem) -> some View {
        button(item) {
            HStack(spacing: 7) {
                symbol(item).frame(width: 9)
                Text(item.isPlaying ? "Pause" : "Play").font(.footnote.weight(.semibold))
            }
            .padding(.leading, 12.5)
            .padding(.trailing, 17)
            .frame(height: 26)
            .background(palette.fill, in: Capsule())
        }
        .fixedSize()
    }

    private func dot(_ item: MornyeItem) -> some View {
        button(item) {
            symbol(item).frame(width: 28, height: 28).background(palette.fill, in: Circle())
        }
    }

    private func symbol(_ item: MornyeItem) -> some View {
        Image(systemName: item.isPlaying ? "pause.fill" : "play.fill").font(.system(size: item.isPlaying ? 14.5 : 13))
    }

    @ViewBuilder private func button(_ item: MornyeItem, @ViewBuilder label: () -> some View) -> some View {
        if let command = item.command {
            Button(intent: PlayerControlIntent(command)) {
                // Easier to hit than it looks.
                label().padding(8).contentShape(Rectangle()).padding(-8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(command == "toggle" ? (item.isPlaying ? "Pause" : "Play") : "Play \(item.title)")
        }
    }
}

/// The label, the title and the detail of an item, set on lines that keep
/// their distance.
private struct MornyeWords: View {
    enum Style { case main, plain, small, labeled, row }

    let item: MornyeItem
    let style: Style
    let quiet: Color
    let width: CGFloat

    var body: some View {
        ZStack(alignment: Alignment(horizontal: .leading, vertical: .titleLine)) {
            if style == .main || style == .labeled {
                line(Text(item.label).font(.caption2.weight(.medium)).textCase(.uppercase).foregroundStyle(quiet), style == .main ? -21.2 : -17.5)
            }
            line(Text(item.title).font(font.weight(style == .row || style == .labeled ? .medium : .semibold)).widgetAccentable(), 0)
            if !item.detail.isEmpty {
                line(Text(item.detail).font(font).foregroundStyle(quiet), style == .small ? 16.5 : style == .row ? 18.1 : style == .labeled ? 18.3 : 19.9)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var font: Font {
        switch style {
        case .main, .plain: .body
        case .small: .footnote
        case .labeled, .row: .subheadline
        }
    }

    private func line(_ text: some View, _ below: CGFloat) -> some View {
        text.frame(width: max(0, width), alignment: .leading).alignmentGuide(.titleLine) { $0[.firstTextBaseline] - below }
    }
}

/// Black that thins out downwards. A tinted or clear widget draws every color
/// as white, but leaves a picture as it is.
private struct MornyeBand: View {
    let shade: (top: Double, bottom: Double)
    @Environment(\.widgetRenderingMode) private var mode

    private static let black = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { context in
        context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    var body: some View {
        if #available(iOS 18.0, *), mode == .accented {
            Image(uiImage: Self.black).resizable().widgetAccentedRenderingMode(.fullColor).mask { gradient }.accessibilityHidden(true)
        } else {
            gradient
        }
    }

    private var gradient: some View {
        LinearGradient(stops: [
            .init(color: .black.opacity(shade.top), location: 0), .init(color: .black.opacity(shade.bottom), location: 0.78),
        ], startPoint: .top, endPoint: .bottom)
    }
}

private extension VerticalAlignment {
    private enum TitleLine: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[.firstTextBaseline] }
    }

    /// Where the title stands; the other lines hang on it.
    static let titleLine = VerticalAlignment(TitleLine.self)
}

/// Places in a stack aligned to its top leading corner; both mirror from right to left.
private extension View {
    func place(x: CGFloat, y: CGFloat) -> some View {
        alignmentGuide(.leading) { _ in -x }.alignmentGuide(.top) { _ in -y }
    }

    func place(x: CGFloat, line: CGFloat) -> some View {
        alignmentGuide(.leading) { _ in -x }.alignmentGuide(.top) { $0[VerticalAlignment.titleLine] - line }
    }
}
