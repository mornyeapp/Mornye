import BackgroundTasks
import Foundation

/// Flutter already owns the file loop. Only accept an immediate continuation:
/// a queued launch after that loop has ended would have no work to perform.
final class LibraryBatchTask {
    #if compiler(>=6.2)
    private let identifier: String
    private let title: String
    private var subtitle = "0%"
    private var percent = 0
    private var active: BGTask?
    private var finished = false

    @available(iOS 26.0, *)
    init?(title: String, onCancel: @escaping () -> Void) {
        guard let bundle = Bundle.main.bundleIdentifier else { return nil }
        identifier = "\(bundle).batch.\(UUID().uuidString)"
        self.title = title
        let scheduler = BGTaskScheduler.shared
        guard scheduler.register(forTaskWithIdentifier: identifier, using: .main, launchHandler: { [weak self] task in
            guard let self, !self.finished, let job = task as? BGContinuedProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self.active = job
            job.expirationHandler = { [weak self] in
                DispatchQueue.main.async {
                    guard let self, !self.finished else { return }
                    self.finish(success: false)
                    onCancel()
                }
            }
            job.progress.totalUnitCount = 100
            self.update(percent: self.percent, subtitle: self.subtitle)
        }) else { return nil }

        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: title, subtitle: subtitle)
        request.strategy = .fail
        do {
            try scheduler.submit(request)
        } catch {
            return nil
        }
    }

    func update(percent: Int, subtitle: String) {
        guard !finished else { return }
        self.percent = min(99, max(0, percent))
        self.subtitle = subtitle
        if #available(iOS 26.0, *), let job = active as? BGContinuedProcessingTask {
            job.progress.completedUnitCount = Int64(self.percent)
            job.updateTitle(title, subtitle: subtitle)
        }
    }

    func finish(success: Bool) {
        guard !finished else { return }
        finished = true
        guard let task = active else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        active = nil
        task.expirationHandler = nil
        if #available(iOS 26.0, *), success, let job = task as? BGContinuedProcessingTask {
            job.progress.completedUnitCount = 100
        }
        task.setTaskCompleted(success: success)
    }
    #endif
}
