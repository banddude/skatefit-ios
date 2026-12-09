import Foundation
import Combine

/// Shared catalog and completed-video cache. A failed refresh never removes usable content.
@MainActor
final class GitHubContentService: ObservableObject {
    static let shared = GitHubContentService()
    static let catalogURL = URL(string: "https://raw.githubusercontent.com/banddude/skate-fit-files/main/workouts.json")!
    static let videoBaseURL = URL(string: "https://media.githubusercontent.com/media/banddude/skate-fit-files/main/videos/")!
    static let maximumVideoBytes: Int64 = 512 * 1024 * 1024

    let cacheDirectory: URL
    private let session: URLSession
    private let bundledCatalogURL: URL?
    private let defaults: UserDefaults
    private var downloads: [String: Task<URL, Error>] = [:]
    @Published private(set) var isUpdating = false
    @Published private(set) var lastUpdateDate: Date?
    @Published private(set) var updateAvailable = false
    @Published private(set) var videoBytes: [String: Int64] = [:]
    @Published private(set) var activeDownloadCount = 0

    init(cacheDirectory: URL? = nil, session: URLSession = .shared,
         bundledCatalogURL: URL? = Bundle.main.url(forResource: "workouts", withExtension: "json"),
         defaults: UserDefaults = .standard) {
        self.cacheDirectory = cacheDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GitHubContent", isDirectory: true)
        self.session = session
        self.bundledCatalogURL = bundledCatalogURL
        self.defaults = defaults
        self.lastUpdateDate = defaults.object(forKey: "GitHubContentLastUpdate") as? Date
        refreshVideoInventory()
    }

    var videosDirectory: URL { cacheDirectory.appendingPathComponent("videos", isDirectory: true) }
    private var catalogCacheURL: URL { cacheDirectory.appendingPathComponent("workouts.json") }

    private func validCatalog(at url: URL?) -> [WorkoutContainer]? {
        guard let url,
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= 5 * 1024 * 1024,
              let data = try? Data(contentsOf: url) else { return nil }
        return try? Self.decodeCatalog(data)
    }

    static func revision(of workouts: [WorkoutContainer]) -> Int { workouts.first?.contentRevision ?? 0 }

    func loadWorkouts() async throws -> [WorkoutContainer] {
        let cached = validCatalog(at: catalogCacheURL)
        let bundled = validCatalog(at: bundledCatalogURL)
        if let bundled, cached == nil || Self.revision(of: bundled) > Self.revision(of: cached!) { return bundled }
        if let cached { return cached }
        return try await downloadAndCacheWorkouts()
    }

    static func decodeCatalog(_ data: Data) throws -> [WorkoutContainer] {
        guard data.count <= 5 * 1024 * 1024 else { throw ContentError.invalidCatalog }
        let workouts = try JSONDecoder().decode([WorkoutContainer].self, from: data)
        if let objects = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
           objects.contains(where: { $0["content_revision"] is NSNull }) { throw ContentError.invalidCatalog }
        guard !workouts.isEmpty, Set(workouts.map(\.libraryID)).count == workouts.count,
              workouts.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.exercises.isEmpty }) else {
            throw ContentError.invalidCatalog
        }
        let revisions = Set(workouts.map { $0.contentRevision ?? 0 })
        guard revisions.count == 1, revisions.allSatisfy({ $0 >= 0 }) else { throw ContentError.invalidCatalog }
        for exercise in workouts.flatMap(\.exercises) {
            guard !exercise.move.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ContentError.invalidCatalog }
            if let video = exercise.videoFile, !video.isEmpty { _ = try Self.normalizedVideoFilename(video) }
        }
        return workouts
    }

    func downloadAndCacheWorkouts() async throws -> [WorkoutContainer] {
        var request = URLRequest(url: Self.catalogURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ContentError.downloadFailed }
        let workouts = try Self.decodeCatalog(data)
        let minimumRevision = max(Self.revision(of: validCatalog(at: bundledCatalogURL) ?? []),
                                  Self.revision(of: validCatalog(at: catalogCacheURL) ?? []))
        guard Self.revision(of: workouts) >= minimumRevision else { throw ContentError.invalidCatalog }
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try data.write(to: catalogCacheURL, options: .atomic)
        lastUpdateDate = Date()
        defaults.set(lastUpdateDate, forKey: "GitHubContentLastUpdate")
        updateAvailable = false
        return workouts
    }

    func updateContent() async throws {
        guard !isUpdating else { return }
        isUpdating = true
        defer { isUpdating = false }
        _ = try await downloadAndCacheWorkouts()
    }

    static func normalizedVideoFilename(_ value: String) throws -> String {
        let filename = value.hasSuffix(".mp4") ? value : value + ".mp4"
        guard filename.range(of: #"^[A-Za-z0-9][A-Za-z0-9_-]*\.mp4$"#, options: .regularExpression) != nil else {
            throw ContentError.invalidFilename
        }
        return filename
    }

    func cachedVideoURL(fileName: String) -> URL? {
        guard let name = try? Self.normalizedVideoFilename(fileName) else { return nil }
        let url = videosDirectory.appendingPathComponent(name)
        return MP4FileValidator.isValid(url, maximumBytes: Self.maximumVideoBytes) ? url : nil
    }

    func downloadVideo(fileName: String) async throws -> URL {
        let name = try Self.normalizedVideoFilename(fileName)
        if let existing = downloads[name] { return try await existing.value }
        if let cached = cachedVideoURL(fileName: name) { return cached }
        let destination = videosDirectory.appendingPathComponent(name)
        try validateVideoDestination(destination)
        let task = Task<URL, Error> {
            let url = Self.videoBaseURL.appendingPathComponent(name)
            let (temporaryURL, response) = try await session.download(for: URLRequest(url: url, timeoutInterval: 120))
            defer { try? FileManager.default.removeItem(at: temporaryURL) }
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  MP4FileValidator.isValid(temporaryURL, maximumBytes: Self.maximumVideoBytes) else {
                throw ContentError.invalidVideo
            }
            let size = try temporaryURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard response.expectedContentLength <= 0 || response.expectedContentLength == Int64(size) else {
                throw ContentError.invalidVideo
            }
            try FileManager.default.createDirectory(at: videosDirectory, withIntermediateDirectories: true)
            var directory = videosDirectory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? directory.setResourceValues(values)
            // Recheck after the transfer; never recursively remove an unexpected directory.
            try validateVideoDestination(destination)
            if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
            try FileManager.default.moveItem(at: temporaryURL, to: destination)
            videoBytes[name] = Int64(size)
            return destination
        }
        downloads[name] = task
        activeDownloadCount = downloads.count
        defer {
            downloads.removeValue(forKey: name)
            activeDownloadCount = downloads.count
        }
        return try await task.value
    }

    private func validateVideoDestination(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw ContentError.invalidVideo }
    }

    func invalidateVideo(fileName: String) throws {
        let name = try Self.normalizedVideoFilename(fileName)
        guard downloads[name] == nil else { throw ContentError.busy }
        let url = videosDirectory.appendingPathComponent(name)
        try validateVideoDestination(url)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        videoBytes.removeValue(forKey: name)
    }

    func refreshVideoInventory() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: videosDirectory,
             includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])) ?? []
        var inventory: [String: Int64] = [:]
        for url in urls where url.pathExtension == "mp4" {
            guard (try? Self.normalizedVideoFilename(url.lastPathComponent)) != nil,
                  MP4FileValidator.isValid(url, maximumBytes: Self.maximumVideoBytes),
                  let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { continue }
            inventory[url.lastPathComponent] = Int64(size)
        }
        videoBytes = inventory
    }

    /// Removes completed video files only. Catalog, favorites, playlists and workout history remain.
    func clearDownloadedVideos() throws {
        guard downloads.isEmpty else { throw ContentError.busy }
        guard FileManager.default.fileExists(atPath: videosDirectory.path) else { videoBytes = [:]; return }
        let urls = try FileManager.default.contentsOfDirectory(at: videosDirectory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        defer { refreshVideoInventory() }
        for url in urls where url.pathExtension == "mp4" {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true,
                  (try? Self.normalizedVideoFilename(url.lastPathComponent)) != nil else { continue }
            try FileManager.default.removeItem(at: url)
        }
    }

    func getCacheSize() -> String {
        ByteCountFormatter.string(fromByteCount: videoBytes.values.reduce(0, +), countStyle: .file)
    }
}

enum ContentError: LocalizedError {
    case invalidCatalog, invalidFilename, invalidVideo, downloadFailed, busy
    var errorDescription: String? {
        switch self {
        case .invalidCatalog: return "The workout catalog is incomplete or invalid. Saved instructions are still available."
        case .invalidFilename: return "This exercise has an invalid video filename."
        case .invalidVideo: return "The video download was incomplete or invalid. Please retry."
        case .downloadFailed: return "The content server could not complete the request. Please retry."
        case .busy: return "Wait for the current video download to finish before removing videos."
        }
    }
}

/// Checks complete ISO BMFF boxes without loading a whole video into memory.
enum MP4FileValidator {
    static func isValid(_ url: URL, maximumBytes: Int64) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let bytes = values.fileSize, bytes >= 32, Int64(bytes) <= maximumBytes,
              let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let length = UInt64(bytes)
        var offset: UInt64 = 0
        var hasType = false, hasMovie = false, hasMedia = false
        do {
            while offset < length {
                guard length - offset >= 8 else { return false }
                try handle.seek(toOffset: offset)
                guard let header = try handle.read(upToCount: 8), header.count == 8 else { return false }
                var size = header.prefix(4).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
                let type = String(decoding: header.suffix(4), as: UTF8.self)
                var headerSize: UInt64 = 8
                if size == 1 {
                    guard let large = try handle.read(upToCount: 8), large.count == 8 else { return false }
                    size = large.reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
                    headerSize = 16
                } else if size == 0 { size = length - offset }
                guard size >= headerSize, size <= length - offset else { return false }
                if type == "ftyp" { guard size >= headerSize + 8 else { return false }; hasType = true }
                if type == "moov" { guard size > headerSize else { return false }; hasMovie = true }
                if type == "mdat" { guard size > headerSize else { return false }; hasMedia = true }
                offset += size
            }
            return hasType && hasMovie && hasMedia && offset == length
        } catch { return false }
    }
}
