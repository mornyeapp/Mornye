import Foundation

/// Runner and the widget must find the same container after signing.
struct PlayerWidgetGroup {
    private let identifiers: [String]

    init(info: [String: Any]) {
        let configured = info["PlayerWidgetAppGroup"] as? String ?? "group.com.zarz.mornye"
        guard configured.hasPrefix("group."), configured != "group." else {
            identifiers = []
            return
        }
        // AltStore and SideStore can append the signing team's ID. Never
        // select an unrelated group just because it appears in the list.
        let prefix = configured + "."
        func matches(_ name: String) -> Bool {
            guard name.hasPrefix(prefix) else { return false }
            let team = name.dropFirst(prefix.count)
            return team.count == 10 && team.allSatisfy { $0.isASCII && ($0.isNumber || $0.isUppercase) }
        }

        if let groups = info["ALTAppGroups"] as? [String] {
            let aliases = Set(groups.filter(matches))
            if aliases.count == 1, let alias = aliases.first {
                identifiers = groups.contains(configured) ? [configured, alias] : [alias, configured]
                return
            }
        } else if info["ALTAppGroups"] == nil, var bundle = info["CFBundleIdentifier"] as? String {
            // Some versions only expose the renamed parent bundle identifier.
            let suffix = ".PlayerWidget"
            if bundle.hasSuffix(suffix) { bundle.removeLast(suffix.count) }
            let alias = "group." + bundle
            if matches(alias) {
                identifiers = [configured, alias]
                return
            }
        }
        identifiers = [configured]
    }

    /// The bundle only supplies names. Ask iOS for access on every attempt
    /// so that a temporarily unavailable container can recover.
    func container(using lookup: (String) -> URL?) -> URL? {
        for identifier in identifiers {
            if let url = lookup(identifier) { return url }
        }
        return nil
    }
}

/// An entry of a list, with its cover's file once the app has it.
protocol PlayerWidgetCovered {
    var cover: String { get set }
    var tone: CoverTone? { get set }
}

struct PlayerWidgetState: Codable, Equatable {
    /// A song that comes next.
    struct Song: Codable, Equatable, PlayerWidgetCovered {
        var title = ""
        var artist = ""
        var cover = ""
        var tone: CoverTone?
        /// Its place in the queue.
        var at: Int?
    }

    /// An album or a song played before.
    struct Recent: Codable, Equatable, PlayerWidgetCovered {
        var id = ""
        /// "album" or "song".
        var kind = ""
        var title = ""
        var detail = ""
        var cover = ""
        var tone: CoverTone?
    }

    var id = ""
    var title = ""
    var artist = ""
    var album = ""
    var playing = false
    var canPlay = false
    var canPrevious = false
    var canNext = false
    var background: UInt32 = 0xff292433
    var artworkKey = ""
    var artworkName = ""
    /// The colors of the cover, when there is one.
    var tone: CoverTone?
    /// In seconds; the position is the one at `positionAt` (since 1970).
    var duration = 0.0
    var position = 0.0
    var positionAt = 0.0
    /// 0 while the song stands still.
    var speed = 0.0
    var next: [Song] = []
    /// The app's cover shape: "shapes", "rounded" or "circle".
    var shape = ""
    /// "mornye" for the Mornye look; anything else is the Material one.
    var style = ""
    /// The app's accent, behind the Mornye look while no song is loaded.
    var accent: UInt32 = 0xffff453a
    var recent: [Recent] = []

    static let kind = "MornyePlayer"
    static let playbackControlKind = "MornyePlayback"
    private static let group = PlayerWidgetGroup(info: Bundle.main.infoDictionary ?? [:])
    static var container: URL? {
        group.container { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
    }

    static func read(in directory: URL? = container) -> PlayerWidgetState {
        guard let url = directory?.appendingPathComponent("player.json"),
              let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return state
    }

    var isMornye: Bool { style == "mornye" }
    var artworkURL: URL? { Self.file(artworkName) }

    static func file(_ name: String, in directory: URL? = nil) -> URL? {
        guard !name.isEmpty, !name.contains("/") else { return nil }
        return (directory ?? container)?.appendingPathComponent(name)
    }

    /// When the song began and will end by the clock, while it plays.
    var span: ClosedRange<Date>? {
        guard playing, speed > 0, duration > 0, positionAt > 0 else { return nil }
        let start = Date(timeIntervalSince1970: positionAt - position / speed)
        return start...start.addingTimeInterval(duration / speed)
    }

    /// How far the song is while it stands still; nil without a duration.
    var part: Double? { duration > 0 ? min(1, max(0, position / duration)) : nil }

    static var preview: PlayerWidgetState {
        var value = Self()
        value.title = "Your favorite music"
        value.artist = "Mornye"
        value.album = "Now Playing"
        value.canPlay = true
        value.canPrevious = true
        value.canNext = true
        value.tone = .app
        value.duration = 200
        value.position = 84
        value.next = [
            Song(title: "The next song", artist: "Mornye", tone: CoverTone(hue: 0.04, saturation: 0.6)),
            Song(title: "Another favorite", artist: "Mornye", tone: CoverTone(hue: 0.70, saturation: 0.5)),
            Song(title: "One more", artist: "Mornye", tone: CoverTone(hue: 0.12, saturation: 0.6)),
        ]
        value.recent = value.next.map { Recent(kind: "song", title: $0.title, detail: $0.artist, tone: $0.tone) }
        return value
    }
}

extension PlayerWidgetState {
    /// Every value may be missing: an earlier version of the app wrote fewer.
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, into value: inout Value) {
            if let stored = try? values.decodeIfPresent(Value.self, forKey: key) { value = stored }
        }
        read(.id, into: &id)
        read(.title, into: &title)
        read(.artist, into: &artist)
        read(.album, into: &album)
        read(.playing, into: &playing)
        read(.canPlay, into: &canPlay)
        read(.canPrevious, into: &canPrevious)
        read(.canNext, into: &canNext)
        read(.background, into: &background)
        read(.artworkKey, into: &artworkKey)
        read(.artworkName, into: &artworkName)
        read(.tone, into: &tone)
        read(.duration, into: &duration)
        read(.position, into: &position)
        read(.positionAt, into: &positionAt)
        read(.speed, into: &speed)
        read(.next, into: &next)
        read(.shape, into: &shape)
        read(.style, into: &style)
        read(.accent, into: &accent)
        read(.recent, into: &recent)
    }
}
