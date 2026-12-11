import Foundation
import Observation
import UIKit
import ImageIO

/// Talks to Melete. Today the "server" is design/tools/serve.py; the paths below
/// stand in for /api/v1 routes that don't exist yet (see design/DESIGN.md).
@Observable
final class MeleteClient {
    enum LibraryState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    let base: URL
    private(set) var library: [LibraryEntry] = []
    private(set) var state: LibraryState = .loading

    private let session: URLSession
    private let decoder = JSONDecoder()

    init(base: URL? = nil) {
        let configured = Bundle.main.object(forInfoDictionaryKey: "MeleteServerURL") as? String
        // swiftlint:disable:next force_unwrapping
        self.base = base ?? URL(string: configured ?? "") ?? URL(string: "http://127.0.0.1:4173/")!
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.urlCache = URLCache(memoryCapacity: 64 << 20, diskCapacity: 512 << 20)
        session = URLSession(configuration: config)
    }

    // MARK: Library

    func loadLibrary() async {
        if library.isEmpty { state = .loading }
        do {
            library = try await get([LibraryEntry].self, url: base.appending(path: "media/library.json"))
            state = .loaded
        } catch {
            state = .failed(Self.describe(error))
        }
    }

    func entry(_ id: String) -> LibraryEntry? { library.first { $0.id == id } }

    /// Series in library order, each with its volumes sorted.
    var series: [(name: String, kind: LibraryEntry.Kind, items: [LibraryEntry])] {
        var order: [String] = []
        var groups: [String: [LibraryEntry]] = [:]
        for item in library {
            if groups[item.series] == nil { order.append(item.series) }
            groups[item.series, default: []].append(item)
        }
        return order.map { name in
            let items = groups[name, default: []].sorted { $0.order < $1.order }
            return (name, items[0].kind, items)
        }
    }

    // MARK: Publications

    func url(for entry: LibraryEntry, _ href: String) -> URL {
        base.appending(path: entry.path).appending(path: href)
    }

    func coverURL(_ entry: LibraryEntry, large: Bool = false) -> URL {
        url(for: entry, large && entry.kind == .book ? "cover-large.jpg" : "cover.jpg")
    }

    func divina(_ entry: LibraryEntry) async throws -> DivinaManifest {
        try await get(DivinaManifest.self, url: url(for: entry, "manifest.json"))
    }

    func book(_ entry: LibraryEntry) async throws -> BookManifest {
        try await get(BookManifest.self, url: url(for: entry, "manifest.json"))
    }

    func chapter(_ entry: LibraryEntry, _ chapter: BookManifest.Chapter) async throws -> ChapterContent {
        try await get(ChapterContent.self, url: url(for: entry, chapter.href))
    }

    // MARK: Plumbing

    private func get<T: Decodable & Sendable>(_ type: T.Type, url: URL) async throws -> T {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try await Task.detached(priority: .userInitiated) {
            try JSONDecoder().decode(T.self, from: data)
        }.value
    }

    func data(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.fileDoesNotExist)
        }
        return data
    }

    static func describe(_ error: Error) -> String {
        if let url = error as? URLError {
            switch url.code {
            case .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet, .timedOut:
                return "Can't reach Melete. Check that the server is running, then try again."
            default: break
            }
        }
        return "Melete sent something the app couldn't read. Try again."
    }
}

/// Decoded images, downsampled to what the screen needs.
final class ImageStore {
    static let shared = ImageStore()
    private let cache = NSCache<NSString, UIImage>()

    init() { cache.totalCostLimit = 192 << 20 }

    func cached(_ url: URL, maxPixel: CGFloat) -> UIImage? {
        cache.object(forKey: key(url, maxPixel))
    }

    func image(_ url: URL, maxPixel: CGFloat, client: MeleteClient) async throws -> UIImage {
        let k = key(url, maxPixel)
        if let hit = cache.object(forKey: k) { return hit }
        let data = try await client.data(url)
        let image = try await Task.detached(priority: .userInitiated) {
            try Self.downsample(data, maxPixel: maxPixel)
        }.value
        cache.setObject(image, forKey: k, cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4))
        return image
    }

    private func key(_ url: URL, _ size: CGFloat) -> NSString { "\(url.absoluteString)#\(Int(size))" as NSString }

    nonisolated static func downsample(_ data: Data, maxPixel: CGFloat) throws -> UIImage {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else { throw URLError(.cannotDecodeContentData) }
        let thumb = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumb) else { throw URLError(.cannotDecodeContentData) }
        return UIImage(cgImage: cg)
    }
}
