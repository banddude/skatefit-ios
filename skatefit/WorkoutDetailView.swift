import SwiftUI

struct WorkoutDetailView: View {
    let workoutName: String
    let exercises: [WorkoutExercise]
    let workout: WorkoutContainer?
    // Difficulty is intentionally seeded once for this presented detail screen.
    @State private var difficulty: WorkoutDifficulty

    init(workoutName: String, difficulty: WorkoutDifficulty, exercises: [WorkoutExercise], workout: WorkoutContainer? = nil) {
        self.workoutName = workoutName
        self.exercises = exercises
        self.workout = workout
        _difficulty = State(initialValue: difficulty)
    }

    private var resolvedWorkout: WorkoutContainer {
        workout ?? WorkoutContainer(name: workoutName, exercises: exercises)
    }

    private struct WorkoutPresentation: Identifiable {
        let id = UUID()
        let exerciseIndex: Int
        var recordSession = false
    }

    @State private var workoutPresentation: WorkoutPresentation?

    private var exercisesBySection: [String: [WorkoutExercise]] {
        Dictionary(grouping: exercises, by: { $0.section })
    }

    private var sections: [String] {
        let standard = ["Warm-up", "Main", "Cool-down"].filter { exercisesBySection[$0] != nil }
        var seen = Set(standard)
        return standard + exercises.map(\.section).filter { seen.insert($0).inserted }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerCard
                preparationCard

                VStack(alignment: .leading, spacing: 8) {
                    WorkoutDownloadControls(workout: resolvedWorkout)
                    NavigationLink { WorkoutDownloadsView() } label: {
                        Label("Manage Downloads and Storage", systemImage: "folder")
                    }
                    Text("Instructions are available offline. Video downloads use data and device storage.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding(.horizontal)

                ForEach(sections, id: \.self) { section in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            WorkoutSectionBadge(section: section)

                            Spacer()

                            Text("\(exercisesBySection[section]?.count ?? 0) exercises")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.horizontal)

                        VStack(spacing: 8) {
                            ForEach(exercisesBySection[section] ?? []) { exercise in
                                Button {
                                    if let exerciseIndex = exercises.firstIndex(where: {
                                        $0.id == exercise.id
                                    }) {
                                        workoutPresentation = WorkoutPresentation(exerciseIndex: exerciseIndex)
                                    }
                                } label: {
                                    WorkoutExerciseRow(
                                        exercise: exercise,
                                        difficulty: difficulty,
                                        section: section
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Opens this exercise in the workout player")
                            }
                        }
                        .padding(.horizontal)
                    }
                    .padding(.vertical, 8)
                }
            }
            .padding(.vertical)
        }
        .navigationBarTitleDisplayMode(.inline)
        .background(Color(.systemGroupedBackground))
        .fullScreenCover(item: $workoutPresentation) { presentation in
            WorkoutPlayerView(
                workoutName: workoutName,
                difficulty: difficulty,
                exercises: exercises,
                startingIndex: presentation.exerciseIndex,
                workoutID: resolvedWorkout.libraryID,
                recordSession: presentation.recordSession
            )
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                HStack(spacing: 12) {
                    WorkoutIdentityIcon(
                        systemName: workoutIcon,
                        color: workoutIdentityColor
                    )

                    VStack(alignment: .leading, spacing: 7) {
                        Text(workoutName)
                            .font(.title2)
                            .fontWeight(.bold)

                        HStack(spacing: 8) {
                            DifficultyBadge(difficulty: difficulty)

                            Label("\(exercises.count) exercises", systemImage: "list.bullet")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Spacer()


            }

            Picker("Difficulty", selection: $difficulty) {
                ForEach(WorkoutDifficulty.allCases, id: \.self) { option in
                    Text(option.displayName).tag(option)
                }
            }
            .pickerStyle(.segmented)

            Button {
                workoutPresentation = WorkoutPresentation(exerciseIndex: 0, recordSession: true)
            } label: {
                Label("Start Workout", systemImage: "play.fill")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.borderedProminent)
            .disabled(exercises.isEmpty)
            .accessibilityIdentifier("start-workout")
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(workoutIdentityColor.opacity(0.28), lineWidth: 1)
        )
        .padding(.horizontal)
    }

    private var preparationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let description = workout?.description { Text(description).font(.body) }
            if resolvedWorkout.equipmentKnown {
                Label(resolvedWorkout.requiredEquipment.isEmpty ? "No equipment required" : resolvedWorkout.requiredEquipment.joined(separator: ", "), systemImage: "dumbbell")
                    .font(.subheadline)
            }
            ForEach(workout?.guidance ?? [], id: \.self) { note in
                Label(note, systemImage: "info.circle").font(.subheadline)
            }
            ForEach(workout?.safetyNotes ?? [], id: \.self) { note in
                Label(note, systemImage: "exclamationmark.triangle").font(.subheadline)
            }
            Text("Choose a manageable level and allow time for rests. Session history records the time you confirm, not video length or a fixed workout estimate.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.horizontal)
    }

    private var workoutIcon: String {
        if let workout { return workout.workoutIcon }
        switch workoutName {
        case "Full Body Workout": return "figure.strengthtraining.traditional"
        case "Mobility & Activation": return "figure.flexibility"
        case "Strength": return "dumbbell.fill"
        case "Core & Stability": return "figure.core.training"
        default: return "figure.run"
        }
    }

    private var workoutIdentityColor: Color {
        if let workout { return workout.workoutColor }
        switch workoutName {
        case "Full Body Workout": return .cyan
        case "Mobility & Activation": return .orange
        case "Strength": return .pink
        case "Core & Stability": return .teal
        default: return .gray
        }
    }
}

struct WorkoutExerciseRow: View {
    let exercise: WorkoutExercise
    let difficulty: WorkoutDifficulty
    let section: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "play.circle.fill")
                    .font(.title3)
                    .foregroundColor(.accentColor)
                    .accessibilityHidden(true)

                Text(exercise.move)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)
            }

            HStack(alignment: .top, spacing: 8) {
                DifficultyBadge(difficulty: difficulty)

                Text(exercise.instructions(for: difficulty))
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text(exercise.description)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(3)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.secondary.opacity(0.14), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(exercise.move), \(section), \(difficulty.displayName), \(exercise.instructions(for: difficulty))"
        )
    }
}

#Preview {
    NavigationView {
        WorkoutDetailView(
            workoutName: "Full Body Workout",
            difficulty: .intermediate,
            exercises: []
        )
    }
}
