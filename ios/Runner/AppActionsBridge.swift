import Flutter
import UIKit

/// The actions of lib/services/app_actions.dart: shows them in the menu of
/// the app's icon and carries what the system asks for to Dart.
@MainActor
final class AppActionsBridge {
    static let shared = AppActionsBridge()
    private static let itemType = "com.zarz.mornye.action."
    // The first one is the closest to the icon.
    private static let symbols = [
        ("shuffle", "shuffle"), ("loved", "heart.fill"), ("recognize", "waveform"), ("search", "magnifyingglass"),
    ]
    private let requests = FlutterRequests()
    private var channel: FlutterMethodChannel?

    func attach(_ messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: "com.zarz.mornye/app_actions", binaryMessenger: messenger)
        self.channel = channel
        channel.setMethodCallHandler { [weak self] call, result in
            switch call.method {
            case "ready":
                result(nil)
                self?.requests.open(channel)
            case "titles":
                self?.showInIconMenu(call.arguments as? [String: String] ?? [:])
                result(nil)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    func run(_ action: String, timeout: TimeInterval = 25) async -> Bool {
        await requests.send("run", action, timeout: timeout)
    }

    /// Plays what a spoken request names, or goes on playing without words.
    func play(_ query: String) async -> Bool {
        await requests.send("play", ["query": query], timeout: 25)
    }

    func search(_ query: String) async -> Bool {
        await requests.send("search", query, timeout: 25)
    }

    /// Plays or shows the search result with this id.
    func open(_ id: String) {
        // The app is coming to the front, so a slow start may take its time.
        Task { _ = await requests.send("open", id, timeout: 60) }
    }

    /// Presses a button of the downloads page: pause, resume or cancel.
    func downloads(_ control: String) async -> Bool {
        await requests.send("downloads", control)
    }

    /// Stops an action on many songs or a transfer.
    func cancelWork(_ kind: String) async -> Bool {
        await requests.send("cancelWork", kind)
    }

    private func showInIconMenu(_ titles: [String: String]) {
        UIApplication.shared.shortcutItems = Self.symbols.compactMap { action, symbol in
            guard let title = titles[action] else { return nil }
            return UIApplicationShortcutItem(
                type: Self.itemType + action, localizedTitle: title, localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: symbol), userInfo: nil
            )
        }
    }

    /// Runs what was chosen in the icon's menu; false when it is not ours.
    func open(_ item: UIApplicationShortcutItem, done: ((Bool) -> Void)? = nil) -> Bool {
        guard item.type.hasPrefix(Self.itemType) else { return false }
        let action = String(item.type.dropFirst(Self.itemType.count))
        // The app is coming to the front, so a slow start may take its time.
        Task { let ran = await run(action, timeout: 60); done?(ran) }
        return true
    }
}
