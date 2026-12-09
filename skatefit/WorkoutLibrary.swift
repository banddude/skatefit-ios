import Foundation
import Combine

struct WorkoutPlaylist: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var workoutIDs: [String]

    init(id: UUID = UUID(), name: String, workoutIDs: [String] = []) {
        self.id = id
        self.name = name
        self.workoutIDs = workoutIDs
    }
}

@MainActor
final class WorkoutLibrary: ObservableObject {
    static let storageKey = "WorkoutLibrary.v1"
    static let recoveryStorageKey = "WorkoutLibrary.unreadableBackup"

    @Published private(set) var favoriteIDs: Set<String> = []
    @Published private(set) var playlists: [WorkoutPlaylist] = []
    @Published private(set) var recoveryMessage: String?

    private let userDefaults: UserDefaults
    private var unreadableSnapshot: Data?

    private struct Snapshot: Codable {
        let version: Int
        let favoriteIDs: [String]
        let playlists: [WorkoutPlaylist]
    }

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults

        guard let data = userDefaults.data(forKey: Self.storageKey) else { return }

        do {
            let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
            guard snapshot.version == 1 else {
                preserveUnreadableSnapshot(data)
                return
            }

            favoriteIDs = Set(Self.uniqueWorkoutIDs(snapshot.favoriteIDs))
            var seenPlaylistIDs: Set<UUID> = []
            playlists = snapshot.playlists.compactMap { playlist in
                let name = playlist.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, seenPlaylistIDs.insert(playlist.id).inserted else { return nil }
                return WorkoutPlaylist(
                    id: playlist.id,
                    name: name,
                    workoutIDs: Self.uniqueWorkoutIDs(playlist.workoutIDs)
                )
            }
        } catch {
            preserveUnreadableSnapshot(data)
        }
    }

    func isFavorite(_ workoutID: String) -> Bool {
        favoriteIDs.contains(workoutID)
    }

    func toggleFavorite(_ workoutID: String) {
        guard Self.isValidWorkoutID(workoutID) else { return }
        var updatedFavorites = favoriteIDs
        if !updatedFavorites.insert(workoutID).inserted {
            updatedFavorites.remove(workoutID)
        }
        persist(favoriteIDs: updatedFavorites, playlists: playlists)
    }

    @discardableResult
    func createPlaylist(name: String, workoutIDs: [String] = []) -> WorkoutPlaylist? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }
        let playlist = WorkoutPlaylist(
            name: trimmedName,
            workoutIDs: Self.uniqueWorkoutIDs(workoutIDs)
        )
        guard persist(favoriteIDs: favoriteIDs, playlists: playlists + [playlist]) else { return nil }
        return playlist
    }

    func renamePlaylist(id: UUID, name: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              let index = playlists.firstIndex(where: { $0.id == id }),
              playlists[index].name != trimmedName else { return }
        var updatedPlaylists = playlists
        updatedPlaylists[index].name = trimmedName
        persist(favoriteIDs: favoriteIDs, playlists: updatedPlaylists)
    }

    func deletePlaylist(id: UUID) {
        guard playlists.contains(where: { $0.id == id }) else { return }
        persist(favoriteIDs: favoriteIDs, playlists: playlists.filter { $0.id != id })
    }

    func addWorkout(_ workoutID: String, to playlistID: UUID) {
        guard Self.isValidWorkoutID(workoutID),
              let index = playlists.firstIndex(where: { $0.id == playlistID }),
              !playlists[index].workoutIDs.contains(workoutID) else { return }
        var updatedPlaylists = playlists
        updatedPlaylists[index].workoutIDs.append(workoutID)
        persist(favoriteIDs: favoriteIDs, playlists: updatedPlaylists)
    }

    func removeWorkout(_ workoutID: String, from playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }),
              playlists[index].workoutIDs.contains(workoutID) else { return }
        var updatedPlaylists = playlists
        updatedPlaylists[index].workoutIDs.removeAll { $0 == workoutID }
        persist(favoriteIDs: favoriteIDs, playlists: updatedPlaylists)
    }

    func moveWorkouts(in playlistID: UUID, from offsets: IndexSet, to destination: Int) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        let workoutIDs = playlists[index].workoutIDs
        guard !offsets.isEmpty,
              offsets.allSatisfy({ workoutIDs.indices.contains($0) }),
              (0...workoutIDs.count).contains(destination) else { return }

        let movingIDs = offsets.sorted().map { workoutIDs[$0] }
        var remainingIDs = workoutIDs.enumerated().compactMap { offset, id in
            offsets.contains(offset) ? nil : id
        }
        let insertionIndex = destination - offsets.filter { $0 < destination }.count
        remainingIDs.insert(contentsOf: movingIDs, at: insertionIndex)
        guard remainingIDs != workoutIDs else { return }

        var updatedPlaylists = playlists
        updatedPlaylists[index].workoutIDs = remainingIDs
        persist(favoriteIDs: favoriteIDs, playlists: updatedPlaylists)
    }

    private static func isValidWorkoutID(_ workoutID: String) -> Bool {
        !workoutID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func uniqueWorkoutIDs(_ workoutIDs: [String]) -> [String] {
        var seen: Set<String> = []
        return workoutIDs.filter { isValidWorkoutID($0) && seen.insert($0).inserted }
    }

    private func preserveUnreadableSnapshot(_ data: Data) {
        unreadableSnapshot = data
        recoveryMessage = "Your saved library could not be loaded. Your previous data has been kept."
    }

    @discardableResult
    private func persist(favoriteIDs: Set<String>, playlists: [WorkoutPlaylist]) -> Bool {
        let snapshot = Snapshot(version: 1, favoriteIDs: favoriteIDs.sorted(), playlists: playlists)
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let data = try encoder.encode(snapshot)
            if let unreadableSnapshot {
                userDefaults.set(unreadableSnapshot, forKey: Self.recoveryStorageKey)
                self.unreadableSnapshot = nil
            }
            userDefaults.set(data, forKey: Self.storageKey)
            self.favoriteIDs = favoriteIDs
            self.playlists = playlists
            recoveryMessage = nil
            return true
        } catch {
            recoveryMessage = "Your changes could not be saved. Please try again."
            return false
        }
    }
}
