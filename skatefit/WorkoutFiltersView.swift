import SwiftUI

struct WorkoutFiltersView: View {
    @Binding var filters: WorkoutFilter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(WorkoutBodyPart.allCases) { bodyPart in
                        selectionRow(
                            bodyPart.displayName,
                            selected: filters.bodyParts.contains(bodyPart),
                            identifier: "body-part-\(bodyPart.rawValue)"
                        ) {
                            if !filters.bodyParts.insert(bodyPart).inserted {
                                filters.bodyParts.remove(bodyPart)
                            }
                        }
                    }
                } header: {
                    Text("Body Parts")
                } footer: {
                    Text("Show workouts that target any selected body part.")
                }

                Section {
                    ForEach(WorkoutTrainingGoal.allCases) { goal in
                        selectionRow(
                            goal.displayName,
                            selected: filters.trainingGoals.contains(goal),
                            identifier: "training-goal-\(goal.rawValue)"
                        ) {
                            if !filters.trainingGoals.insert(goal).inserted {
                                filters.trainingGoals.remove(goal)
                            }
                        }
                    }
                } header: {
                    Text("Training Goals")
                } footer: {
                    Text("Show workouts for any selected goal. If you also choose body parts, workouts must match both groups.")
                }
            }
            .navigationTitle("Filter Workouts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear All") {
                        filters = WorkoutFilter()
                    }
                    .disabled(!filters.hasActiveFilters)
                    .accessibilityIdentifier("clear-all-workout-filters")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("done-workout-filters")
                }
            }
        }
    }

    private func selectionRow(_ title: String, selected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityValue(selected ? "Selected" : "Not selected")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}
