import SwiftUI

struct WorkoutFiltersView: View {
    @Binding var filters: WorkoutFilter
    @EnvironmentObject private var contentManager: ContentManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Sort") {
                    Picker("Order", selection: $filters.sortOrder) {
                        ForEach(WorkoutSortOrder.allCases) { order in Text(order.rawValue).tag(order) }
                    }
                }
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
                Section {
                    Toggle("Bodyweight only", isOn: $filters.bodyweightOnly)
                    ForEach(Set(contentManager.workoutContainers.flatMap(\.requiredEquipment)).sorted(), id: \.self) { equipment in
                        selectionRow(equipment.capitalized, selected: filters.availableEquipment.contains(equipment), identifier: "equipment-\(equipment)") {
                            if !filters.availableEquipment.insert(equipment).inserted { filters.availableEquipment.remove(equipment) }
                        }.disabled(filters.bodyweightOnly)
                    }
                } header: { Text("Available Equipment") } footer: {
                    Text("Select the equipment you have. Workouts requiring other equipment are hidden. Missing equipment information is not treated as bodyweight only.")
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
