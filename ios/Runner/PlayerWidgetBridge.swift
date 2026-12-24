import Flutter
import Foundation
import UIKit
import WidgetKit

@MainActor
final class PlayerWidgetBridge {
    static let shared = PlayerWidgetBridge()
    private var channel: FlutterMethodChannel?
    private var ready = false
    private let requests = FlutterRequests()
    private let writer = DispatchQueue(label: "com.zarz.mornye.player-widget", qos: .utility)
    private var installedWidgetCount: Int?
    private var foregroundObserver: NSObjectProtocol?
    nonisolated(unsafe) private static var cachedState: PlayerWidgetState?
    nonisolated(unsafe) private static var cachedEncoded: Data?

    func attach(_ messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: "com.zarz.mornye/player_widget", binaryMessenger: messenger)
        self.channel = channel
        if foregroundObserver == nil {
            foregroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.refreshInstalledWidgetCount() }
            }
        }
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self else { result(nil); return }
            switch call.method {
            case "ready":
                self.ready = true
                result(nil)
                self.requests.open(channel)
                self.refreshInstalledWidgetCount()
            case "getInstalledWidgetCount":
                self.refreshInstalledWidgetCount(result)
            case "update":
                guard let values = call.arguments as? [String: Any] else {
                    result(FlutterError(code: "bad_state", message: "Missing widget state", details: nil))
                    return
                }
                let hasWidgets = (self.installedWidgetCount ?? 1) > 0
                let isLyric = (values["lyric"] as? Bool) == true
                if !hasWidgets && isLyric && values["artwork"] == nil {
                    result(nil)
                    return
                }
                let presentation = hasWidgets ? values : values.filter { $0.key != "artwork" }
                self.writer.async {
                    guard let directory = PlayerWidgetState.container else {
                        DispatchQueue.main.async {
                            result(FlutterError(code: "widget_group_unavailable", message: "Widget App Group is unavailable", details: nil))
                        }
                        return
                    }
                    do {
                        let (changed, playingChanged) = try Self.write(presentation, in: directory)
                        if hasWidgets && changed {
                            WidgetCenter.shared.reloadTimelines(ofKind: PlayerWidgetState.kind)
                        }
                        if #available(iOS 18.0, *), playingChanged {
                            ControlCenter.shared.reloadControls(ofKind: PlayerWidgetState.playbackControlKind)
                        }
                        DispatchQueue.main.async { result(nil) }
                    } catch {
                        DispatchQueue.main.async {
                            result(FlutterError(code: "widget_update", message: error.localizedDescription, details: nil))
                        }
                    }
                }
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    private func refreshInstalledWidgetCount(_ result: FlutterResult? = nil) {
        WidgetCenter.shared.getCurrentConfigurations { [weak self] configurations in
            Task { @MainActor in
                guard let self else { result?(0); return }
                switch configurations {
                case .success(let widgets):
                    let count = widgets.filter { $0.kind == PlayerWidgetState.kind }.count
                    if count != self.installedWidgetCount {
                        self.installedWidgetCount = count
                        if self.ready { self.channel?.invokeMethod("installedWidgetCountChanged", arguments: count) }
                    }
                    result?(count)
                case .failure(let error):
                    result?(FlutterError(code: "widget_count", message: error.localizedDescription, details: nil))
                }
            }
        }
    }

    func perform(_ command: String) async -> Bool {
        guard ["play", "pause", "toggle", "previous", "next", "open"].contains(command) else { return false }
        return await requests.send("command", command)
    }

    nonisolated private static func write(_ values: [String: Any], in directory: URL) throws -> (changed: Bool, playingChanged: Bool) {
        let previous = cachedState ?? PlayerWidgetState.read()
        var state = PlayerWidgetState()
        state.id = values["id"] as? String ?? ""
        state.title = values["title"] as? String ?? ""
        state.artist = values["artist"] as? String ?? ""
        state.album = values["album"] as? String ?? ""
        state.playing = values["playing"] as? Bool ?? false
        state.canPlay = values["canPlay"] as? Bool ?? false
        state.canPrevious = values["canPrevious"] as? Bool ?? false
        state.canNext = values["canNext"] as? Bool ?? false
        state.background = (values["background"] as? NSNumber)?.uint32Value ?? state.background
        state.artworkKey = values["artworkKey"] as? String ?? ""
        var wroteArtwork = false
        if !state.artworkKey.isEmpty {
            if state.artworkKey == previous.artworkKey, let previousURL = previous.artworkURL,
               FileManager.default.fileExists(atPath: previousURL.path) {
                state.artworkName = previous.artworkName
            } else if let artwork = values["artwork"] as? FlutterStandardTypedData {
                state.artworkName = "cover-\(UUID().uuidString).png"
                try artwork.data.write(to: directory.appendingPathComponent(state.artworkName), options: .atomic)
                wroteArtwork = true
            }
        }
        let encoded = try JSONEncoder().encode(state)
        if !wroteArtwork, let last = cachedEncoded, last == encoded {
            return (false, false)
        }
        try encoded.write(to: directory.appendingPathComponent("player.json"), options: .atomic)
        cachedState = state
        cachedEncoded = encoded
        if wroteArtwork {
            for url in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
                if url.lastPathComponent.hasPrefix("cover-"), url.pathExtension == "png",
                   url.lastPathComponent != state.artworkName, url.lastPathComponent != previous.artworkName {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
        return (true, state.playing != previous.playing)
    }
}
