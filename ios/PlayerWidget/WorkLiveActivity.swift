import ActivityKit
import SwiftUI
import WidgetKit

/// Downloads, actions on many songs and Mornye Link transfers on the Lock
/// Screen and in the Dynamic Island.
struct WorkLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkActivityAttributes.self) { context in
            let work = WorkPresentation(context)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    WorkArtwork(work: work).frame(width: 48, height: 48)
                    WorkText(work: work)
                    Spacer(minLength: 0)
                    WorkButtons(work: work)
                }
                WorkProgress(work: work)
            }
            .padding(16)
        } dynamicIsland: { context in
            let work = WorkPresentation(context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    WorkArtwork(work: work).frame(width: 44, height: 44)
                }
                DynamicIslandExpandedRegion(.center) {
                    WorkText(work: work).frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) { WorkButtons(work: work) }
                DynamicIslandExpandedRegion(.bottom) { WorkProgress(work: work).padding(.top, 6) }
            } compactLeading: {
                Image(systemName: work.symbol).fontWeight(.semibold).accessibilityLabel(work.title)
            } compactTrailing: {
                Text(work.short).monospacedDigit()
            } minimal: {
                ProgressView(value: work.fraction)
                    .progressViewStyle(.circular)
                    .overlay(Image(systemName: work.symbol).font(.system(size: 9, weight: .bold)))
                    .accessibilityLabel(work.title)
            }
        }
    }
}

/// What to draw: the last thing the app said, unless the app has gone silent.
private struct WorkPresentation {
    let kind: String
    let title: String
    let detail: String
    let status: String
    let short: String
    let fraction: Double
    let phase: WorkActivityAttributes.Phase
    let cover: String
    private let labels: [String: String]

    init(_ context: ActivityViewContext<WorkActivityAttributes>) {
        let state = context.state
        kind = context.attributes.kind
        labels = context.attributes.labels
        phase = state.phase == .running && context.isStale ? .waiting : state.phase
        let waits = phase != .running
        title = waits && kind == WorkKind.downloads ? labels["paused"] ?? state.title : state.title
        detail = phase == .waiting ? labels["waiting"] ?? "" : waits ? "" : state.detail
        status = waits ? "" : state.status
        short = state.short
        fraction = Double(state.percent) / 100
        cover = state.cover
    }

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

private struct WorkArtwork: View {
    let work: WorkPresentation

    private var image: UIImage? {
        guard !work.cover.isEmpty, let folder = PlayerWidgetState.container else { return nil }
        return UIImage(contentsOfFile: folder.appendingPathComponent(work.cover).path)
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(.quaternary).overlay(Image(systemName: work.symbol).font(.title2))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct WorkText: View {
    let work: WorkPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(work.title).font(.headline)
                .lineLimit(work.kind == WorkKind.downloads && !work.detail.isEmpty ? 1 : 2)
            if !work.detail.isEmpty {
                Text(work.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

private struct WorkProgress: View {
    let work: WorkPresentation

    var body: some View {
        VStack(spacing: 6) {
            ProgressView(value: work.fraction).tint(work.phase == .running ? .accentColor : .secondary)
            HStack {
                Text(work.status)
                Spacer(minLength: 8)
                Text(work.short)
            }
            .font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

private struct WorkButtons: View {
    let work: WorkPresentation

    var body: some View {
        HStack(spacing: 8) {
            ForEach(work.buttons, id: \.action) { button in
                Button(intent: WorkControlIntent(button.action, kind: work.kind)) {
                    Image(systemName: button.symbol)
                        .font(.body.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .background(.quaternary, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(work.label(button.action))
            }
        }
    }
}
