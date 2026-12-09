import SwiftUI

struct WorkoutPlaylistsView: View {
    @EnvironmentObject private var library: WorkoutLibrary
    @State private var nameRequest: PlaylistNameRequest?
    @State private var playlistToDelete: WorkoutPlaylist?
    @State private var showsDeleteConfirmation = false

    var body: some View {
        List {
            if let message = library.recoveryMessage {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }

            if library.playlists.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Your routines, in your order", systemImage: "list.bullet.rectangle")
                            .font(.headline)
                        Text("Create a playlist for a quick morning session, recovery, or your next skating goal.")
                            .foregroundStyle(.secondary)
                        Button("Create Playlist") {
                            nameRequest = PlaylistNameRequest()
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("create-first-playlist")
                    }
                    .padding(.vertical, 8)
                }
            } else {
                Section {
                    ForEach(library.playlists) { playlist in
                        NavigationLink {
                            WorkoutPlaylistDetailView(playlistID: playlist.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(playlist.name)
                                    .font(.headline)
                                Text(workoutCount(playlist.workoutIDs.count))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                        .accessibilityIdentifier("playlist-\(playlist.id.uuidString)")
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                confirmDeletion(of: playlist)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            Button {
                                nameRequest = PlaylistNameRequest(playlist: playlist)
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                        }
                        .contextMenu {
                            Button {
                                nameRequest = PlaylistNameRequest(playlist: playlist)
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                confirmDeletion(of: playlist)
                            } label: {
                                Label("Delete Playlist", systemImage: "trash")
                            }
                        }
                    }
                } footer: {
                    Text("Playlists are saved on this device. Add workouts from their cards or from inside a playlist.")
                }
            }
        }
        .navigationTitle("Playlists")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    nameRequest = PlaylistNameRequest()
                } label: {
                    Label("Create Playlist", systemImage: "plus")
                }
                .accessibilityIdentifier("create-playlist")
            }
        }
        .sheet(item: $nameRequest) { request in
            PlaylistNameEditor(
                title: request.playlistID == nil ? "Create Playlist" : "Rename Playlist",
                initialName: request.initialName,
                saveTitle: request.playlistID == nil ? "Create" : "Save"
            ) { name in
                if let id = request.playlistID {
                    library.renamePlaylist(id: id, name: name)
                    return library.playlists.first(where: { $0.id == id })?.name == name
                }
                return library.createPlaylist(name: name) != nil
            }
        }
        .alert("Delete Playlist?", isPresented: $showsDeleteConfirmation, presenting: playlistToDelete) { playlist in
            Button("Delete", role: .destructive) {
                library.deletePlaylist(id: playlist.id)
            }
            Button("Cancel", role: .cancel) { }
        } message: { playlist in
            Text("Delete “\(playlist.name)”? Your workouts and favorites will remain available.")
        }
    }

    private func confirmDeletion(of playlist: WorkoutPlaylist) {
        playlistToDelete = playlist
        showsDeleteConfirmation = true
    }

    private func workoutCount(_ count: Int) -> String {
        count == 1 ? "1 workout" : "\(count) workouts"
    }
}

struct AddWorkoutToPlaylistView: View {
    let workout: WorkoutContainer

    @EnvironmentObject private var library: WorkoutLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var newPlaylistName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(workout.name)
                        .font(.headline)
                }

                if !library.playlists.isEmpty {
                    Section("Choose a Playlist") {
                        ForEach(library.playlists) { playlist in
                            let isIncluded = playlist.workoutIDs.contains(workout.libraryID)
                            Button {
                                library.addWorkout(workout.libraryID, to: playlist.id)
                                if library.playlists.first(where: { $0.id == playlist.id })?.workoutIDs.contains(workout.libraryID) == true {
                                    dismiss()
                                }
                            } label: {
                                HStack {
                                    Text(playlist.name)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if isIncluded {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                    } else {
                                        Image(systemName: "plus")
                                    }
                                }
                                .frame(minHeight: 32)
                            }
                            .disabled(isIncluded)
                            .accessibilityValue(isIncluded ? "Already added" : "Not added")
                            .accessibilityIdentifier("add-to-playlist-\(playlist.id.uuidString)")
                        }
                    }
                }

                Section("Create a New Playlist") {
                    TextField("Playlist name", text: $newPlaylistName)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .onSubmit { createAndAdd() }
                        .accessibilityIdentifier("new-playlist-name")

                    Button("Create and Add") {
                        createAndAdd()
                    }
                    .disabled(newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("create-playlist-and-add")
                }

                if let message = library.recoveryMessage {
                    Section {
                        Text(message)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Add to Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func createAndAdd() {
        guard library.createPlaylist(name: newPlaylistName, workoutIDs: [workout.libraryID]) != nil else { return }
        dismiss()
    }
}

private struct WorkoutPlaylistDetailView: View {
    let playlistID: UUID

    @EnvironmentObject private var library: WorkoutLibrary
    @EnvironmentObject private var contentManager: ContentManager
    @Environment(\.dismiss) private var dismiss
    @State private var showsWorkoutPicker = false
    @State private var showsRenameEditor = false
    @State private var showsDeleteConfirmation = false

    private var playlist: WorkoutPlaylist? {
        library.playlists.first { $0.id == playlistID }
    }

    var body: some View {
        Group {
            if let playlist {
                List {
                    if playlist.workoutIDs.isEmpty {
                        Section {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Build your routine")
                                    .font(.headline)
                                Text("Add workouts, then use Edit to arrange them in the order you want.")
                                    .foregroundStyle(.secondary)
                                Button("Add Workouts") { showsWorkoutPicker = true }
                                    .buttonStyle(.borderedProminent)
                            }
                            .padding(.vertical, 8)
                        }
                    } else {
                        Section {
                            ForEach(playlist.workoutIDs, id: \.self) { workoutID in
                                playlistRow(for: workoutID)
                            }
                            .onMove { offsets, destination in
                                library.moveWorkouts(in: playlistID, from: offsets, to: destination)
                            }
                            .onDelete { offsets in
                                let workoutIDs = offsets.compactMap { index in
                                    playlist.workoutIDs.indices.contains(index) ? playlist.workoutIDs[index] : nil
                                }
                                for workoutID in workoutIDs {
                                    library.removeWorkout(workoutID, from: playlistID)
                                }
                            }
                        } footer: {
                            Text("Choose a workout to pick its difficulty. Use Edit to drag workouts into order or remove them.")
                        }
                    }
                }
                .navigationTitle(playlist.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .navigationBarTrailing) {
                        Button { showsWorkoutPicker = true } label: {
                            Label("Add Workouts", systemImage: "plus")
                        }
                        .accessibilityIdentifier("add-playlist-workouts")

                        EditButton()
                            .accessibilityIdentifier("edit-playlist")

                        Menu {
                            Button {
                                showsRenameEditor = true
                            } label: {
                                Label("Rename Playlist", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                showsDeleteConfirmation = true
                            } label: {
                                Label("Delete Playlist", systemImage: "trash")
                            }
                        } label: {
                            Label("Playlist Actions", systemImage: "ellipsis.circle")
                        }
                        .accessibilityIdentifier("playlist-actions")
                    }
                }
            } else {
                Text("This playlist is no longer available.")
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showsWorkoutPicker) {
            PlaylistWorkoutPickerView(playlistID: playlistID)
        }
        .sheet(isPresented: $showsRenameEditor) {
            if let playlist {
                PlaylistNameEditor(title: "Rename Playlist", initialName: playlist.name, saveTitle: "Save") { name in
                    library.renamePlaylist(id: playlistID, name: name)
                    return library.playlists.first(where: { $0.id == playlistID })?.name == name
                }
            }
        }
        .alert("Delete Playlist?", isPresented: $showsDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                library.deletePlaylist(id: playlistID)
                dismiss()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Your workouts and favorites will remain available.")
        }
    }

    @ViewBuilder
    private func playlistRow(for workoutID: String) -> some View {
        if let workout = contentManager.workoutContainers.first(where: { $0.libraryID == workoutID }) {
            NavigationLink {
                ScrollView {
                    WorkoutDifficultyCard(workout: workout)
                        .padding()
                }
                .background(Color(.systemGroupedBackground))
                .navigationTitle(workout.name)
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                HStack(spacing: 12) {
                    WorkoutIdentityIcon(systemName: workout.workoutIcon, color: workout.workoutColor)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(workout.name)
                            .font(.headline)
                        Text("\(workout.exercises.count) exercises")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            .accessibilityIdentifier("playlist-entry-\(workoutID)")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Label("Workout unavailable", systemImage: "icloud.slash")
                    .font(.headline)
                Text("This saved workout is not in the current catalog. It will reappear if it becomes available. You can remove it using Edit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            .accessibilityIdentifier("unavailable-playlist-entry-\(workoutID)")
        }
    }
}

private struct PlaylistWorkoutPickerView: View {
    let playlistID: UUID

    @EnvironmentObject private var library: WorkoutLibrary
    @EnvironmentObject private var contentManager: ContentManager
    @Environment(\.dismiss) private var dismiss
    @State private var searchQuery = ""

    private var workoutIDs: [String] {
        library.playlists.first(where: { $0.id == playlistID })?.workoutIDs ?? []
    }

    private var workouts: [WorkoutContainer] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return contentManager.workoutContainers.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                if workouts.isEmpty {
                    Text(contentManager.workoutContainers.isEmpty ? "No workouts are currently available." : "No workouts match your search.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(workouts) { workout in
                        let isIncluded = workoutIDs.contains(workout.libraryID)
                        Button {
                            if isIncluded {
                                library.removeWorkout(workout.libraryID, from: playlistID)
                            } else {
                                library.addWorkout(workout.libraryID, to: playlistID)
                            }
                        } label: {
                            HStack {
                                Text(workout.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: isIncluded ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isIncluded ? Color.accentColor : Color.secondary)
                            }
                            .frame(minHeight: 36)
                        }
                        .accessibilityValue(isIncluded ? "Added" : "Not added")
                        .accessibilityIdentifier("playlist-picker-\(workout.libraryID)")
                    }
                }
            }
            .navigationTitle("Add Workouts")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchQuery, prompt: "Search workouts")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct PlaylistNameRequest: Identifiable {
    let id = UUID()
    var playlistID: UUID?
    var initialName: String

    init(playlist: WorkoutPlaylist? = nil) {
        playlistID = playlist?.id
        initialName = playlist?.name ?? ""
    }
}

private struct PlaylistNameEditor: View {
    let title: String
    let saveTitle: String
    let onSave: (String) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var errorMessage: String?
    @FocusState private var isNameFocused: Bool

    init(title: String, initialName: String, saveTitle: String, onSave: @escaping (String) -> Bool) {
        self.title = title
        self.saveTitle = saveTitle
        self.onSave = onSave
        _name = State(initialValue: initialName)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Playlist Name") {
                    TextField("e.g. Morning Routine", text: $name)
                        .textInputAutocapitalization(.words)
                        .focused($isNameFocused)
                        .submitLabel(.done)
                        .onSubmit { save() }
                        .accessibilityIdentifier("playlist-name-field")
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saveTitle) { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("save-playlist-name")
                }
            }
            .onAppear { isNameFocused = true }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        if onSave(trimmedName) {
            dismiss()
        } else {
            errorMessage = "The playlist could not be saved. Please try again."
        }
    }
}
