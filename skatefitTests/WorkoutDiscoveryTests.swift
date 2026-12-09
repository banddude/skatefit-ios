import Foundation
import Testing
@testable import skatefit

struct WorkoutDiscoveryTests {
    @Test func legacyCatalogDecodesAndKeepsIdentityAcrossRefreshes() throws {
        let source = Data(#"{"name":"Pop Power","exercises":[]}"#.utf8)
        let first = try JSONDecoder().decode(WorkoutContainer.self, from: source)
        let refreshed = try JSONDecoder().decode(WorkoutContainer.self, from: source)

        #expect(first.id == refreshed.id)
        #expect(first.libraryID == "name:pop power")
        #expect(first.contentID == nil)
        #expect(first.resolvedTrainingGoals.contains(.higherPop))
        #expect(first.resolvedBodyParts.contains(.legs))

        let encoded = try JSONEncoder().encode(first)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["id"] == nil)
    }

    @Test func explicitContentIdentitySurvivesRenamingAndSeparatesSameNamedWorkouts() throws {
        var first = try decode(#"{"id":"pop-one","name":"Pop Power","exercises":[]}"#)
        let second = try decode(#"{"id":"pop-two","name":"Pop Power","exercises":[]}"#)
        let originalID = first.libraryID
        first.name = "Renamed Pop Session"

        #expect(first.libraryID == originalID)
        #expect(first.libraryID == "id:pop-one")
        #expect(first.libraryID != second.libraryID)

        let roundTrip = try JSONDecoder().decode(WorkoutContainer.self, from: JSONEncoder().encode(first))
        #expect(roundTrip.libraryID == originalID)
    }

    @Test func fallbackIdentityNormalizesWhitespaceAndCaseWithoutRemovingPunctuation() {
        let first = WorkoutContainer(name: "  Core  &\nStability  ", icon: nil, color: nil, exercises: [])
        let second = WorkoutContainer(name: "core & stability", icon: nil, color: nil, exercises: [])
        let different = WorkoutContainer(name: "Core Stability", icon: nil, color: nil, exercises: [])

        #expect(first.libraryID == second.libraryID)
        #expect(first.libraryID != different.libraryID)
    }

    @Test func explicitTagsOverrideDefaultsAndUnknownFutureTagsAreIgnored() throws {
        let workout = try decode(#"{"id":"focus","name":"Pop Power","body_parts":["Core / Abs","future-muscle"],"training_goals":["manuals","future-skill"],"exercises":[]}"#)

        #expect(workout.resolvedBodyParts == [.core])
        #expect(workout.resolvedTrainingGoals == [.manuals])

        let roundTrip = try JSONDecoder().decode(WorkoutContainer.self, from: JSONEncoder().encode(workout))
        #expect(roundTrip.bodyParts == workout.bodyParts)
        #expect(roundTrip.trainingGoals == workout.trainingGoals)
    }

    @Test func explicitEmptyTagsDoNotRestoreCuratedDefaults() throws {
        let workout = try decode(#"{"name":"Pop Power","body_parts":[],"training_goals":[],"exercises":[]}"#)

        #expect(workout.resolvedBodyParts.isEmpty)
        #expect(workout.resolvedTrainingGoals.isEmpty)
    }

    @Test func existingMuscleMetadataUsesMainExercisesWithoutAddingWarmupOrCooldownTargets() {
        let workout = WorkoutContainer(
            name: "Focused Core",
            icon: nil,
            color: nil,
            exercises: [
                exercise("Ankle circles", section: "Warm-up", muscles: ["ankle stabilizers", "calves"]),
                exercise("Side plank dips", muscles: ["obliques", "core", "shoulders"]),
                exercise("Hip flexor stretch", section: "Cool-down", muscles: ["hip flexors"])
            ]
        )

        #expect(workout.resolvedBodyParts == [.core, .upperBody])
        #expect(!WorkoutFilter(bodyParts: [.ankles]).matches(workout))
        #expect(!WorkoutFilter(bodyParts: [.hips]).matches(workout))
    }

    @Test func warmupOnlyAndCooldownOnlyRoutinesStillUseTheirPublishedMuscleMetadata() {
        let warmup = WorkoutContainer(
            name: "Mobility & Activation", icon: nil, color: nil,
            exercises: [exercise("Knee hug turns", section: "Warm-up", muscles: ["hip flexors", "core"])]
        )
        let cooldown = WorkoutContainer(
            name: "Post-Skate Cool-Down", icon: nil, color: nil,
            exercises: [exercise("Calf and ankle stretch", section: "Cool-down", muscles: ["calves", "ankle stabilizers"])]
        )

        #expect(warmup.resolvedBodyParts == [.hips, .core])
        #expect(cooldown.resolvedBodyParts == [.legs, .ankles])
        #expect(warmup.resolvedTrainingGoals.contains(.rotation360))
        #expect(cooldown.resolvedTrainingGoals == [.injuryPrevention])
    }

    @Test func exerciseTagsOverrideMusclesAndPreserveUnknownValuesDuringDecoding() throws {
        let workout = try decode(#"{"name":"Future Workout","exercises":[{"section":"Main","move":"Future move","description":"","json_file":"future.json","beginner":"5","intermediate":"8","advanced":"12","target_muscles":["calves"],"body_parts":["upper_body","unknown"],"training_goals":["360s","future-goal"]}]}"#)

        #expect(workout.resolvedBodyParts == [.upperBody])
        #expect(workout.resolvedTrainingGoals == [.rotation360])
        #expect(workout.exercises.first?.bodyParts == ["upper_body", "unknown"])
        #expect(workout.exercises.first?.targetMuscles == ["calves"])
    }

    @Test func multipleSelectionsMatchAnyTagWithinAGroupAndEverySelectedGroup() {
        let workout = WorkoutContainer(
            name: "Ankle Session", icon: nil, color: nil, exercises: [],
            bodyParts: ["ankles"], trainingGoals: ["board_control"]
        )

        #expect(WorkoutFilter(bodyParts: [.core, .ankles]).matches(workout))
        #expect(WorkoutFilter(trainingGoals: [.manuals, .boardControl]).matches(workout))
        #expect(WorkoutFilter(bodyParts: [.ankles], trainingGoals: [.boardControl]).matches(workout))
        #expect(!WorkoutFilter(bodyParts: [.ankles], trainingGoals: [.higherPop]).matches(workout))
        #expect(!WorkoutFilter(bodyParts: [.core], trainingGoals: [.boardControl]).matches(workout))
    }

    @Test func searchTrimsWhitespaceAndCombinesWithTagFilters() {
        let workout = WorkoutContainer(
            name: "Pop Power", icon: nil, color: nil,
            exercises: [exercise("Jump squats", muscles: ["quadriceps", "glutes"])],
            trainingGoals: ["higher_pop"]
        )

        #expect(WorkoutFilter(query: "  POP  ").matches(workout))
        #expect(WorkoutFilter(query: "JUMP SQUATS", bodyParts: [.legs], trainingGoals: [.higherPop]).matches(workout))
        #expect(!WorkoutFilter(query: "plank", trainingGoals: [.higherPop]).matches(workout))
        #expect(!WorkoutFilter(query: "jump", bodyParts: [.ankles]).matches(workout))
        #expect(!WorkoutFilter(query: " \n ").hasActiveFilters)
        #expect(WorkoutFilter(bodyParts: [.hips]).hasActiveFilters)
    }

    @Test func unfilteredCatalogRetainsUnknownWorkoutsWithoutInventingTags() {
        let workout = WorkoutContainer(name: "New Unclassified Session", icon: nil, color: nil, exercises: [])

        #expect(WorkoutFilter().matches(workout))
        #expect(workout.resolvedBodyParts.isEmpty)
        #expect(workout.resolvedTrainingGoals.isEmpty)
        #expect(!WorkoutFilter(trainingGoals: [.higherPop]).matches(workout))
    }

    @Test func allRequestedFiltersHaveCuratedCoverageInThePublishedCatalog() {
        let names = [
            "Full Body Workout", "Pop Power", "Mobility & Activation", "Strength",
            "Core & Stability", "Pre-Skate Warm-Up", "Post-Skate Cool-Down"
        ]
        let workouts = names.map { WorkoutContainer(name: $0, icon: nil, color: nil, exercises: []) }

        #expect(Set(workouts.flatMap(\.resolvedBodyParts)) == Set(WorkoutBodyPart.allCases))
        #expect(Set(workouts.flatMap(\.resolvedTrainingGoals)) == Set(WorkoutTrainingGoal.allCases))
        #expect(workouts.filter(WorkoutFilter(trainingGoals: [.manuals]).matches).map(\.name) == ["Core & Stability"])
        #expect(workouts.filter(WorkoutFilter(trainingGoals: [.rotation360]).matches).map(\.name) == ["Mobility & Activation"])
    }

    private func decode(_ source: String) throws -> WorkoutContainer {
        try JSONDecoder().decode(WorkoutContainer.self, from: Data(source.utf8))
    }

    private func exercise(_ name: String, section: String = "Main", muscles: [String]) -> WorkoutExercise {
        WorkoutExercise(
            section: section,
            move: name,
            description: "",
            detailedDescription: nil,
            jsonFile: "fixture.json",
            videoFile: nil,
            beginner: "5 reps",
            intermediate: "8 reps",
            advanced: "12 reps",
            targetMuscles: muscles
        )
    }
}
