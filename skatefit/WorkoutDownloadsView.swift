import SwiftUI

struct WorkoutDownloadsView: View {
    @EnvironmentObject private var contentManager: ContentManager
    @ObservedObject private var downloads = WorkoutDownloads.shared
    @State private var confirmsRemoval = false

    private var workouts: [WorkoutContainer] {
        let active = downloads.activeWorkouts
        let ids = Set(active.map(\.libraryID))
        return active + contentManager.workoutContainers.filter { !ids.contains($0.libraryID) }
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Saved videos", value: "\(downloads.savedVideoCount)")
                LabeledContent("Video storage", value: ByteCountFormatter.string(fromByteCount: downloads.savedBytes, countStyle: .file))
                Text("Shared videos are counted once. Download progress continues as you browse the app. Downloads may pause when the app closes; reopen and resume any unfinished workout.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Remove Downloaded Videos", role: .destructive) { confirmsRemoval = true }
                    .disabled(downloads.isBusy)
                    .accessibilityIdentifier("remove-downloaded-videos")
                if let error = downloads.error { Text(error).foregroundStyle(.red) }
            } header: { Text("Offline Storage") }

            Section {
                ForEach(workouts) { workout in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(workout.name).font(.headline)
                        if !contentManager.workoutContainers.contains(where: { $0.libraryID == workout.libraryID }) {
                            Text("This download started from an earlier catalog.").font(.caption).foregroundStyle(.secondary)
                        }
                        WorkoutDownloadControls(workout: workout)
                    }
                    .padding(.vertical, 5)
                }
            } header: { Text("Workouts") } footer: {
                Text("Instructions, favorites, playlists, and workout history stay on this device when downloaded videos are removed.")
            }
        }
        .navigationTitle("Downloads")
        .task { downloads.refresh() }
        .refreshable { downloads.refresh() }
        .confirmationDialog("Remove downloaded videos?", isPresented: $confirmsRemoval, titleVisibility: .visible) {
            Button("Remove Videos", role: .destructive) { downloads.clearDownloadedVideos() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Videos will need to be downloaded again for offline playback. Instructions, favorites, playlists, and workout history will stay saved.")
        }
    }
}

struct WorkoutDownloadControls: View {
    let workout: WorkoutContainer
    @ObservedObject private var downloads = WorkoutDownloads.shared
    var body: some View {
        let status = downloads.status(for: workout)
        VStack(alignment: .leading, spacing: 8) {
            if status.total > 0 {
                Label(status.isReady ? "Ready Offline" : "\(status.saved) of \(status.total) videos saved",
                      systemImage: status.isReady ? "checkmark.circle" : "arrow.down.circle")
                    .font(.subheadline)
                if status.isActive {
                    ProgressView(value: Double(status.saved), total: Double(status.total))
                        .accessibilityLabel("\(workout.name) video download")
                    Text(status.phase == .queued ? "Queued" : status.phase == .stopping ? "Stopping after the current video…" : "Downloading videos…")
                        .font(.caption).foregroundStyle(.secondary)
                    Button(status.phase == .queued ? "Remove from Queue" : "Stop After This Video") {
                        downloads.stop(workout.libraryID)
                    }
                    .disabled(status.phase == .stopping)
                } else if !status.isReady {
                    Button {
                        downloads.download(workout)
                    } label: {
                        Label(status.saved > 0 ? "Resume Download" : "Download Workout Videos", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.bordered)
                    if status.phase == .stopped {
                        Text("Stopped. Completed videos are saved.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let error = status.error { Text(error).font(.caption).foregroundStyle(.red) }
            } else {
                Text("No exercise videos listed.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
    }
}
