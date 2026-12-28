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
    // Only `writer` touches these. The first recent cover can be the large one of a widget.
    nonisolated private static let nextCovers = CoverList(WidgetCovers(prefix: "next-", side: 180))
    nonisolated private static let recentCovers = CoverList(WidgetCovers(prefix: "recent-", side: 420))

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
                let presentation = hasWidgets ? values : values.filter { !["artwork", "next", "recent"].contains($0.key) }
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
                        // The widget is up to date without them, and hears once more when all of a list are there.
                        for list in [Self.nextCovers, Self.recentCovers] {
                            list.covers.load(list.sources) {
                                writer.async {
                                    guard (try? Self.addCovers(in: directory)) == true else { return }
                                    WidgetCenter.shared.reloadTimelines(ofKind: PlayerWidgetState.kind)
                                }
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
        guard Self.knows(command) else { return false }
        return await requests.send("command", command)
    }

    /// "queue:3" plays that place of the queue, "recent:<id>" that entry.
    nonisolated static func knows(_ command: String) -> Bool {
        if command.hasPrefix("queue:") { return Int(command.dropFirst(6)).map { $0 >= 0 } ?? false }
        if command.hasPrefix("recent:") { return command.count > 7 }
        return ["play", "pause", "toggle", "previous", "next", "open"].contains(command)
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
        state.style = values["style"] as? String ?? ""
        state.accent = (values["accent"] as? NSNumber)?.uint32Value ?? state.accent
        func text(_ entry: [String: Any], _ key: String) -> String { entry[key] as? String ?? "" }
        let next = (values["next"] as? [[String: Any]] ?? []).prefix(4)
        state.next = next.map {
            PlayerWidgetState.Song(title: text($0, "title"), artist: text($0, "artist"), at: ($0["at"] as? NSNumber)?.intValue)
        }
        // Only the Mornye look shows them.
        let recent = state.isMornye ? (values["recent"] as? [[String: Any]] ?? []).prefix(6) : []
        state.recent = recent.map {
            PlayerWidgetState.Recent(id: text($0, "id"), kind: text($0, "kind"), title: text($0, "title"), detail: text($0, "detail"))
        }
        nextCovers.show(next.map { text($0, "cover") })
        nextCovers.dress(&state.next, knowing: previous.next, in: directory)
        recentCovers.show(recent.map { text($0, "cover") })
        recentCovers.dress(&state.recent, knowing: previous.recent, in: directory)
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
        guard var state = cachedState else { return false }
        nextCovers.dress(&state.next, knowing: state.next, in: directory)
        recentCovers.dress(&state.recent, knowing: state.recent, in: directory)
        guard state != cachedState else { return false }
        try save(state, in: directory)
        return true
    }
}

/// The covers of one list of the widget and where they come from.
private final class CoverList: @unchecked Sendable {
    let covers: WidgetCovers
    private(set) var sources: [String] = []

    init(_ covers: WidgetCovers) { self.covers = covers }

    func show(_ new: [String]) {
        guard new != sources else { return }
        // The widget may still be drawing the covers of the last entries.
        covers.keep(Set(new + sources))
        sources = new
    }

    /// Names the cover files that exist; `known` entries bring theirs from an
    /// earlier run of the app.
    func dress<Entry: PlayerWidgetCovered>(_ entries: inout [Entry], knowing known: [Entry], in directory: URL) {
        guard entries.count == sources.count else { return }
        for (index, source) in sources.enumerated() where !source.isEmpty {
            let name = covers.name(source)
            if let cover = covers.cover(source) {
                (entries[index].cover, entries[index].tone) = (cover.name, cover.tone)
            } else if let entry = known.first(where: { $0.cover == name }),
                      FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path) {
                (entries[index].cover, entries[index].tone) = (entry.cover, entry.tone)
            }
        }
    }
}
