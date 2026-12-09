import SwiftUI
import AVFoundation
import AVKit

@MainActor
final class ExercisePlaybackController: ObservableObject {
    @Published private(set) var player: AVPlayer?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    private var loadGeneration = 0
    private var statusObservation: NSKeyValueObservation?
    private var reloadRequested = false
    private var playbackAllowed = true

    init(videoURL: URL?) {
        if let videoURL { installPlayer(url: videoURL) }
    }

    func loadVideo(named filename: String, loader: ((String) async -> URL?)? = nil) async {
        guard player == nil, !isLoading else { return }
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        errorMessage = nil
        do {
            let url: URL?
            if let loader { url = await loader(filename) }
            else if reloadRequested { url = try await VideoService.shared.retryVideo(for: filename) }
            else { url = try await VideoService.shared.loadVideo(for: filename) }
            guard generation == loadGeneration else { return }
            isLoading = false
            reloadRequested = false
            guard !Task.isCancelled else { return }
            if let url { installPlayer(url: url) }
            else { errorMessage = "The video could not be loaded. The exercise instructions are still available." }
        } catch {
            guard generation == loadGeneration else { return }
            isLoading = false
            guard !Task.isCancelled else { return }
            errorMessage = "The video could not be loaded. \(error.localizedDescription) The exercise instructions are still available."
        }
    }

    func stopLoading() {
        loadGeneration += 1
        isLoading = false
        playbackAllowed = false
        player?.pause()
    }

    func allowPlayback() { playbackAllowed = true }

    func retry() {
        stopLoading()
        player = nil
        statusObservation = nil
        errorMessage = nil
        reloadRequested = true
    }

    private func installPlayer(url: URL) {
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor [weak self] in
                guard self?.player?.currentItem === item else { return }
                self?.player?.pause()
                self?.errorMessage = "This video could not be played. You can retry or continue with the instructions."
            }
        }
    }

    func restart(completion: @escaping (Bool) -> Void = { _ in }) {
        guard let player else { completion(false); return }

        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor in
                if finished, self?.playbackAllowed == true, self?.player === player { player.play() }
                completion(finished)
            }
        }
    }
}

@MainActor
struct WorkoutPlayerView: View {
    let workoutName: String
    let difficulty: WorkoutDifficulty
    let exercises: [WorkoutExercise]
    let startingIndex: Int
    var videoURLOverride: URL? = nil
    let recordSession: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var currentExerciseIndex: Int
    @State private var showExerciseDetails = false
    @State private var showFinishConfirmation = false
    @State private var showDiscardConfirmation = false
    @State private var saveError: String?
    @StateObject private var session: WorkoutSessionRecorder

    init(workoutName: String, difficulty: WorkoutDifficulty, exercises: [WorkoutExercise], startingIndex: Int, videoURLOverride: URL? = nil, workoutID: String? = nil, recordSession: Bool = false) {
        self.workoutName = workoutName
        self.difficulty = difficulty
        self.exercises = exercises
        self.startingIndex = startingIndex
        self.videoURLOverride = videoURLOverride
        self.recordSession = recordSession
        self.currentExerciseIndex = max(0, min(startingIndex, exercises.count - 1))
        let fallbackID = "name:" + workoutName.precomposedStringWithCanonicalMapping
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            .lowercased(with: Locale(identifier: "en_US_POSIX"))
        self._session = StateObject(wrappedValue: WorkoutSessionRecorder(
            workoutID: workoutID ?? fallbackID,
            workoutName: workoutName,
            difficulty: difficulty
        ))
    }

    var body: some View {
        ZStack {
            TabView(selection: $currentExerciseIndex) {
                ForEach(Array(exercises.enumerated()), id: \.element.id) { index, exercise in
                    SingleExercisePageView(
                        exercise: exercise,
                        difficulty: difficulty,
                        index: index,
                        total: exercises.count,
                        showExerciseDetails: $showExerciseDetails,
                        videoURLOverride: videoURLOverride,
                        isActive: index == currentExerciseIndex && scenePhase == .active && !showExerciseDetails && !showFinishConfirmation && !showDiscardConfirmation,
                        automaticallyPlays: !recordSession || session.state == .running,
                        sessionControlsPresent: recordSession
                    )
                    .tag(index)
                }
            }
            .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
            .ignoresSafeArea()

            VStack {
                HStack {
                    if exercises.indices.contains(currentExerciseIndex) {
                        sectionBadge(for: exercises[currentExerciseIndex].section)
                    }

                    Spacer()

                    VStack(spacing: 3) {
                        Text(workoutName)
                            .font(.headline)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if !recordSession {
                            Text("Exercise Preview · Not recording")
                                .font(.caption2)
                        }
                    }
                    .foregroundColor(.white)

                    Spacer()

                    Button(recordSession ? "Finish" : "Done") { finishOrDismiss() }
                    .font(.body)
                    .foregroundColor(.white)
                    .accessibilityHint(recordSession ? "Review and confirm your active workout time" : "Closes the workout preview")
                    .accessibilityIdentifier("finish-workout")
                }
                .padding(.horizontal)
                .padding(.top, 50)
                .padding(.bottom, 10)
                .background(
                    LinearGradient(
                        gradient: Gradient(colors: [Color.black.opacity(0.6), Color.clear]),
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                if recordSession { sessionControls }

                Spacer()
            }

            if showExerciseDetails && exercises.indices.contains(currentExerciseIndex) {
                exerciseDetailsOverlay(for: exercises[currentExerciseIndex])
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 20)
                .onEnded { value in
                    if Self.shouldDismissOnDrag(translation: value.translation, showingExerciseDetails: showExerciseDetails) {
                        requestClose()
                    }
                }
        )
        .interactiveDismissDisabled(recordSession)
        .onAppear {
            if recordSession {
                session.start()
                if scenePhase != .active { session.pause() }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { session.pause() }
        }
        .onChange(of: showExerciseDetails) { showing in
            if showing { session.pause() }
        }
        .onDisappear { session.pause() }
        .sheet(isPresented: $showFinishConfirmation, onDismiss: {
            if session.state == .finished { dismiss() }
        }) { finishConfirmation }
        .confirmationDialog("Discard this workout session?", isPresented: $showDiscardConfirmation, titleVisibility: .visible) {
            Button("Discard Workout", role: .destructive) {
                session.discard()
                dismiss()
            }
            Button("Keep Workout Paused", role: .cancel) { }
        } message: {
            Text("The session has not been saved. Choose Finish if you want to keep your active time.")
        }
    }

    private var sessionControls: some View {
        HStack(spacing: 12) {
            Button("Close") { requestClose() }
                .accessibilityHint("Choose whether to discard the unsaved session")
            Spacer(minLength: 8)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                VStack(spacing: 2) {
                    Text(WorkoutSessionRecord.durationText(seconds: session.activeSeconds))
                        .font(.headline.monospacedDigit())
                    Text(session.state == .running ? "Session time" : "Paused")
                        .font(.caption)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("session-elapsed-time")
            }
            Spacer(minLength: 8)
            Button(session.state == .running ? "Pause" : "Resume") {
                if session.state == .running { session.pause() }
                else { session.resume() }
            }
            .accessibilityIdentifier("pause-resume-session")
        }
        .foregroundStyle(.white)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.black.opacity(0.65))
    }

    private func finishOrDismiss() {
        guard recordSession else { dismiss(); return }
        session.prepareToFinish()
        showFinishConfirmation = true
    }

    private func requestClose() {
        guard recordSession else { dismiss(); return }
        session.pause()
        showDiscardConfirmation = true
    }

    private var finishConfirmation: some View {
        NavigationStack {
            Form {
                Section("Workout") {
                    Text(workoutName)
                    LabeledContent("Active time", value: WorkoutSessionRecord.durationText(seconds: session.activeSeconds))
                    Text("Save only if this reflects the activity you actually did. Browsing videos does not verify reps or completion of every exercise. Pauses and time outside the app are excluded.")
                        .foregroundStyle(.secondary)
                }
                Section {
                    Button("Save Workout") {
                        do {
                            try WorkoutSessionHistory.shared.save(session.recordForConfirmation())
                            session.markSaved()
                            showFinishConfirmation = false
                        } catch { saveError = error.localizedDescription }
                    }
                    .disabled(session.activeSeconds < 1)
                    .accessibilityIdentifier("confirm-save-workout")
                    Text("Save Workout keeps this session in Workout History on this device. You can then choose to export it to Apple Health from History.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Save Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showFinishConfirmation = false }
                }
            }
            .alert("Workout Could Not Be Saved", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) { saveError = nil }
            } message: { Text(saveError ?? "") }
        }
    }

    nonisolated static func shouldDismissOnDrag(translation: CGSize, showingExerciseDetails: Bool) -> Bool {
        guard !showingExerciseDetails else { return false }
        return translation.height > 100 && translation.height > abs(translation.width) * 1.2
    }

    private func sectionBadge(for section: String) -> some View {
        Label(section, systemImage: getSectionIcon(section))
            .font(.caption2)
            .fontWeight(.semibold)
            .foregroundColor(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(sectionColor(section).opacity(0.9))
            .clipShape(Capsule())
            .fixedSize()
            .accessibilityLabel("Section: \(section)")
    }

    private func exerciseDetailsOverlay(for exercise: WorkoutExercise) -> some View {
        ZStack {
            Color.black.opacity(0.8)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showExerciseDetails = false
                    }
                }

            VStack(spacing: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(exercise.section, systemImage: getSectionIcon(exercise.section))
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(sectionColor(exercise.section))

                        Text(exercise.move)
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundColor(.primary)
                    }

                    Spacer()

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showExerciseDetails = false
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundColor(.secondary)
                    }
                    .accessibilityLabel("Close exercise details")
                }

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Overview")
                                .font(.headline)

                            Text(exercise.description)
                                .font(.body)
                                .foregroundColor(.secondary)
                                .lineSpacing(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if !exercise.detailedGuideSegments.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Detailed Guide")
                                    .font(.headline)

                                VStack(alignment: .leading, spacing: 12) {
                                    ForEach(Array(exercise.detailedGuideSegments.enumerated()), id: \.offset) { index, paragraph in
                                        Label(paragraph, systemImage: "circle.small.fill")
                                            .font(.body)
                                            .foregroundColor(.secondary)
                                            .lineSpacing(4)
                                            .fixedSize(horizontal: false, vertical: true)

                                        if index < exercise.detailedGuideSegments.count - 1 {
                                            Divider()
                                        }
                                    }
                                }
                                .padding(14)
                                .background(Color(UIColor.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Instructions")
                                .font(.headline)

                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: difficulty.iconName)
                                    .font(.body)
                                    .foregroundColor(difficulty.color)
                                    .accessibilityHidden(true)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(difficulty.displayName)
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .foregroundColor(difficulty.color)

                                    Text(exercise.instructions(for: difficulty))
                                        .font(.body)
                                        .foregroundColor(.secondary)
                                        .lineSpacing(3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }

                        if let equipment = exercise.equipment, !equipment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            guideSection("Equipment", text: equipment)
                        }
                        if let muscles = exercise.targetMuscles, !muscles.isEmpty {
                            guideSection("Target Muscles", text: muscles.joined(separator: ", "))
                        }
                        if let benefit = exercise.skateboardingBenefit, !benefit.isEmpty {
                            guideSection("Skating Relevance", text: benefit)
                        }
                        if let notes = exercise.safetyNotes, !notes.isEmpty {
                            guideSection("Form and Safety", text: notes.joined(separator: "\n\n"))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(UIColor.systemBackground))
                    .shadow(color: .black.opacity(0.3), radius: 20)
            )
            .padding(20)
            .accessibilityIdentifier("exercise-details-overlay")
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    private func guideSection(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Text(text)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func sectionColor(_ section: String) -> Color {
        switch section {
        case "Warm-up": return .orange
        case "Main": return .pink
        case "Cool-down": return .teal
        default: return .gray
        }
    }

    private func getSectionIcon(_ section: String) -> String {
        switch section {
        case "Warm-up": return "thermometer.low"
        case "Main": return "figure.strengthtraining.traditional"
        case "Cool-down": return "leaf"
        default: return "circle"
        }
    }
}

@MainActor
struct SingleExercisePageView: View {
    let exercise: WorkoutExercise
    let difficulty: WorkoutDifficulty
    let index: Int
    let total: Int
    let isActive: Bool
    let automaticallyPlays: Bool
    let sessionControlsPresent: Bool
    private let videoURLOverride: URL?

    @Binding var showExerciseDetails: Bool
    @StateObject private var playbackController: ExercisePlaybackController
    @State private var retryGeneration = 0
    @State private var playRequested: Bool?

    private var shouldPlay: Bool { isActive && (playRequested ?? automaticallyPlays) }

    init(
        exercise: WorkoutExercise,
        difficulty: WorkoutDifficulty,
        index: Int,
        total: Int,
        showExerciseDetails: Binding<Bool>,
        videoURLOverride: URL? = nil,
        isActive: Bool = true,
        automaticallyPlays: Bool = true,
        sessionControlsPresent: Bool = false
    ) {
        self.exercise = exercise
        self.difficulty = difficulty
        self.index = index
        self.total = total
        self.isActive = isActive
        self.automaticallyPlays = automaticallyPlays
        self.sessionControlsPresent = sessionControlsPresent
        self.videoURLOverride = videoURLOverride
        self._showExerciseDetails = showExerciseDetails
        // Remote loading is deferred until this page is selected. TabView may
        // construct neighboring pages before they are visible.
        self._playbackController = StateObject(wrappedValue: ExercisePlaybackController(videoURL: videoURLOverride))
    }

    var body: some View {
        ZStack {
            GeometryReader { geometry in
                WorkoutVideoPlayerView(player: playbackController.player, shouldPlay: shouldPlay, onLongPress: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showExerciseDetails = true
                    }
                })
                .frame(width: geometry.size.width, height: geometry.size.height)
                .accessibilityIdentifier("exercise-video-\(index)")
                .accessibilityHint("Long press for exercise details")
            }
            .ignoresSafeArea()

            if playbackController.isLoading {
                ProgressView("Loading video…")
                    .tint(.white)
                    .foregroundStyle(.white)
                    .padding()
                    .background(.black.opacity(0.75))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else if let error = playbackController.errorMessage {
                VStack(spacing: 12) {
                    Text(error)
                        .multilineTextAlignment(.center)
                    Button("Retry Video") {
                        playbackController.retry()
                        retryGeneration += 1
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("retry-exercise-video")
                    Button("Exercise Instructions") { showExerciseDetails = true }
                }
                .foregroundStyle(.white)
                .padding()
                .background(.black.opacity(0.8))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 28)
            } else if exercise.videoFile == nil && videoURLOverride == nil {
                Text("No video is available for this exercise.")
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding()
            }

            VStack {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Exercise \(index + 1) of \(total)")
                            .font(.subheadline)
                            .foregroundColor(.white)
                            .fontWeight(.medium)

                        Spacer()
                    }

                    ProgressView(value: Double(index + 1) / Double(max(total, 1)))
                        .tint(.white)
                        .scaleEffect(y: 2)

                    Text(exercise.move)
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                        .shadow(color: .black, radius: 2)
                        .padding(.top, 8)
                        .accessibilityIdentifier("exercise-title-\(index)")

                    if playbackController.player != nil {
                        HStack {
                            Spacer()

                            Button {
                                playRequested = !shouldPlay
                            } label: {
                                Label(shouldPlay ? "Pause Video" : "Play Video", systemImage: shouldPlay ? "pause.fill" : "play.fill")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color.black.opacity(0.55))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(!isActive)
                            .accessibilityIdentifier("play-pause-video-button")
                            .accessibilityHint("Video controls do not change the session timer")

                            Button {
                                playRequested = true
                                playbackController.restart()
                            } label: {
                                Label("Replay", systemImage: "arrow.counterclockwise")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color.black.opacity(0.55))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(!isActive)
                            .accessibilityIdentifier("replay-video-button")
                            .accessibilityLabel("Replay exercise video")
                            .accessibilityHint("Restarts the current exercise video from the beginning")
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.top, sessionControlsPresent ? 140 : 100)
                .background(
                    LinearGradient(
                        gradient: Gradient(colors: [Color.black.opacity(0.6), Color.clear]),
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                Spacer()

                VStack(spacing: 18) {
                    Text(exercise.description)
                        .font(.body)
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 30)
                        .shadow(color: .black, radius: 2)
                        .fixedSize(horizontal: false, vertical: true)

                    Button("Exercise Instructions") { showExerciseDetails = true }
                        .buttonStyle(.bordered)
                        .tint(.white)
                        .accessibilityIdentifier("show-exercise-instructions")

                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "info.circle.fill")
                            .font(.body)
                            .foregroundColor(.white.opacity(0.9))
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Image(systemName: difficulty.iconName)
                                    .font(.caption)
                                    .accessibilityHidden(true)

                                Text("\(difficulty.displayName) target")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(.white.opacity(0.9))

                            Text(exercise.instructions(for: difficulty))
                                .font(.body)
                                .fontWeight(.semibold)
                                .foregroundColor(.white)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 30)
                    .accessibilityIdentifier("exercise-target-information")
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(difficulty.displayName) target: \(exercise.instructions(for: difficulty))")
                }
                .padding(.bottom, 50)
                .frame(maxWidth: .infinity)
                .background(
                    LinearGradient(
                        gradient: Gradient(colors: [Color.clear, Color.black.opacity(0.2), Color.black.opacity(0.78)]),
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .task(id: "\(isActive)-\(retryGeneration)") {
            guard isActive else {
                playbackController.stopLoading()
                return
            }
            playbackController.allowPlayback()
            guard videoURLOverride == nil, let filename = exercise.videoFile, !filename.isEmpty else { return }
            await playbackController.loadVideo(named: filename)
        }
        .onDisappear { playbackController.stopLoading() }
        .onChange(of: isActive) { active in
            if !active { playRequested = nil }
        }
        .onChange(of: automaticallyPlays) { _ in playRequested = nil }
    }


}

#Preview {
    WorkoutPlayerView(
        workoutName: "Full Body Workout",
        difficulty: .intermediate,
        exercises: [],
        startingIndex: 0
    )
}
