import Flutter
import Foundation
import UIKit
import WidgetKit

@MainActor
final class PlayerWidgetBridge {
    static let shared = PlayerWidgetBridge()
    // A sideloaded app may not include the widget and Live Activities.
    static let hasExtension: Bool = {
        guard let folder = Bundle.main.builtInPlugInsURL else { return false }
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent("PlayerWidget.appex").path)
    }()

    private var channel: FlutterMethodChannel?
    private var ready = false
    private let requests = FlutterRequests()
    private let writer = DispatchQueue(label: "com.zarz.mornye.player-widget", qos: .utility)
    private var installedWidgetCount: Int?
    private var foregroundObserver: NSObjectProtocol?
    nonisolated(unsafe) private static var cachedState: PlayerWidgetState?
    // The covers of the next songs; only `writer` touches their addresses.
    nonisolated private static let covers = WidgetCovers(prefix: "next-", side: 180)
    nonisolated(unsafe) private static var nextCovers: [String] = []

    func attach(_ messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: "com.zarz.mornye/player_widget", binaryMessenger: messenger)
        self.channel = channel
        if Self.hasExtension && foregroundObserver == nil {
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
                guard Self.hasExtension else { result(nil); return }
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
                let presentation = hasWidgets ? values : values.filter { $0.key != "artwork" && $0.key != "next" }
                let writer = self.writer
                writer.async {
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
                        // The widget is up to date without them, and hears once more when all are there.
                        Self.covers.load(Self.nextCovers) {
                            writer.async {
                                guard (try? Self.addCovers(in: directory)) == true else { return }
                                WidgetCenter.shared.reloadTimelines(ofKind: PlayerWidgetState.kind)
                            }
                        }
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
        guard Self.hasExtension else { result?(0); return }
        WidgetCenter.shared.getCurrentConfigurations { [weak self] configurations in
            Task { @MainActor in
                guard let self else { result?(0); return }
                switch configurations {
                case .success(let widgets):
                    let count = widgets.filter { $0.kind == PlayerWidgetState.kind }.count
                    if count != self.installedWidgetCount {
                        // With no widget, Control Center can already have saved
                        // this exact song. The first widget still needs a timeline.
                        if self.installedWidgetCount == 0 && count > 0 {
                            WidgetCenter.shared.reloadTimelines(ofKind: PlayerWidgetState.kind)
                        }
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
        let previous = cachedState ?? PlayerWidgetState.read(in: directory)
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
        func number(_ key: String) -> Double { (values[key] as? NSNumber)?.doubleValue ?? 0 }
        state.duration = max(0, number("duration") / 1000)
        state.position = max(0, number("position") / 1000)
        state.positionAt = number("positionAt") / 1000
        state.speed = number("speed")
        state.shape = values["shape"] as? String ?? ""
        let next = (values["next"] as? [[String: Any]] ?? []).prefix(4)
        state.next = next.map {
            PlayerWidgetState.Song(title: $0["title"] as? String ?? "", artist: $0["artist"] as? String ?? "")
        }
        let sources = next.map { $0["cover"] as? String ?? "" }
        dress(&state.next, with: sources, knowing: previous.next, in: directory)
        if sources != nextCovers {
            // The widget may still be drawing the covers of the last songs.
            covers.keep(Set(sources + nextCovers))
            nextCovers = sources
        }
        var wroteArtwork = false
        if !state.artworkKey.isEmpty {
            if state.artworkKey == previous.artworkKey,
               let previousURL = PlayerWidgetState.file(previous.artworkName, in: directory),
               FileManager.default.fileExists(atPath: previousURL.path) {
                state.artworkName = previous.artworkName
                state.tone = previous.tone ?? (try? Data(contentsOf: previousURL)).flatMap { CoverTone($0) }
            } else if let artwork = values["artwork"] as? FlutterStandardTypedData {
                state.artworkName = "cover-\(UUID().uuidString).png"
                try artwork.data.write(to: directory.appendingPathComponent(state.artworkName), options: .atomic)
                state.tone = CoverTone(artwork.data)
                wroteArtwork = true
            }
        }
        if state == cachedState,
           FileManager.default.isReadableFile(atPath: directory.appendingPathComponent("player.json").path) {
            return (false, false)
        }
        try save(state, in: directory)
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

    nonisolated private static func save(_ state: PlayerWidgetState, in directory: URL) throws {
        try JSONEncoder().encode(state).write(to: directory.appendingPathComponent("player.json"), options: .atomic)
        cachedState = state
    }

    /// Adds the covers that have come since; false when nothing changed.
    nonisolated private static func addCovers(in directory: URL) throws -> Bool {
        guard var state = cachedState, state.next.count == nextCovers.count else { return false }
        dress(&state.next, with: nextCovers, knowing: state.next, in: directory)
        guard state != cachedState else { return false }
        try save(state, in: directory)
        return true
    }

    /// Names the cover files that exist; `known` songs bring theirs from an
    /// earlier run of the app.
    nonisolated private static func dress(
        _ songs: inout [PlayerWidgetState.Song], with sources: [String], knowing known: [PlayerWidgetState.Song], in directory: URL
    ) {
        for (index, source) in sources.enumerated() where !source.isEmpty {
            let name = covers.name(source)
            if let cover = covers.cover(source) {
                (songs[index].cover, songs[index].tone) = (cover.name, cover.tone)
            } else if let song = known.first(where: { $0.cover == name }),
                      FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path) {
                (songs[index].cover, songs[index].tone) = (song.cover, song.tone)
            }
        }
    }
}
