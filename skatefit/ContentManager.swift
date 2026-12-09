import Foundation
import Combine

@MainActor
final class ContentManager: ObservableObject {
    static let shared = ContentManager()
    @Published private(set) var isInitializing = false
    @Published private(set) var initializationError: String?
    @Published var workoutContainers: [WorkoutContainer] = []
    private let service: GitHubContentService
    private var refreshTask: Task<Void, Never>?

    init(service: GitHubContentService? = nil) { self.service = service ?? .shared }

    func initializeContent() async {
        guard !isInitializing else { return }
        isInitializing = true
        initializationError = nil
        do {
            workoutContainers = try await service.loadWorkouts()
        } catch {
            initializationError = "Unable to load workout instructions: \(error.localizedDescription)"
        }
        isInitializing = false
        // Display the bundled/cached catalog immediately, even without a network connection.
        if !workoutContainers.isEmpty {
            refreshTask = Task { [weak self] in
                guard let self else { return }
                await self.refreshContent()
            }
        }
    }

    func refreshContent() async {
        guard !isInitializing else { return }
        isInitializing = true
        initializationError = nil
        defer { isInitializing = false }
        do {
            workoutContainers = try await service.downloadAndCacheWorkouts()
        } catch {
            initializationError = workoutContainers.isEmpty
                ? "Unable to load workout instructions: \(error.localizedDescription)"
                : "Using saved workout instructions. The catalog could not refresh. Pull down to retry."
        }
    }
}
