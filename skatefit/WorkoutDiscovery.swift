import Foundation

enum WorkoutBodyPart: String, CaseIterable, Hashable, Identifiable {
    case core
    case legs
    case glutes
    case ankles
    case hips
    case fullBody = "full_body"
    case upperBody = "upper_body"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .core: return "Core / Abs"
        case .legs: return "Legs"
        case .glutes: return "Glutes"
        case .ankles: return "Ankles"
        case .hips: return "Hips"
        case .fullBody: return "Full Body"
        case .upperBody: return "Upper Body"
        }
    }

    static func fromMetadata(_ value: String) -> Self? {
        switch WorkoutMetadata.normalizedTag(value) {
        case "core", "abs", "coreabs", "abdominals", "obliques", "lowerback": return .core
        case "legs", "leg", "quads", "quadriceps", "hamstrings", "calves", "calf",
             "shins", "shinmuscles", "lowerlegmuscles", "innerthighs", "thighs",
             "singlelegstabilitymuscles": return .legs
        case "glutes", "gluteals": return .glutes
        case "ankles", "ankle", "anklestabilizers", "footmuscles", "feet", "achillestendon": return .ankles
        case "hips", "hip", "hipflexors", "hipabductors", "hipadductors", "hiprotators",
             "hipstabilizers", "outerhipmuscles", "deephiprotators": return .hips
        case "fullbody": return .fullBody
        case "upperbody", "arms", "biceps", "triceps", "shoulders", "chest", "lats",
             "upperback", "forearms": return .upperBody
        default: return nil
        }
    }
}

enum WorkoutTrainingGoal: String, CaseIterable, Hashable, Identifiable {
    case higherPop = "higher_pop"
    case manuals
    case rotation360 = "360s"
    case transitionSkating = "transition_skating"
    case landingStability = "landing_stability"
    case pushPower = "push_power"
    case boardControl = "board_control"
    case injuryPrevention = "injury_prevention"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .higherPop: return "Higher Pop"
        case .manuals: return "Manuals"
        case .rotation360: return "360s"
        case .transitionSkating: return "Transition Skating"
        case .landingStability: return "Landing Stability"
        case .pushPower: return "Push Power"
        case .boardControl: return "Board Control"
        case .injuryPrevention: return "Movement Preparation"
        }
    }

    static func fromMetadata(_ value: String) -> Self? {
        switch WorkoutMetadata.normalizedTag(value) {
        case "higherpop", "pop", "ollies": return .higherPop
        case "manuals", "manual": return .manuals
        case "360s", "360", "rotation360", "rotations": return .rotation360
        case "transitionskating", "transitions", "transition": return .transitionSkating
        case "landingstability", "landings": return .landingStability
        case "pushpower", "pushing": return .pushPower
        case "boardcontrol": return .boardControl
        case "injuryprevention": return .injuryPrevention
        default: return nil
        }
    }
}

enum WorkoutSortOrder: String, CaseIterable, Identifiable {
    case catalog = "Catalog Order"
    case name = "Name"
    case fewestExercises = "Fewest Exercises"
    case mostExercises = "Most Exercises"
    var id: String { rawValue }

    func apply(to workouts: [WorkoutContainer]) -> [WorkoutContainer] {
        switch self {
        case .catalog: return workouts
        case .name: return workouts.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .fewestExercises: return workouts.enumerated().sorted {
            $0.element.exercises.count == $1.element.exercises.count ? $0.offset < $1.offset : $0.element.exercises.count < $1.element.exercises.count
        }.map(\.element)
        case .mostExercises: return workouts.enumerated().sorted {
            $0.element.exercises.count == $1.element.exercises.count ? $0.offset < $1.offset : $0.element.exercises.count > $1.element.exercises.count
        }.map(\.element)
        }
    }
}

struct WorkoutFilter: Equatable {
    var query = ""
    var bodyParts: Set<WorkoutBodyPart> = []
    var trainingGoals: Set<WorkoutTrainingGoal> = []
    var availableEquipment: Set<String> = []
    var bodyweightOnly = false
    var sortOrder: WorkoutSortOrder = .catalog

    var hasActiveFilters: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !bodyParts.isEmpty
            || !trainingGoals.isEmpty || !availableEquipment.isEmpty || bodyweightOnly
    }

    func matches(_ workout: WorkoutContainer) -> Bool {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchesSearch = search.isEmpty
            || workout.name.localizedStandardContains(search)
            || (workout.description?.localizedStandardContains(search) ?? false)
            || workout.exercises.contains {
                $0.move.localizedStandardContains(search) || $0.description.localizedStandardContains(search)
                || ($0.skateboardingBenefit?.localizedStandardContains(search) ?? false)
            }
        let matchesBodyParts = bodyParts.isEmpty || !bodyParts.isDisjoint(with: workout.resolvedBodyParts)
        let matchesGoals = trainingGoals.isEmpty || !trainingGoals.isDisjoint(with: workout.resolvedTrainingGoals)
        let matchesEquipment: Bool
        if bodyweightOnly {
            matchesEquipment = workout.equipmentKnown && workout.requiredEquipment.isEmpty
        } else if !availableEquipment.isEmpty {
            matchesEquipment = workout.equipmentKnown && Set(workout.requiredEquipment).isSubset(of: availableEquipment)
        } else { matchesEquipment = true }
        return matchesSearch && matchesBodyParts && matchesGoals && matchesEquipment
    }
}

extension WorkoutExercise {
    var requiredEquipment: [String] {
        (equipment ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && !["none", "bodyweight", "no equipment"].contains($0) }
    }
    var equipmentKnown: Bool { !(equipment ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

extension WorkoutContainer {
    var requiredEquipment: [String] { Set(exercises.flatMap(\.requiredEquipment)).sorted() }
    var equipmentKnown: Bool { !exercises.isEmpty && exercises.allSatisfy(\.equipmentKnown) }

    var resolvedBodyParts: Set<WorkoutBodyPart> {
        if let bodyParts {
            return Set(bodyParts.compactMap(WorkoutBodyPart.fromMetadata))
        }

        let focusedExercises = discoveryExercises
        let hasMuscleMetadata = focusedExercises.contains { $0.bodyParts != nil || $0.targetMuscles != nil }
        guard hasMuscleMetadata else {
            return WorkoutMetadata.legacyTags(for: name)?.bodyParts ?? []
        }

        var resolved = Set(focusedExercises.flatMap { exercise in
            (exercise.bodyParts ?? exercise.targetMuscles ?? []).compactMap(WorkoutBodyPart.fromMetadata)
        })
        if WorkoutMetadata.legacyTags(for: name)?.bodyParts.contains(.fullBody) == true {
            resolved.insert(.fullBody)
        }
        return resolved
    }

    var resolvedTrainingGoals: Set<WorkoutTrainingGoal> {
        if let trainingGoals {
            return Set(trainingGoals.compactMap(WorkoutTrainingGoal.fromMetadata))
        }

        let focusedExercises = discoveryExercises
        if focusedExercises.contains(where: { $0.trainingGoals != nil }) {
            return Set(focusedExercises.flatMap { exercise in
                (exercise.trainingGoals ?? []).compactMap(WorkoutTrainingGoal.fromMetadata)
            })
        }
        return WorkoutMetadata.legacyTags(for: name)?.trainingGoals ?? []
    }

    private var discoveryExercises: [WorkoutExercise] {
        let mainExercises = exercises.filter { WorkoutMetadata.normalizedTag($0.section) == "main" }
        return mainExercises.isEmpty ? exercises : mainExercises
    }
}

private enum WorkoutMetadata {
    struct Tags {
        let bodyParts: Set<WorkoutBodyPart>
        let trainingGoals: Set<WorkoutTrainingGoal>
    }

    static func normalizedTag(_ value: String) -> String {
        value.lowercased().unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    static func legacyTags(for name: String) -> Tags? {
        switch normalizedTag(name) {
        case "fullbodyworkout":
            return Tags(
                bodyParts: [.fullBody, .core, .legs, .glutes, .hips],
                trainingGoals: [.higherPop, .landingStability, .boardControl]
            )
        case "poppower":
            return Tags(
                bodyParts: [.core, .legs, .glutes, .ankles, .hips, .upperBody],
                trainingGoals: [.higherPop, .landingStability, .pushPower]
            )
        case "mobilityactivation":
            return Tags(
                bodyParts: [.core, .legs, .glutes, .ankles, .hips],
                trainingGoals: [.rotation360, .transitionSkating, .injuryPrevention]
            )
        case "strength":
            return Tags(
                bodyParts: [.core, .legs, .glutes, .hips, .upperBody],
                trainingGoals: [.higherPop, .transitionSkating, .landingStability, .pushPower]
            )
        case "corestability":
            return Tags(
                bodyParts: [.core, .glutes, .hips, .upperBody],
                trainingGoals: [.manuals, .landingStability, .boardControl]
            )
        case "preskatewarmup":
            return Tags(
                bodyParts: [.core, .legs, .glutes, .ankles, .hips],
                trainingGoals: [.transitionSkating, .landingStability, .boardControl, .injuryPrevention]
            )
        case "postskatecooldown":
            return Tags(
                bodyParts: [.core, .legs, .glutes, .ankles, .hips],
                trainingGoals: [.injuryPrevention]
            )
        default:
            return nil
        }
    }
}
