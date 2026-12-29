import CryptoKit
@preconcurrency import ImageIO
import UIKit

/// Small copies of covers in the folder shared with the widgets, which never
/// load anything themselves.
final class WidgetCovers: @unchecked Sendable {
    struct Cover {
        let name: String
        let tone: CoverTone
    }

    private static let byteLimit: Int64 = 20 * 1024 * 1024
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        return URLSession(configuration: configuration)
    }()

    private let prefix: String
    private let side: Int
    // Every file is written, read and removed here, one after the other.
    private let files: DispatchQueue
    private let lock = NSLock()
    private var ready: [String: Cover] = [:]
    private var loading: Set<String> = []
    private var failed: [String: Date] = [:]

    init(prefix: String, side: Int) {
        self.prefix = prefix
        self.side = side
        files = DispatchQueue(label: "com.zarz.mornye.widget-covers.\(prefix)", qos: .utility)
    }

    /// The file of the cover at `source`, whether it is there yet or not.
    func name(_ source: String) -> String {
        let hash = SHA256.hash(data: Data(source.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        return "\(prefix)\(hash).jpg"
    }

    func cover(_ source: String) -> Cover? { lock.withLock { ready[source] } }

    /// Brings the covers that are missing; `done` runs once, after the last of
    /// them, when there is at least one more to show.
    func load(_ sources: [String], done: @escaping @Sendable () -> Void) {
        guard let folder = PlayerWidgetState.container else { return }
        let missing = lock.withLock {
            let wanted = Set(sources).filter { source in
                !source.isEmpty && ready[source] == nil && !loading.contains(source)
                    && (failed[source].map { Date().timeIntervalSince($0) > 60 } ?? true)
            }
            loading.formUnion(wanted)
            return wanted
        }
        guard !missing.isEmpty else { return }
        let group = DispatchGroup()
        for source in missing {
            group.enter()
            files.async {
                let file = folder.appendingPathComponent(self.name(source))
                if let cover = self.stored(at: file) {
                    self.finish(source, cover)
                    group.leave()
                    return
                }
                self.fetch(source) { original in
                    self.files.async {
                        self.finish(source, original.flatMap { self.store($0, at: file) })
                        group.leave()
                    }
                }
            }
        }
        group.notify(queue: files) {
            if missing.contains(where: { self.cover($0) != nil }) { done() }
        }
    }

    /// Removes every copy but those of `sources`.
    func keep(_ sources: Set<String>) {
        lock.withLock {
            ready = ready.filter { sources.contains($0.key) }
            failed = failed.filter { sources.contains($0.key) }
        }
        let names = Set(sources.map(name))
        files.async {
            guard let folder = PlayerWidgetState.container,
                  let all = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
            for file in all where file.lastPathComponent.hasPrefix(self.prefix) && !names.contains(file.lastPathComponent) {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    private func finish(_ source: String, _ cover: Cover?) {
        lock.withLock {
            loading.remove(source)
            ready[source] = cover
            failed[source] = cover == nil ? Date() : nil
        }
    }

    private func stored(at file: URL) -> Cover? {
        guard let data = try? Data(contentsOf: file), let tone = CoverTone(data) else { return nil }
        return Cover(name: file.lastPathComponent, tone: tone)
    }

    private func store(_ original: CGImageSource, at file: URL) -> Cover? {
        guard let image = scaled(original), let tone = CoverTone(image),
              let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.85),
              (try? data.write(to: file, options: .atomic)) != nil else { return nil }
        return Cover(name: file.lastPathComponent, tone: tone)
    }

    /// `source` is a web address, a file address or a plain path.
    private func fetch(_ source: String, then done: @escaping @Sendable (CGImageSource?) -> Void) {
        guard source.hasPrefix("http://") || source.hasPrefix("https://") else {
            let file = source.hasPrefix("file:") ? URL(string: source) : URL(fileURLWithPath: source)
            let bytes = file.flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } ?? 0
            guard let file, bytes > 0, bytes <= Self.byteLimit else { done(nil); return }
            done(CGImageSourceCreateWithURL(file as CFURL, nil))
            return
        }
        guard let url = URL(string: source) else { done(nil); return }
        var watch: NSKeyValueObservation?
        let task = Self.session.downloadTask(with: url) { file, response, _ in
            watch?.invalidate()
            watch = nil
            guard let file, (response as? HTTPURLResponse)?.statusCode == 200,
                  let data = try? Data(contentsOf: file) else { done(nil); return }
            done(CGImageSourceCreateWithData(data as CFData, nil))
        }
        watch = task.observe(\.countOfBytesReceived) { task, _ in
            if task.countOfBytesReceived > Self.byteLimit { task.cancel() }
        }
        task.resume()
    }

    /// The middle square of the picture, about `side` pixels wide.
    private func scaled(_ original: CGImageSource) -> CGImage? {
        let values = CGImageSourceCopyPropertiesAtIndex(original, 0, nil) as? [CFString: Any]
        let width = values?[kCGImagePropertyPixelWidth] as? Double ?? 1
        let height = values?[kCGImagePropertyPixelHeight] as? Double ?? 1
        guard width > 0, height > 0 else { return nil }
        let stretch = min(4, max(width, height) / min(width, height))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Double(side) * stretch,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(original, 0, options as CFDictionary) else { return nil }
        let edge = min(image.width, image.height)
        return image.cropping(to: CGRect(x: (image.width - edge) / 2, y: (image.height - edge) / 2, width: edge, height: edge))
    }
}
