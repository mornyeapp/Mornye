import CoreSpotlight
import Flutter
import UniformTypeIdentifiers

/// Puts the songs, albums, artists and playlists that
/// lib/services/system_search_index.dart sends into the device's search.
final class SpotlightIndex: NSObject, CSSearchableIndexDelegate {
    static let shared = SpotlightIndex()
    private static let domain = "library"
    private static let reindexKey = "spotlight.reindex"
    private let queue = DispatchQueue(label: "com.zarz.mornye.spotlight", qos: .utility)
    private var channel: FlutterMethodChannel?

    func attach(_ messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: "com.zarz.mornye/spotlight", binaryMessenger: messenger)
        self.channel = channel
        channel.setMethodCallHandler { [weak self] call, result in
            self?.handle(call, result)
        }
    }

    private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        guard CSSearchableIndex.isIndexingAvailable() else {
            result(call.method == "start" ? ["supported": false] : nil)
            return
        }
        let index = CSSearchableIndex.default()
        let done: (Error?) -> Void = { error in
            DispatchQueue.main.async {
                guard let error = error as NSError? else { return result(nil) }
                result(FlutterError(code: "\(error.domain) \(error.code)", message: nil, details: nil))
            }
        }
        switch call.method {
        case "start":
            index.indexDelegate = self
            let reindex = UserDefaults.standard.bool(forKey: Self.reindexKey)
            UserDefaults.standard.removeObject(forKey: Self.reindexKey)
            result(["supported": true, "reindex": reindex])
        case "index":
            let entries = call.arguments as? [[String: Any]] ?? []
            queue.async {
                index.indexSearchableItems(entries.compactMap(Self.item), completionHandler: done)
            }
        case "remove":
            index.deleteSearchableItems(
                withIdentifiers: call.arguments as? [String] ?? [], completionHandler: done
            )
        case "clear":
            index.deleteSearchableItems(withDomainIdentifiers: [Self.domain], completionHandler: done)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private static func item(_ entry: [String: Any]) -> CSSearchableItem? {
        guard let id = entry["id"] as? String, let title = entry["title"] as? String else { return nil }
        let song = entry["song"] as? Bool == true
        let attributes = CSSearchableItemAttributeSet(contentType: song ? .audio : .content)
        attributes.title = title
        attributes.displayName = title
        attributes.contentDescription = entry["subtitle"] as? String
        if let artist = entry["artist"] as? String, !artist.isEmpty { attributes.artist = artist }
        if let album = entry["album"] as? String, !album.isEmpty { attributes.album = album }
        if let seconds = entry["seconds"] as? Int, seconds > 0 { attributes.duration = NSNumber(value: seconds) }
        if let cover = entry["cover"] as? String, FileManager.default.fileExists(atPath: cover) {
            attributes.thumbnailURL = URL(fileURLWithPath: cover)
        }
        let item = CSSearchableItem(uniqueIdentifier: id, domainIdentifier: domain, attributeSet: attributes)
        // Items leave the index after a month unless told otherwise.
        item.expirationDate = .distantFuture
        return item
    }

    /// The id of the result that was tapped; nil for another activity.
    static func identifier(_ activity: NSUserActivity) -> String? {
        guard activity.activityType == CSSearchableItemActionType else { return nil }
        return activity.userInfo?[CSSearchableItemActivityIdentifier] as? String
    }

    // The system lost its index. Dart sends all of it again, now or at the
    // next start.
    private func reindex(_ acknowledge: @escaping () -> Void) {
        UserDefaults.standard.set(true, forKey: Self.reindexKey)
        acknowledge()
        DispatchQueue.main.async {
            self.channel?.invokeMethod("reindex", arguments: nil) { answer in
                if answer as? Bool == true { UserDefaults.standard.removeObject(forKey: Self.reindexKey) }
            }
        }
    }

    func searchableIndex(
        _ searchableIndex: CSSearchableIndex,
        reindexAllSearchableItemsWithAcknowledgementHandler acknowledgementHandler: @escaping () -> Void
    ) {
        reindex(acknowledgementHandler)
    }

    func searchableIndex(
        _ searchableIndex: CSSearchableIndex,
        reindexSearchableItemsWithIdentifiers identifiers: [String],
        acknowledgementHandler: @escaping () -> Void
    ) {
        reindex(acknowledgementHandler)
    }
}
