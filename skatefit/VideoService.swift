import Foundation

@MainActor
final class VideoService: ObservableObject {
    static let shared = VideoService()
    private let content = GitHubContentService.shared
    private init() {}

    func getVideoURL(for fileName: String) -> URL? { content.cachedVideoURL(fileName: fileName) }

    func getVideoURLAsync(for fileName: String) async -> URL? {
        try? await content.downloadVideo(fileName: fileName)
    }

    func loadVideo(for fileName: String) async throws -> URL {
        try await content.downloadVideo(fileName: fileName)
    }

    func retryVideo(for fileName: String) async throws -> URL {
        try content.invalidateVideo(fileName: fileName)
        return try await content.downloadVideo(fileName: fileName)
    }

    func isVideoAvailable(fileName: String) -> Bool { getVideoURL(for: fileName) != nil }
}
