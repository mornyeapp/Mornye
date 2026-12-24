import Flutter

/// Requests the system can make before the app has started, from a widget,
/// Siri or the app's icon: kept until Dart listens, sent once, and answered
/// with false when no answer comes in time.
@MainActor
final class FlutterRequests {
    private var channel: FlutterMethodChannel?
    private var pending: [(id: UUID, method: String, arguments: Any?, answer: CheckedContinuation<Bool, Never>)] = []
    private var sent = Set<UUID>()

    /// Dart listens on `channel` from now on.
    func open(_ channel: FlutterMethodChannel) {
        self.channel = channel
        flush()
    }

    func send(_ method: String, _ arguments: Any? = nil, timeout: TimeInterval = 15) async -> Bool {
        await withCheckedContinuation { continuation in
            let id = UUID()
            pending.append((id, method, arguments, continuation))
            flush()
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                self?.finish(id, success: false)
            }
        }
    }

    private func flush() {
        guard let channel else { return }
        for request in pending where !sent.contains(request.id) {
            sent.insert(request.id)
            channel.invokeMethod(request.method, arguments: request.arguments) { [weak self] result in
                self?.finish(request.id, success: result as? Bool == true)
            }
        }
    }

    private func finish(_ id: UUID, success: Bool) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        let request = pending.remove(at: index)
        sent.remove(id)
        request.answer.resume(returning: success)
    }
}
