import Foundation
import Testing
@testable import skatefit

@MainActor
struct WorkoutLibraryTests {
    @Test func favoritesPersistAcrossNewStoreInstancesAndCanBeRemoved() throws {
        let preferences = try LibraryTestPreferences()
        let library = WorkoutLibrary(userDefaults: preferences.defaults)

        library.toggleFavorite("workout:strength")
        library.toggleFavorite("workout:core")

        let restored = WorkoutLibrary(userDefaults: preferences.defaults)
        #expect(restored.favoriteIDs == ["workout:strength", "workout:core"])
        #expect(restored.isFavorite("workout:strength"))

        restored.toggleFavorite("workout:strength")
        let reopened = WorkoutLibrary(userDefaults: preferences.defaults)
        #expect(!reopened.isFavorite("workout:strength"))
        #expect(reopened.isFavorite("workout:core"))
    }

    @Test func playlistsKeepTheirIdentityNameAndOrderAfterRelaunch() throws {
        let preferences = try LibraryTestPreferences()
        let library = WorkoutLibrary(userDefaults: preferences.defaults)
        let playlist = try #require(library.createPlaylist(
            name: "  Morning Routine\n",
            workoutIDs: ["mobility", "strength", "core"]
        ))

        #expect(playlist.name == "Morning Routine")
        library.renamePlaylist(id: playlist.id, name: "  Before Skating  ")

        let restored = WorkoutLibrary(userDefaults: preferences.defaults)
        #expect(restored.playlists.count == 1)
        #expect(restored.playlists.first?.id == playlist.id)
        #expect(restored.playlists.first?.name == "Before Skating")
        #expect(restored.playlists.first?.workoutIDs == ["mobility", "strength", "core"])
    }

    @Test func addingWorkoutsPreventsDuplicatesWithoutChangingExistingOrder() throws {
        let preferences = try LibraryTestPreferences()
        let library = WorkoutLibrary(userDefaults: preferences.defaults)
        let playlist = try #require(library.createPlaylist(
            name: "Favorites",
            workoutIDs: ["strength", "core", "strength", "", "  "]
        ))

        library.addWorkout("core", to: playlist.id)
        library.addWorkout("mobility", to: playlist.id)
        library.addWorkout("\n", to: playlist.id)

        #expect(library.playlists.first?.workoutIDs == ["strength", "core", "mobility"])
        #expect(WorkoutLibrary(userDefaults: preferences.defaults).playlists.first?.workoutIDs == ["strength", "core", "mobility"])
    }

    @Test func blankNamesAndWorkoutIDsDoNotCreateSavedData() throws {
        let preferences = try LibraryTestPreferences()
        let library = WorkoutLibrary(userDefaults: preferences.defaults)

        #expect(library.createPlaylist(name: " \n\t ") == nil)
        library.toggleFavorite(" \n ")
        #expect(library.playlists.isEmpty)
        #expect(library.favoriteIDs.isEmpty)
        #expect(preferences.defaults.object(forKey: WorkoutLibrary.storageKey) == nil)

        let playlist = try #require(library.createPlaylist(name: "Keep this name"))
        library.renamePlaylist(id: playlist.id, name: " \n ")
        #expect(library.playlists.first?.name == "Keep this name")
    }

    @Test func movingDownUsesSwiftUIInsertionOffsetsAndPersists() throws {
        let preferences = try LibraryTestPreferences()
        let library = WorkoutLibrary(userDefaults: preferences.defaults)
        let playlist = try #require(library.createPlaylist(name: "Session", workoutIDs: ["a", "b", "c", "d"]))

        library.moveWorkouts(in: playlist.id, from: IndexSet(integer: 0), to: 4)

        #expect(library.playlists.first?.workoutIDs == ["b", "c", "d", "a"])
        #expect(WorkoutLibrary(userDefaults: preferences.defaults).playlists.first?.workoutIDs == ["b", "c", "d", "a"])
    }

    @Test func movingMultipleWorkoutsUpKeepsTheirRelativeOrder() throws {
        let preferences = try LibraryTestPreferences()
        let library = WorkoutLibrary(userDefaults: preferences.defaults)
        let playlist = try #require(library.createPlaylist(name: "Session", workoutIDs: ["a", "b", "c", "d", "e"]))

        library.moveWorkouts(in: playlist.id, from: IndexSet([2, 4]), to: 0)

        #expect(library.playlists.first?.workoutIDs == ["c", "e", "a", "b", "d"])
    }

    @Test func invalidMoveOffsetsLeaveThePlaylistUntouched() throws {
        let preferences = try LibraryTestPreferences()
        let library = WorkoutLibrary(userDefaults: preferences.defaults)
        let playlist = try #require(library.createPlaylist(name: "Session", workoutIDs: ["a", "b", "c"]))

        library.moveWorkouts(in: playlist.id, from: IndexSet(integer: 8), to: 0)
        library.moveWorkouts(in: playlist.id, from: IndexSet(integer: 0), to: -1)
        library.moveWorkouts(in: playlist.id, from: IndexSet(integer: 0), to: 4)
        library.moveWorkouts(in: playlist.id, from: IndexSet(), to: 0)
        library.moveWorkouts(in: UUID(), from: IndexSet(integer: 0), to: 2)

        #expect(library.playlists.first?.workoutIDs == ["a", "b", "c"])
    }

    @Test func removingWorkoutsAndDeletingPlaylistsDoNotRemoveFavoritesOrOtherPlaylists() throws {
        let preferences = try LibraryTestPreferences()
        let library = WorkoutLibrary(userDefaults: preferences.defaults)
        let first = try #require(library.createPlaylist(name: "First", workoutIDs: ["a", "b"]))
        let second = try #require(library.createPlaylist(name: "Second", workoutIDs: ["a"]))
        library.toggleFavorite("a")

        library.removeWorkout("a", from: first.id)
        #expect(library.playlists.first?.workoutIDs == ["b"])
        #expect(library.isFavorite("a"))

        library.deletePlaylist(id: first.id)
        let restored = WorkoutLibrary(userDefaults: preferences.defaults)
        #expect(restored.playlists == [second])
        #expect(restored.isFavorite("a"))
    }

    @Test func savedIDsDoNotDependOnTheCurrentCatalogBeingAvailable() throws {
        let preferences = try LibraryTestPreferences()
        let library = WorkoutLibrary(userDefaults: preferences.defaults)
        library.toggleFavorite("temporarily-unavailable-workout")
        let playlist = try #require(library.createPlaylist(
            name: "Offline Routine",
            workoutIDs: ["temporarily-unavailable-workout", "another-workout"]
        ))

        let restored = WorkoutLibrary(userDefaults: preferences.defaults)
        #expect(restored.isFavorite("temporarily-unavailable-workout"))
        #expect(restored.playlists == [playlist])
    }

    @Test func corruptSavedDataIsNotOverwrittenDuringInitialization() throws {
        let preferences = try LibraryTestPreferences()
        let corruptData = Data("not valid JSON".utf8)
        preferences.defaults.set(corruptData, forKey: WorkoutLibrary.storageKey)

        let library = WorkoutLibrary(userDefaults: preferences.defaults)

        #expect(library.favoriteIDs.isEmpty)
        #expect(library.playlists.isEmpty)
        #expect(library.recoveryMessage != nil)
        #expect(preferences.defaults.data(forKey: WorkoutLibrary.storageKey) == corruptData)

        library.toggleFavorite("new-favorite")
        #expect(preferences.defaults.data(forKey: WorkoutLibrary.recoveryStorageKey) == corruptData)
        #expect(WorkoutLibrary(userDefaults: preferences.defaults).isFavorite("new-favorite"))
    }

    @Test func futureSchemaVersionIsPreservedInsteadOfSilentlyReset() throws {
        let preferences = try LibraryTestPreferences()
        let futureData = Data(#"{"version":2,"favoriteIDs":["saved"],"playlists":[]}"#.utf8)
        preferences.defaults.set(futureData, forKey: WorkoutLibrary.storageKey)

        let library = WorkoutLibrary(userDefaults: preferences.defaults)

        #expect(library.recoveryMessage != nil)
        #expect(preferences.defaults.data(forKey: WorkoutLibrary.storageKey) == futureData)
    }

    @Test func persistenceStoresFavoriteIDsInDeterministicOrder() throws {
        let preferences = try LibraryTestPreferences()
        let library = WorkoutLibrary(userDefaults: preferences.defaults)
        library.toggleFavorite("z-last")
        library.toggleFavorite("a-first")

        let data = try #require(preferences.defaults.data(forKey: WorkoutLibrary.storageKey))
        let snapshot = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(snapshot["favoriteIDs"] as? [String] == ["a-first", "z-last"])
    }
}

private final class LibraryTestPreferences {
    let defaults: UserDefaults
    private let suiteName: String

    init() throws {
        suiteName = "WorkoutLibraryTests.\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: suiteName))
    }

    deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }
}
