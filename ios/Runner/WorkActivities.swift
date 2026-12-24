import ActivityKit
import UIKit

/// The app's own Live Activities for downloads, actions on many songs and
/// Mornye Link transfers, where iOS shows none itself (see ContinuedWorkTask).
@available(iOS 17.0, *)
@MainActor
final class WorkActivities {
    static let shared = WorkActivities()
    private typealias Live = Activity<WorkActivityAttributes>

    private final class Entry {
        let activity: Live
        var content: WorkActivityAttributes.ContentState
        /// Whether Dart still reports on it. Without, it only offers Resume.
        var working: Bool
        /// Taken away early, by a swipe or by Cancel, while Dart still reports.
        var hidden = false
        var sending: Task<Void, Never>?
        var sentAt = Date.distantPast
        var scheduled = false

        init(_ activity: Live, _ content: WorkActivityAttributes.ContentState, working: Bool) {
            self.activity = activity
            self.content = content
            self.working = working
        }

        var gone: Bool { hidden || activity.activityState == .dismissed || activity.activityState == .ended }
    }

    private var entries: [String: Entry] = [:]
    private var heartbeat: Timer?

    /// A sideloading tool can leave out the extension that draws them.
    private static let hasExtension: Bool = {
        guard let folder = Bundle.main.builtInPlugInsURL else { return false }
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent("PlayerWidget.appex").path)
    }()

    /// Ends what an earlier run of the app left. Paused downloads stay until
    /// the app comes to the front: their Resume may be what started it.
    func takeOver() {
        for activity in Live.activities {
            guard activity.attributes.kind == WorkKind.downloads, entries.isEmpty else {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
                continue
            }
            let entry = Entry(activity, activity.content.state, working: false)
            entries[activity.attributes.kind] = entry
            if entry.content.phase == .running { show(.waiting, on: entry) }
        }
        if entries.isEmpty { removeCovers() }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.appBecameActive() }
        }
    }

    /// Shows the work of `kind`; false when iOS does not let the app.
    func start(_ kind: String, _ values: [String: Any]) -> Bool {
        if let entry = entries[kind], !entry.gone {
            entry.working = true
            read(values, into: &entry.content)
            send(entry)
            keepFresh()
            return true
        }
        guard Self.hasExtension, ActivityAuthorizationInfo().areActivitiesEnabled else { return false }
        var content = WorkActivityAttributes.ContentState()
        read(values, into: &content)
        let attributes = WorkActivityAttributes(kind: kind, labels: values["labels"] as? [String: String] ?? [:])
        do {
            let activity = try Live.request(attributes: attributes, content: Self.dated(content))
            entries[kind] = Entry(activity, content, working: true)
            keepFresh()
            return true
        } catch {
            NSLog("Mornye: no Live Activity for %@: %@", kind, error.localizedDescription)
            return false
        }
    }

    /// Moves the progress; false when nothing shows it. Someone who swiped
    /// the activity away does not get a notification in its place.
    func update(_ kind: String, _ values: [String: Any]) -> Bool {
        guard let entry = entries[kind], entry.working else { return false }
        let before = entry.content
        read(values, into: &entry.content)
        if entry.content != before { sendSoon(entry) }
        return true
    }

    /// Shows the cover of the song. Without a picture it takes the old one away
    /// and answers whether a new one can be shown: a sideloaded copy may lack
    /// the folder shared with the extension.
    func setCover(_ picture: Data?) -> Bool {
        guard let folder = PlayerWidgetState.container, let entry = entries[WorkKind.downloads],
              entry.working, !entry.gone else { return false }
        let previous = entry.content.cover
        entry.content.cover = ""
        if let picture {
            let name = "work-\(UUID().uuidString).png"
            guard (try? picture.write(to: folder.appendingPathComponent(name), options: .atomic)) != nil else { return false }
            entry.content.cover = name
            removeCovers(except: name)
        }
        if entry.content.cover != previous { sendSoon(entry) }
        return true
    }

    /// Says that the work waits for the app, before iOS suspends it.
    func wait(_ kind: String, then done: @escaping () -> Void) {
        guard let entry = entries[kind], entry.content.phase == .running else { done(); return }
        show(.waiting, on: entry)
        settle(entry, then: done)
    }

    /// The work of `kind` has stopped. Downloads paused from outside the app
    /// keep their activity, so that Resume stays within reach.
    func finish(_ kind: String, paused: Bool = false, then done: @escaping () -> Void = {}) {
        guard let entry = entries[kind] else { done(); return }
        entry.working = false
        if paused, !entry.gone, UIApplication.shared.applicationState != .active {
            if entry.content.phase == .running { show(.paused, on: entry) }
        } else {
            hide(entry)
            entries[kind] = nil
            if kind == WorkKind.downloads { removeCovers() }
        }
        keepFresh()
        settle(entry, then: done)
    }

    /// A button of the activity; Dart does what the app's own buttons do.
    func control(_ action: String, kind: String) async {
        let done = kind == WorkKind.downloads
            ? await AppActionsBridge.shared.downloads(action)
            : await AppActionsBridge.shared.cancelWork(kind)
        guard let entry = entries[kind] else { return }
        if action == "cancel" {
            hide(entry)
            if !entry.working { finish(kind) }
        } else if !done {
            show(.waiting, on: entry)
        } else if action == "pause" {
            show(.paused, on: entry)
        } else {
            show(.running, on: entry)
            // iOS keeps the app awake until this returns: the run takes over.
            for _ in 0..<40 where !entry.working { try? await Task.sleep(nanoseconds: 250_000_000) }
        }
        await entry.sending?.value
    }

    /// In front, the app itself shows what is paused, and sleeping work goes on.
    private func appBecameActive() {
        for (kind, entry) in entries {
            if !entry.working {
                finish(kind)
            } else if entry.content.phase != .running {
                show(.running, on: entry)
            }
        }
    }

    private func read(_ values: [String: Any], into content: inout WorkActivityAttributes.ContentState) {
        let percent = min(100, max(0, values["progress"] as? Int ?? 0))
        content.title = values["headline"] as? String ?? values["title"] as? String ?? ""
        content.detail = values["detail"] as? String ?? values["text"] as? String ?? ""
        content.short = values["short"] as? String ?? "\(percent)%"
        content.status = values["status"] as? String ?? ""
        content.percent = percent
        content.phase = .running
    }

    private func show(_ phase: WorkActivityAttributes.Phase, on entry: Entry) {
        entry.content.phase = phase
        send(entry)
    }

    /// At most one update a second, always ending with the latest.
    private func sendSoon(_ entry: Entry) {
        guard !entry.scheduled else { return }
        let wait = 1 - Date().timeIntervalSince(entry.sentAt)
        guard wait > 0 else { send(entry); return }
        entry.scheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            if entry.scheduled { self?.send(entry) }
        }
    }

    private func send(_ entry: Entry) {
        entry.scheduled = false
        guard !entry.gone else { return }
        entry.sentAt = Date()
        let content = Self.dated(entry.content)
        let (activity, previous) = (entry.activity, entry.sending)
        entry.sending = Task {
            await previous?.value
            await activity.update(content)
        }
    }

    private func hide(_ entry: Entry) {
        guard !entry.hidden else { return }
        entry.hidden = true
        let (activity, previous) = (entry.activity, entry.sending)
        entry.sending = Task {
            await previous?.value
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Runs `done` once iOS has the last update, or after two seconds: a
    /// background task that is not ended in time gets the app killed.
    private func settle(_ entry: Entry, then done: @escaping () -> Void) {
        var finished = false
        let finish = {
            if finished { return }
            finished = true
            done()
        }
        Task {
            await entry.sending?.value
            finish()
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            finish()
        }
    }

    /// Running content goes stale when the app stops renewing it, and then
    /// says that the work waits.
    private static func dated(_ content: WorkActivityAttributes.ContentState) -> ActivityContent<WorkActivityAttributes.ContentState> {
        ActivityContent(state: content, staleDate: content.phase == .running ? Date().addingTimeInterval(60) : nil)
    }

    /// Renews running activities while the app is awake, also when a long
    /// file brings no progress for a while.
    private func keepFresh() {
        guard entries.values.contains(where: \.working) else {
            heartbeat?.invalidate()
            heartbeat = nil
            return
        }
        guard heartbeat == nil else { return }
        heartbeat = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                for entry in self.entries.values where entry.working && entry.content.phase == .running { self.send(entry) }
            }
        }
    }

    private func removeCovers(except kept: String = "") {
        guard let folder = PlayerWidgetState.container,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for file in files where file.lastPathComponent.hasPrefix("work-") && file.lastPathComponent != kept {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
