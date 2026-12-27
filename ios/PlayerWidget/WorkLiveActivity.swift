import ActivityKit
import SwiftUI
import WidgetKit

/// Downloads, actions on many songs and Mornye Link transfers on the Lock
/// Screen and in the Dynamic Island.
struct WorkLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkActivityAttributes.self) { context in
            WorkCard(work: WorkPresentation(context))
                .padding(16)
                .activityBackgroundTint(WorkCard.background)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let work = WorkPresentation(context)
            return DynamicIsland {
                // Under the camera there is room for the card in one piece.
                DynamicIslandExpandedRegion(.bottom) {
                    WorkCard(work: work).padding(.horizontal, 4)
                }
            } compactLeading: {
                WorkCompactCover(work: work).padding(.leading, 2)
            } compactTrailing: {
                WorkRing(work: work).padding(.trailing, 2)
            } minimal: {
                WorkRing(work: work, showsKind: true)
            }
            .keylineTint(work.tint)
        }
    }
}

/// What to draw: the last thing the app said, unless the app has gone silent.
struct WorkPresentation {
    /// A song's share of the line.
    struct Part {
        let color: Color
        let fill: Double
        var failed = false
    }

    let kind: String
    let title: String
    let line: String
    /// Inside the ring: the song's number, a percentage or nothing.
    let short: String
    let percent: Int
    let phase: WorkActivityAttributes.Phase
    let image: UIImage?
    let cut: CoverCut
    let tint: Color
    let parts: [Part]
    /// The part the cover rides on.
    let current: Int
    private let labels: [String: String]

    init(_ context: ActivityViewContext<WorkActivityAttributes>) {
        self.init(kind: context.attributes.kind, labels: context.attributes.labels, state: context.state, isStale: context.isStale)
    }

    init(kind: String, labels: [String: String], state: WorkActivityAttributes.ContentState, isStale: Bool) {
        self.kind = kind
        self.labels = labels
        phase = state.phase == .running && isStale ? .waiting : state.phase
        let waits = phase != .running
        title = waits && kind == WorkKind.downloads ? labels["paused"] ?? state.title : state.title
        percent = min(100, max(0, state.percent))
        cut = CoverCut(app: state.shape)
        image = PlayerWidgetState.file(state.cover).flatMap { UIImage(contentsOfFile: $0.path) }
        let tint = Color(hex: state.tint) ?? Color(hex: CoverTone.app.lively) ?? .white
        self.tint = tint

        let place = min(state.done + 1, state.total)
        let counted: String
        switch state.count {
        case "off": (counted, short) = ("", "")
        case "percent": (counted, short) = ("\(percent)%", "\(percent)")
        default:
            let format = labels["of"] ?? "%1$@ of %2$@"
            counted = state.total > 1
                ? format.replacingOccurrences(of: "%1$@", with: "\(place)").replacingOccurrences(of: "%2$@", with: "\(state.total)")
                : state.total == 1 ? "\(percent)%" : state.short
            short = state.total > 1 ? "\(place)" : "\(percent)"
        }
        // The status ends with the time left, all there is room for.
        let left = state.status.components(separatedBy: " • ").last ?? ""
        let rest = waits ? "" : left.isEmpty ? state.detail : left
        line = phase == .waiting ? labels["waiting"] ?? "" : [counted, rest].filter { !$0.isEmpty }.joined(separator: " · ")

        let known = Array(state.songs)
        let letters: [Character] = !known.isEmpty ? known : 2...12 ~= state.total
            ? (0..<state.total).map { $0 < state.done ? "d" : $0 == state.done ? "n" : "w" } : []
        let colors = Array(state.colors)
        let ended = letters.filter { $0 == "d" || $0 == "f" }.count
        let running = max(1, letters.filter { $0 == "n" }.count)
        // The percentage covers the whole run; what is left of it belongs to the songs under way.
        let share = min(1, max(0, (Double(percent) / 100 * Double(letters.count) - Double(ended)) / Double(running)))
        parts = letters.enumerated().map { index, letter in
            let own = colors.count == letters.count * 6 ? Color(hex: String(colors[index * 6..<index * 6 + 6])) : nil
            return Part(color: own ?? tint, fill: letter == "d" ? 1 : letter == "n" ? share : 0, failed: letter == "f")
        }
        current = min(max(0, known.isEmpty ? state.done : state.current), max(0, letters.count - 1))
    }

    var fraction: Double { Double(percent) / 100 }

    var symbol: String {
        if phase != .running { return "pause.fill" }
        if kind.hasPrefix("batch_") { return "music.note.list" }
        let sends = kind.hasPrefix("link_transfer_") && !kind.hasPrefix("link_transfer_in_")
        return sends ? "arrow.up" : "arrow.down"
    }

    /// Nothing can be asked of an app that sleeps, a tap opens it instead.
    var buttons: [(action: String, symbol: String)] {
        let downloads = kind == WorkKind.downloads
        switch phase {
        case .running: return (downloads ? [("pause", "pause.fill")] : []) + [("cancel", "xmark")]
        case .paused: return [("resume", "play.fill"), ("cancel", "xmark")]
        case .waiting: return []
        }
    }

    func label(_ action: String) -> String { labels[action] ?? action }
}

/// The whole activity, on the Lock Screen and in the open island.
struct WorkCard: View {
    static let background = Color(red: 0.12, green: 0.14, blue: 0.20).opacity(0.72)
    let work: WorkPresentation

    /// The names of songs are short, those of other work may need two lines.
    private var titleLines: Int { work.kind == WorkKind.downloads && !work.line.isEmpty ? 1 : 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                WorkArtwork(work: work, side: 52, corner: 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(work.title).font(.headline).lineLimit(titleLines)
                    if !work.line.isEmpty {
                        Text(work.line).font(.subheadline).monospacedDigit().opacity(0.7).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 0)
                WorkButtons(work: work)
            }
            WorkLine(work: work)
        }
        .foregroundStyle(.white)
        // iOS cuts a Live Activity off at 160 points.
        .dynamicTypeSize(...(titleLines == 1 ? .accessibility1 : .xxLarge))
    }
}

private struct WorkArtwork: View {
    let work: WorkPresentation
    let side: CGFloat
    let corner: CGFloat

    var body: some View {
        CoverTile(image: work.image, side: side, cut: work.cut, fill: .white.opacity(0.16), corner: corner) {
            Image(systemName: work.symbol).font(.system(size: side * 0.42, weight: .semibold)).foregroundStyle(.white)
        }
    }
}

/// A part for each song in its cover's color, or one bar for all of them,
/// with the current cover on its way along it.
struct WorkLine: View {
    let work: WorkPresentation
    private let height: CGFloat = 6
    private let gap: CGFloat = 3
    private let knob: CGFloat = 22

    var body: some View {
        GeometryReader { bounds in
            let parts = work.parts.isEmpty ? [WorkPresentation.Part(color: work.tint, fill: work.fraction)] : work.parts
            let width = (bounds.size.width - gap * CGFloat(parts.count - 1)) / CGFloat(parts.count)
            let at = CGFloat(work.current) * (width + gap) + width * parts[work.current].fill
            ZStack(alignment: .leading) {
                HStack(spacing: gap) {
                    ForEach(parts.indices, id: \.self) { part(parts[$0], width: width) }
                }
                .opacity(work.phase == .running ? 1 : 0.75)
                if work.image != nil {
                    WorkArtwork(work: work, side: knob, corner: 6)
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                        .offset(x: min(bounds.size.width - knob, max(0, at - knob / 2)))
                }
            }
            .frame(height: bounds.size.height)
        }
        .frame(height: knob)
        .saturation(work.phase == .running ? 1 : 0.35)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(work.title)
        .accessibilityValue("\(work.percent)%")
    }

    private func part(_ part: WorkPresentation.Part, width: CGFloat) -> some View {
        Capsule().fill(part.color.opacity(part.failed ? 0 : 0.32))
            .overlay(alignment: .leading) {
                if part.failed {
                    // Ended without a song: an empty outline.
                    Capsule().strokeBorder(part.color.opacity(0.8), lineWidth: 1.2)
                } else if part.fill > 0 {
                    Capsule().fill(part.color).frame(width: max(height, width * part.fill))
                }
            }
            .frame(width: width, height: height)
    }
}

private struct WorkButtons: View {
    let work: WorkPresentation

    var body: some View {
        HStack(spacing: 12) {
            ForEach(work.buttons, id: \.action) { button in
                Button(intent: WorkControlIntent(button.action, kind: work.kind)) {
                    Image(systemName: button.symbol)
                        .font(.system(size: button.symbol == "xmark" ? 15 : 17, weight: .bold))
                        .frame(width: 40, height: 40)
                        .background(.white.opacity(0.18), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(work.label(button.action))
            }
        }
    }
}

struct WorkCompactCover: View {
    let work: WorkPresentation

    var body: some View {
        Group {
            if work.image != nil {
                WorkArtwork(work: work, side: 24, corner: 7)
            } else {
                Image(systemName: work.symbol).fontWeight(.semibold)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(work.title)
    }
}

/// How far the work is, around its count.
struct WorkRing: View {
    let work: WorkPresentation
    /// In the smallest island nothing else tells what the ring is about.
    var showsKind = false

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.22), lineWidth: 3)
            Circle().trim(from: 0, to: work.fraction)
                .stroke(work.phase == .running ? work.tint : .white.opacity(0.6), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if showsKind || work.phase != .running {
                Image(systemName: work.symbol).font(.system(size: 9, weight: .bold))
            } else {
                Text(work.short).font(.system(size: 11, weight: .bold)).monospacedDigit().minimumScaleFactor(0.6).padding(3)
            }
        }
        .foregroundStyle(.white)
        .padding(1.5)
        .frame(width: 24, height: 24)
        .accessibilityElement()
        .accessibilityLabel(work.title)
        .accessibilityValue("\(work.percent)%")
    }
}
