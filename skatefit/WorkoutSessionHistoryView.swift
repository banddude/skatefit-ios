import SwiftUI

@MainActor
struct WorkoutSessionHistoryView: View {
    @ObservedObject private var history: WorkoutSessionHistory
    @StateObject private var health: WorkoutHealthExporter
    @State private var exportCandidate: WorkoutSessionRecord?
    @State private var deleteCandidate: WorkoutSessionRecord?
    @State private var errorMessage: String?

    init(history: WorkoutSessionHistory? = nil) {
        let history = history ?? .shared
        self._history = ObservedObject(wrappedValue: history)
        self._health = StateObject(wrappedValue: WorkoutHealthExporter(history: history))
    }

    var body: some View {
        List {
            Section {
                Text("Saved sessions contain the time you confirmed you were active. Pauses and time outside the app are excluded. Reps, calories, and heart rate are not measured.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("History is saved locally and does not sync between iOS and Android. Apple Health export is optional for each session.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let loadError = history.loadError {
                Section {
                    Text(loadError)
                        .foregroundStyle(.red)
                    Button("Try Loading Again") { history.reload() }
                }
            }

            if history.sessions.isEmpty && history.loadError == nil {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.largeTitle)
                            .accessibilityHidden(true)
                        Text("No saved workouts yet")
                            .font(.headline)
                        Text("Choose Start Workout, then Finish and Save Workout. Previewing exercises does not create a session.")
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
                }
            }

            ForEach(history.sessions) { session in
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(session.workoutName)
                            .font(.headline)
                        Text(session.startedAt, format: .dateTime.month().day().year().hour().minute())
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("\(WorkoutDifficulty(rawValue: session.difficulty)?.displayName ?? session.difficulty) · \(WorkoutSessionRecord.durationText(seconds: session.activeSeconds)) active")
                            .font(.subheadline)
                        Text("Activity confirmed by you")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)

                    if let exportedAt = session.healthExportedAt {
                        Label("Saved to Apple Health", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text("Exported \(exportedAt.formatted(date: .abbreviated, time: .shortened)). Changes made later in Health are not tracked here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if health.exportingID == session.id {
                        ProgressView("Saving to Apple Health…")
                    } else {
                        Button {
                            exportCandidate = session
                        } label: {
                            Label("Save to Apple Health", systemImage: "heart")
                        }
                        .disabled(!health.isAvailable || health.exportingID != nil || history.loadError != nil)
                        .accessibilityIdentifier("export-health-\(session.id)")
                    }
                    if !health.isAvailable {
                        Text("Apple Health is not available on this device.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button("Delete from History", role: .destructive) { deleteCandidate = session }
                        .disabled(health.exportingID != nil || history.loadError != nil)
                }
            }
        }
        .navigationTitle("Workout History")
        .sheet(item: $exportCandidate) { session in
            WorkoutHealthConfirmationView(session: session) { activity in
                exportCandidate = nil
                Task {
                    do { try await health.export(session.id, activity: activity) }
                    catch { errorMessage = error.localizedDescription }
                }
            }
        }
        .confirmationDialog("Delete this workout from SkateFit history?", isPresented: Binding(
            get: { deleteCandidate != nil },
            set: { if !$0 { deleteCandidate = nil } }
        ), titleVisibility: .visible) {
            Button("Delete from History", role: .destructive) {
                guard let session = deleteCandidate else { return }
                do { try history.remove(session.id) }
                catch { errorMessage = error.localizedDescription }
                deleteCandidate = nil
            }
            Button("Cancel", role: .cancel) { deleteCandidate = nil }
        } message: {
            Text("This removes the local history entry. A workout you already exported remains in Apple Health and can be removed in the Health app.")
        }
        .alert("Workout Could Not Be Updated", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }
}

private struct WorkoutHealthConfirmationView: View {
    let session: WorkoutSessionRecord
    let export: (WorkoutHealthActivity) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var activity: WorkoutHealthActivity

    init(session: WorkoutSessionRecord, export: @escaping (WorkoutHealthActivity) -> Void) {
        self.session = session
        self.export = export
        _activity = State(initialValue: session.healthActivity ?? .other)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Workout") {
                    Text(session.workoutName)
                    LabeledContent("Active time", value: WorkoutSessionRecord.durationText(seconds: session.activeSeconds))
                    Picker("Activity", selection: $activity) {
                        ForEach(WorkoutHealthActivity.allCases) { type in
                            Text(type.label).tag(type)
                        }
                    }
                    .disabled(session.healthActivity != nil)
                }
                Section {
                    Text("Choose the activity you actually did. This session's timing, workout name, workout and session identifiers, difficulty, and selected activity type are saved. SkateFit does not read your Health data or add estimated calories, heart rate, distance, or reps.")
                    Text("Avoid exporting this session if a watch or another app already recorded the same activity.")
                    if session.healthActivity != nil {
                        Text("A previous export attempt chose this activity type. Retrying keeps the same session information to prevent duplicates.")
                    }
                }
                Section {
                    Button("Save to Apple Health") { export(activity) }
                        .accessibilityIdentifier("confirm-health-export")
                }
            }
            .navigationTitle("Save to Apple Health")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
