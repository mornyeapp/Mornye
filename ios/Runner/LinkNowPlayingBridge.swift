import AVFoundation
import CryptoKit
import Flutter
import NowPlaying
import UIKit

/// Remote playback shows as this app's own playback, as a Connect remote
/// does: while a paired computer plays, `keepAlive` holds the audio session
/// with a silent loop, so the Lock Screen, Dynamic Island and headset show
/// the app's Now Playing (the computer's song, its cover, its controls),
/// which the Dart media session publishes. The iOS 27 remote session
/// (`configure`/`update`/`end`), which shows the computer as an external
/// route like AirPlay, stays available.
@MainActor
final class LinkNowPlayingBridge {
    private let channel: FlutterMethodChannel
    private var keepAlive: AVAudioPlayer?

    init(messenger: FlutterBinaryMessenger) {
        channel = FlutterMethodChannel(name: "com.zarz.mornye/link_now_playing", binaryMessenger: messenger)
        let remote: (FlutterMethodCall, @escaping FlutterResult) -> Void
        if #available(iOS 27.0, *) {
            let controller = LinkNowPlayingController()
            remote = { call, result in controller.handle(call, result) }
        } else {
            remote = { call, result in result(call.method == "supported" ? false : nil) }
        }
        channel.setMethodCallHandler { [weak self] call, result in
            guard call.method == "keepAlive" else { remote(call, result); return }
            let on = (call.arguments as? [String: Any])?["on"] as? Bool == true
            self?.setKeepAlive(on)
            result(nil)
        }
    }

    deinit { channel.setMethodCallHandler(nil) }

    private func setKeepAlive(_ on: Bool) {
        guard on else {
            keepAlive?.stop()
            keepAlive = nil
            return
        }
        if #available(iOS 27.0, *) {
            // A card a previous version left would still show the computer
            // as a route beside the app's own Now Playing.
            Task {
                for stale in (try? await NowPlaying.RemoteMediaSession<LinkNowPlayingState>.sessions()) ?? [] {
                    try? await stale.end()
                }
            }
        }
        guard keepAlive == nil, let player = try? AVAudioPlayer(data: Self.silence) else { return }
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback { try? session.setCategory(.playback) }
        try? session.setActive(true)
        player.numberOfLoops = -1
        player.volume = 0
        player.play()
        keepAlive = player
    }

    /// One second of 8 kHz mono 16-bit silence as a WAV file.
    private static let silence: Data = {
        let samples = 8_000
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + samples * 2))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(8_000))
        append(UInt32(16_000))
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(samples * 2))
        data.append(Data(count: samples * 2))
        return data
    }()
}

@available(iOS 27.0, *)
@MainActor
private final class LinkNowPlayingController {
    private var binding: String?
    private var connection: LinkNowPlayingConnection?
    /// The shared Keychain refused the connection, so each session's
    /// attributes carry it to the extension.
    private var inlineConnection = false
    private var session: NowPlaying.RemoteMediaSession<LinkNowPlayingState>?
    private var pending: Task<Void, Never>?
    private var foreground: NSObjectProtocol?
    private var artworkSource: String?
    private var artworkFile: URL?

    init() {
        foreground = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in try? await self?.promote() }
        }
    }

    deinit {
        if let foreground { NotificationCenter.default.removeObserver(foreground) }
    }

    func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        if call.method == "supported" { result(true); return }
        // Serialize lifecycle calls across replacement Dart bindings. A slow
        // old start/end must never erase the new desktop's session.
        let previous = pending
        pending = Task { @MainActor in
            await previous?.value
            do {
                guard let values = call.arguments as? [String: Any],
                      let token = values["binding"] as? String else {
                    throw LinkNowPlayingError.invalidConnection
                }
                switch call.method {
                case "configure":
                    let data = try JSONSerialization.data(withJSONObject: values)
                    let connection = try JSONDecoder().decode(LinkNowPlayingConnection.self, from: data)
                    guard connection.address.scheme == "https", connection.address.host != nil,
                          connection.fingerprint.map({ $0.count == 64 && $0.allSatisfy(\.isHexDigit) }) ?? true,
                          !connection.apiKey.isEmpty else { throw LinkNowPlayingError.invalidConnection }
                    try await self.end()
                    // An install without the app group has no shared
                    // Keychain; the session must still start without it.
                    self.inlineConnection = (try? connection.save()) == nil
                    self.connection = connection
                    self.binding = token
                    result(nil)
                case "update":
                    guard token == self.binding, let connection = self.connection,
                          let snapshot = values["state"] as? [String: Any] else { result(nil); return }
                    var state = try JSONDecoder().decode(
                        LinkNowPlayingState.self, from: JSONSerialization.data(withJSONObject: snapshot)
                    )
                    guard state.id == connection.id else { throw LinkNowPlayingError.invalidConnection }
                    state.artwork = try? await self.sharedArtwork(state.artwork)
                    state.connection = self.inlineConnection ? connection : nil
                    if state.trackId.isEmpty {
                        try await self.session?.end()
                        self.session = nil
                    } else if let session = self.session {
                        try await session.update(state)
                    } else {
                        // Retire a card left by a terminated containing app.
                        for stale in try await NowPlaying.RemoteMediaSession<LinkNowPlayingState>.sessions() {
                            try await stale.end()
                        }
                        self.session = try await NowPlaying.RemoteMediaSession.start(attributes: state)
                        try await self.promote()
                    }
                    result(nil)
                case "end":
                    if token == self.binding { try await self.end() }
                    result(nil)
                default:
                    result(FlutterMethodNotImplemented)
                }
            } catch {
                // URL/authentication details are intentionally absent from the
                // channel error: the Dart log needs only the failed operation.
                result(FlutterError(code: "link_now_playing", message: "Could not \(call.method) the remote media session", details: nil))
            }
        }
    }

    private func promote() async throws {
        guard UIApplication.shared.applicationState == .active else { return }
        try await session?.requestToBecomeSystemPrimary()
    }

    private func end() async throws {
        defer {
            session = nil
            if let connection { LinkNowPlayingConnection.remove(connection.id) }
            connection = nil
            inlineConnection = false
            binding = nil
        }
        try await session?.end()
    }

    private func sharedArtwork(_ source: String?) async throws -> String? {
        guard let source, let url = URL(string: source) else { return nil }
        if !url.isFileURL {
            guard url.scheme == "https", var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  components.user == nil, components.password == nil else { return nil }
            // The extension supplies Bearer authentication itself. Keep paired
            // API keys and Subsonic authentication out of session attributes.
            let privateKeys: Set<String> = ["apikey", "api_key", "token", "access_token", "password", "authorization", "u", "p", "t", "s"]
            components.queryItems = components.queryItems?.filter {
                !privateKeys.contains($0.name.lowercased()) && $0.value != connection?.apiKey
            }
            return components.url?.absoluteString
        }
        if source == artworkSource { return artworkFile?.absoluteString }
        guard let group = LinkNowPlayingConnection.group,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        let oldFile = artworkFile
        let copied = try await Task.detached(priority: .utility) { () throws -> URL? in
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size <= 16 * 1024 * 1024 else { return nil }
            let directory = container.appendingPathComponent("LinkNowPlayingArtwork", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let name = SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
            let file = directory.appendingPathComponent(name)
            try Data(contentsOf: url).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: file.path)
            if let old = oldFile, old != file { try? FileManager.default.removeItem(at: old) }
            return file
        }.value
        guard let file = copied else { return nil }
        artworkSource = source
        artworkFile = file
        return file.absoluteString
    }
}
