#if DEBUG
import Foundation

enum WorkoutLibraryUITestSupport {
    static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains("-UITestWorkoutLibrary")
    }

    static var userDefaults: UserDefaults {
        guard isEnabled else { return .standard }
        let suite = "com.skatefit.ui-tests." + (ProcessInfo.processInfo.environment["UITEST_LIBRARY_SUITE"] ?? "workout-library")
        guard let defaults = UserDefaults(suiteName: suite) else {
            preconditionFailure("Unable to create isolated UI test preferences")
        }
        if ProcessInfo.processInfo.arguments.contains("-ResetWorkoutLibrary") {
            defaults.removePersistentDomain(forName: suite)
        }
        return defaults
    }

    static var workouts: [WorkoutContainer] {
        [
            workout(id: "ui-pop-power", name: "Pop Power", bodyParts: ["legs"], goals: ["higher_pop"]),
            workout(id: "ui-core-stability", name: "Core & Stability", bodyParts: ["core"], goals: ["manuals"]),
            workout(id: "ui-recovery", name: "Recovery", bodyParts: ["ankles", "hips"], goals: ["injury_prevention"])
        ]
    }

    private static func workout(id: String, name: String, bodyParts: [String], goals: [String]) -> WorkoutContainer {
        WorkoutContainer(
            name: name,
            icon: "figure.skating",
            color: "teal",
            exercises: [
                WorkoutExercise(
                    section: "Main",
                    move: "\(name) Exercise",
                    description: "Offline exercise for testing workout browsing.",
                    detailedDescription: nil,
                    jsonFile: "\(id).json",
                    videoFile: nil,
                    beginner: "5 reps",
                    intermediate: "8 reps",
                    advanced: "12 reps"
                )
            ],
            contentID: id,
            bodyParts: bodyParts,
            trainingGoals: goals
        )
    }
}
#endif
