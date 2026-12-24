import Foundation
import os

/// Parsed metadata from a standard Kodi, Emby, or Jellyfin `.nfo` sidecar XML file.
public struct NFOMetadata: Codable, Equatable, Hashable, Sendable {
    /// Supported root element types inside standard media `.nfo` files.
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// Standalone feature film metadata (`<movie>`).
        case movie
        /// Television series metadata (`<tvshow>`).
        case tvshow
        /// Individual episode metadata (`<episodedetails>`).
        case episodedetails
    }

    /// Root media kind declared by the `.nfo` document.
    public var kind: Kind
    /// Localized display title.
    public var title: String
    /// Original language title, if distinct from `title`.
    public var originalTitle: String?
    /// Synopsis or plot summary.
    public var plot: String?
    /// Release year, when present.
    public var year: Int?
    /// Viewer rating score (0–10 scale).
    public var rating: Double?
    /// The Movie Database (TMDB) identifier.
    public var tmdbID: String?
    /// IMDb identifier (for example `tt0133093`).
    public var imdbID: String?
    /// Genre tags.
    public var genres: [String]
    /// Principal cast names.
    public var actors: [String]
    /// Optional local sidecar poster file path resolved beside the media file.
    public var localPosterPath: String?

    public init(
        kind: Kind = .movie,
        title: String,
        originalTitle: String? = nil,
        plot: String? = nil,
        year: Int? = nil,
        rating: Double? = nil,
        tmdbID: String? = nil,
        imdbID: String? = nil,
        genres: [String] = [],
        actors: [String] = [],
        localPosterPath: String? = nil
    ) {
        self.kind = kind
        self.title = title
        self.originalTitle = originalTitle
        self.plot = plot
        self.year = year
        self.rating = rating
        self.tmdbID = tmdbID
        self.imdbID = imdbID
        self.genres = genres
        self.actors = actors
        self.localPosterPath = localPosterPath
    }

    /// Serializes this metadata into a standards-compliant Kodi/Emby `.nfo` XML string with proper entity escaping.
    public func exportXML() -> String {
        var lines: [String] = [
            "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>",
            "<\(kind.rawValue)>",
            "  <title>\(NFOParser.escapeXML(title))</title>",
        ]
        if let originalTitle, !originalTitle.isEmpty {
            lines.append("  <originaltitle>\(NFOParser.escapeXML(originalTitle))</originaltitle>")
        }
        if let year {
            lines.append("  <year>\(year)</year>")
        }
        if let rating {
            lines.append("  <rating>\(String(format: "%.1f", rating))</rating>")
        }
        if let plot, !plot.isEmpty {
            lines.append("  <plot>\(NFOParser.escapeXML(plot))</plot>")
        }
        if let tmdbID, !tmdbID.isEmpty {
            lines.append("  <tmdbid>\(NFOParser.escapeXML(tmdbID))</tmdbid>")
            lines.append("  <uniqueid type=\"tmdb\" default=\"true\">\(NFOParser.escapeXML(tmdbID))</uniqueid>")
        }
        if let imdbID, !imdbID.isEmpty {
            lines.append("  <imdbid>\(NFOParser.escapeXML(imdbID))</imdbid>")
            lines.append("  <uniqueid type=\"imdb\">\(NFOParser.escapeXML(imdbID))</uniqueid>")
        }
        for genre in genres where !genre.isEmpty {
            lines.append("  <genre>\(NFOParser.escapeXML(genre))</genre>")
        }
        for actor in actors where !actor.isEmpty {
            lines.append("  <actor><name>\(NFOParser.escapeXML(actor))</name></actor>")
        }
        lines.append("</\(kind.rawValue)>")
        return lines.joined(separator: "\n") + "\n"
    }
}

/// Safe, zero-dependency XML parser and sidecar helper for Kodi/Emby/Jellyfin `.nfo` files.
public enum NFOParser {
    /// Maximum `.nfo` payload size accepted (512 KiB) to guard against XML bomb or oversized input DoS.
    public static let maxFileBytes = 512 * 1024
    /// File extension for NFO sidecar files.
    public static let fileExtension = "nfo"
    /// Common local poster filenames searched beside media files and folders.
    private static let sharedPosterNames = ["poster.jpg", "poster.png", "folder.jpg", "folder.png", "cover.jpg"]

    /// Parses `.nfo` XML bytes with external entities disabled to prevent XXE attacks.
    public static func parse(data: Data) -> NFOMetadata? {
        guard !data.isEmpty, data.count <= maxFileBytes else { return nil }
        // Reject DOCTYPE declarations explicitly as defense-in-depth against XXE and entity expansion attacks.
        if let prefix = String(data: data.prefix(4096), encoding: .utf8),
           prefix.localizedCaseInsensitiveContains("<!DOCTYPE") {
            return nil
        }
        let delegate = ParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        parser.delegate = delegate
        guard parser.parse() else { return nil }
        return delegate.buildMetadata()
    }

    /// Reads and parses a sidecar `.nfo` file located beside `mediaURL`, attaching any sibling local poster.
    public static func loadSidecar(for mediaURL: URL) -> NFOMetadata? {
        guard mediaURL.isFileURL else { return nil }
        let nfoURL = sidecarNFOURL(for: mediaURL)
        let posterURL = sidecarPosterURL(for: mediaURL)
        guard let data = try? Data(contentsOf: nfoURL), var metadata = parse(data: data) else {
            return nil
        }
        metadata.localPosterPath = posterURL?.path
        return metadata
    }

    /// Writes `metadata` atomically to the sidecar `.nfo` path beside `mediaURL`, validating parent directory containment.
    public static func writeSidecar(_ metadata: NFOMetadata, for mediaURL: URL) throws {
        guard mediaURL.isFileURL else {
            throw CocoaError(.fileWriteUnsupportedScheme)
        }
        let parent = mediaURL.deletingLastPathComponent().standardizedFileURL
        let target = sidecarNFOURL(for: mediaURL).standardizedFileURL
        // Ensure the written file stays strictly inside the media file's parent directory.
        guard target.deletingLastPathComponent() == parent else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let xmlData = Data(metadata.exportXML().utf8)
        try xmlData.write(to: target, options: .atomic)
    }

    /// Returns the expected sidecar `.nfo` URL alongside `mediaURL`.
    public static func sidecarNFOURL(for mediaURL: URL) -> URL {
        mediaURL.deletingPathExtension().appendingPathExtension(fileExtension)
    }

    /// Finds a local sibling poster image (`<stem>-poster.jpg`, `<stem>.jpg`, `poster.jpg`, `folder.jpg`) beside `mediaURL`.
    public static func sidecarPosterURL(for mediaURL: URL) -> URL? {
        guard mediaURL.isFileURL else { return nil }
        let dir = mediaURL.deletingLastPathComponent()
        let stem = mediaURL.deletingPathExtension().lastPathComponent
        let candidates = [
            "\(stem)-poster.jpg",
            "\(stem)-poster.png",
            "\(stem).jpg",
            "\(stem).png",
        ] + sharedPosterNames
        let fm = FileManager.default
        for name in candidates {
            let candidate = dir.appendingPathComponent(name)
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    /// Escapes XML special characters to keep exported `.nfo` files well-formed and injection-safe.
    public static func escapeXML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    /// Stateful `XMLParserDelegate` extracting standard Kodi/Emby `.nfo` elements.
    private final class ParserDelegate: NSObject, XMLParserDelegate {
        private var kind: NFOMetadata.Kind?
        private var pathStack: [String] = []
        private var buffer = ""
        private var uniqueIDType: String?
        private var title = ""
        private var originalTitle: String?
        private var plot: String?
        private var year: Int?
        private var rating: Double?
        private var tmdbID: String?
        private var imdbID: String?
        private var genres: [String] = []
        private var actors: [String] = []

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String]
        ) {
            let lower = elementName.lowercased()
            if pathStack.isEmpty {
                kind = NFOMetadata.Kind(rawValue: lower)
            }
            pathStack.append(lower)
            buffer = ""
            uniqueIDType = lower == "uniqueid" ? attributeDict["type"]?.lowercased() : nil
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            buffer += string
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            let lower = elementName.lowercased()
            let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            let parent = pathStack.count >= 2 ? pathStack[pathStack.count - 2] : nil
            if !trimmed.isEmpty {
                switch lower {
                case "title" where parent == kind?.rawValue:
                    title = trimmed
                case "originaltitle" where parent == kind?.rawValue:
                    originalTitle = trimmed
                case "plot", "outline":
                    if plot == nil || lower == "plot" { plot = trimmed }
                case "year":
                    if let parsedYear = Int(trimmed.prefix(4)) { year = parsedYear }
                case "rating", "value":
                    if lower == "rating" || parent == "rating", let score = Double(trimmed) {
                        rating = score
                    }
                case "tmdbid":
                    tmdbID = trimmed
                case "imdbid":
                    imdbID = trimmed
                case "id":
                    if trimmed.lowercased().hasPrefix("tt") {
                        imdbID = imdbID ?? trimmed
                    } else if trimmed.allSatisfy(\.isNumber) {
                        tmdbID = tmdbID ?? trimmed
                    }
                case "uniqueid":
                    if uniqueIDType == "tmdb" {
                        tmdbID = trimmed
                    } else if uniqueIDType == "imdb" {
                        imdbID = trimmed
                    }
                case "genre":
                    if !genres.contains(trimmed) { genres.append(trimmed) }
                case "name" where parent == "actor":
                    if !actors.contains(trimmed) { actors.append(trimmed) }
                default:
                    break
                }
            }
            if !pathStack.isEmpty { pathStack.removeLast() }
            buffer = ""
            uniqueIDType = nil
        }

        func buildMetadata() -> NFOMetadata? {
            guard let kind, !title.isEmpty else { return nil }
            return NFOMetadata(
                kind: kind,
                title: title,
                originalTitle: originalTitle,
                plot: plot,
                year: year,
                rating: rating,
                tmdbID: tmdbID,
                imdbID: imdbID,
                genres: genres,
                actors: actors
            )
        }
    }
}

/// Thread-safe local store holding manual NFO/metadata overrides for cloud and local library files.
public final class ManualMetadataOverrides: Sendable {
    /// Shared singleton instance persisted in `UserDefaults`.
    public static let shared = ManualMetadataOverrides()
    /// Storage key for JSON-encoded `[itemKey: NFOMetadata]`.
    private static let storageKey = "library.manualMetadataOverrides"

    private let lock = OSAllocatedUnfairLock(initialState: [String: NFOMetadata]())

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([String: NFOMetadata].self, from: data) {
            lock.withLock { $0 = decoded }
        }
    }

    /// Returns any saved manual metadata override for `key`.
    public func metadata(for key: String) -> NFOMetadata? {
        lock.withLock { $0[key] }
    }

    /// Saves or replaces the manual metadata override for `key`.
    public func save(_ metadata: NFOMetadata, for key: String) {
        let snapshot = lock.withLock { state -> [String: NFOMetadata] in
            state[key] = metadata
            return state
        }
        persist(snapshot)
    }

    /// Removes a manual override for `key`.
    public func remove(for key: String) {
        let snapshot = lock.withLock { state -> [String: NFOMetadata] in
            state.removeValue(forKey: key)
            return state
        }
        persist(snapshot)
    }

    private func persist(_ snapshot: [String: NFOMetadata]) {
        if let encoded = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(encoded, forKey: Self.storageKey)
        }
    }
}
