import Foundation

// Shapes Melete will serve (docs/BOOKS.md): Readium Divina for comics,
// Readium WebPub (EPUB profile) for books, Readium Locator for progress.
// Until Melete has these endpoints, design/tools/prepare.py writes the same
// shapes to disk and design/tools/serve.py serves them.

nonisolated struct LibraryEntry: Decodable, Identifiable, Hashable, Sendable {
    enum Kind: String, Decodable, Sendable { case manga, book }

    let kind: Kind
    let id: String
    let series: String
    let path: String
    // Manga
    let volume: Int?
    let year: Int?
    let pages: Int?
    let prepared: Bool?
    // Books
    let title: String?
    let author: String?
    let position: Int?
    let words: Int?
    let chapters: Int?

    var displayTitle: String {
        switch kind {
        case .manga: "Volume \(volume ?? 0)"
        case .book: title ?? series
        }
    }

    var fullTitle: String {
        switch kind {
        case .manga: "\(series), Vol. \(volume ?? 0)"
        case .book: title ?? series
        }
    }

    /// Order inside its series.
    var order: Int { volume ?? position ?? 0 }
    var isReadable: Bool { kind == .book || prepared == true }
}

nonisolated struct DivinaManifest: Decodable, Sendable {
    struct Metadata: Decodable, Sendable {
        let title: String
        let series: String?
        let position: Int?
        let readingProgression: String?
        let numberOfPages: Int?
        let prepared: Bool?
    }

    struct Page: Decodable, Sendable {
        struct Properties: Decodable, Sendable { let double: Bool? }
        let href: String?
        let width: Int
        let height: Int
        let properties: Properties?

        var isDouble: Bool { properties?.double ?? (width > height) }
        var aspect: CGFloat { CGFloat(width) / CGFloat(max(height, 1)) }
    }

    struct Chapter: Decodable, Sendable {
        let number: String?
        let title: String
        let start: Int
    }

    let metadata: Metadata
    let readingOrder: [Page]
    let toc: [Chapter]?

    var isRightToLeft: Bool { metadata.readingProgression != "ltr" }

    func chapter(containing page: Int) -> Chapter? {
        (toc ?? []).last { $0.start <= page }
    }
}

nonisolated struct BookManifest: Decodable, Sendable {
    struct Metadata: Decodable, Sendable {
        let title: String
        let author: String?
        let series: String?
        let position: Int?
        let words: Int?
    }

    struct Chapter: Decodable, Sendable, Hashable {
        let href: String
        let title: String
        let words: Int
        let images: Int?
    }

    let metadata: Metadata
    let toc: [Chapter]
}

/// One chapter's content, as blocks. Italic runs are wrapped in U+0001 … U+0002.
nonisolated struct ChapterContent: Decodable, Sendable {
    struct Block: Decodable, Sendable {
        let t: String
        let x: String?
        let src: String?
        let w: Int?
        let h: Int?
    }
    let blocks: [Block]
}

/// Readium Locator: where the reader is, in a form KOReader sync and Melete share.
nonisolated struct Locator: Codable, Sendable, Equatable {
    var href: String
    var progression: Double          // inside this resource, 0…1
    var totalProgression: Double     // inside the publication, 0…1
    var title: String?
    var text: String?                // a few words before the position, for "where you left off"
    var updated: Date = .now
}
