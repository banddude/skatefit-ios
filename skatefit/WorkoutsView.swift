import SwiftUI

struct WorkoutsView: View {
    @EnvironmentObject private var contentManager: ContentManager
    @EnvironmentObject private var library: WorkoutLibrary
    @State private var showOnboarding = false
    @State private var showFilters = false
    @State private var filters = WorkoutFilter()
    @State private var collection: Collection = .all

    private enum Collection: String, CaseIterable, Identifiable {
        case all = "All Workouts"
        case favorites = "Favorites"

        var id: String { rawValue }
    }

    private var visibleWorkouts: [WorkoutContainer] {
        filters.sortOrder.apply(to: contentManager.workoutContainers.filter { workout in
            filters.matches(workout)
                && (collection == .all || library.isFavorite(workout.libraryID))
        })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Workout collection", selection: $collection) {
                        ForEach(Collection.allCases) { collection in
                            Text(collection.rawValue).tag(collection)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("workout-collection")

                    if let message = contentManager.initializationError, !contentManager.workoutContainers.isEmpty {
                        Label(message, systemImage: "wifi.exclamationmark")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if let message = library.recoveryMessage {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 12) {
                        SearchBar(text: $filters.query)

                        Button {
                            showFilters = true
                        } label: {
                            Label("Filters", systemImage: "line.3.horizontal.decrease.circle")
                                .labelStyle(.iconOnly)
                                .font(.title2)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel("Filter workouts")
                        .accessibilityValue("\(filters.bodyParts.count) body parts, \(filters.trainingGoals.count) training goals selected")
                        .accessibilityIdentifier("workout-filters")
                    }

                    if filters.hasActiveFilters {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(visibleWorkouts.count) matching workouts")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Clear Filters") {
                                filters = WorkoutFilter()
                            }
                            .font(.subheadline)
                            .accessibilityIdentifier("clear-workout-filters")
                        }
                    }

                    workoutContent
                }
                .padding()
            }
            .navigationTitle("Workouts")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    NavigationLink {
                        WorkoutPlaylistsView()
                    } label: {
                        Label("Playlists", systemImage: "text.badge.plus")
                    }
                    .accessibilityIdentifier("workout-playlists")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink { WorkoutDownloadsView() } label: {
                        Label("Downloads", systemImage: "arrow.down.circle")
                    }.accessibilityIdentifier("workout-downloads")
                    Menu {
                        NavigationLink { WorkoutSessionHistoryView() } label: {
                            Label("Workout History", systemImage: "clock.arrow.circlepath")
                        }.accessibilityIdentifier("workout-history")
                        Button { showOnboarding = true } label: {
                            Label("Workout Guide", systemImage: "lightbulb")
                        }
                        Link("Privacy Policy", destination: URL(string: "https://banddude.github.io/skate-fit-files/privacy.html")!)
                    } label: { Label("More", systemImage: "ellipsis.circle") }
                    .accessibilityIdentifier("workout-more")
                }
            }
            .background(Color(.systemGroupedBackground))
            .refreshable {
                await contentManager.refreshContent()
            }
            .scrollDismissesKeyboard(.interactively)
            .sheet(isPresented: $showFilters) {
                WorkoutFiltersView(filters: $filters)
            }
            .fullScreenCover(isPresented: $showOnboarding) {
                OnboardingView()
            }
        }
    }

    @ViewBuilder
    private var workoutContent: some View {
        if contentManager.workoutContainers.isEmpty {
            if contentManager.isInitializing {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("Loading workouts…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 50)
            } else if let error = contentManager.initializationError {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                    Text("Unable to load workouts")
                        .font(.headline)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        Task { await contentManager.initializeContent() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 50)
            } else {
                emptyState(title: "No workouts available", message: "Pull down to refresh the workout catalog.", icon: "figure.skating")
            }
        } else if visibleWorkouts.isEmpty {
            if collection == .favorites && !filters.hasActiveFilters {
                emptyState(title: "No favorites yet", message: "Tap the heart on a workout to keep it here.", icon: "heart")
            } else {
                emptyState(title: "No matching workouts", message: "Try a different search or clear your filters.", icon: "magnifyingglass")
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(visibleWorkouts) { workout in
                    WorkoutDifficultyCard(workout: workout)
                }
            }
        }
    }

    private func emptyState(title: String, message: String, icon: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 50)
    }
}

// MARK: - Helper Views

struct SearchBar: View {
    @Binding var text: String

    var body: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)
            TextField("Search workouts...", text: $text)
                 .autocorrectionDisabled(true)
                 .textInputAutocapitalization(.never)
                 .accessibilityIdentifier("workout-search")
             if !text.isEmpty {
                 Button {
                     text = ""
                 } label: {
                     Image(systemName: "xmark.circle.fill")
                         .foregroundColor(.secondary)
                 }
                 .accessibilityLabel("Clear search")
             }
        }
        .padding(8)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(10)
    }
}

struct FiltersView: View {
    @ObservedObject var viewModel: WorkoutsViewModel
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Filters")
                    .font(.headline)
                 Spacer()
                 if viewModel.selectedDifficulty != nil || viewModel.selectedCategory != nil {
                     Button("Clear All") { viewModel.clearFilters() }
                         .font(.callout)
                 }
            }

            // Difficulty Filter
            if !viewModel.availableDifficulties.isEmpty {
                FilterButtonGroup(title: "Difficulty", options: viewModel.availableDifficulties, selection: $viewModel.selectedDifficulty)
            }
            
            // Category Filter
            if !viewModel.availableCategories.isEmpty {
                 FilterButtonGroup(title: "Category", options: viewModel.availableCategories, selection: $viewModel.selectedCategory)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(10)
    }
}

struct FilterButtonGroup: View {
    let title: String
    let options: [String]
    @Binding var selection: String?
    
    // Arrange options into rows
    private var rows: [[String]] {
        options.chunked(into: 3) // Adjust number per row as needed
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline).foregroundColor(.secondary)
            ForEach(rows, id: \.self) { row in
                HStack {
                    ForEach(row, id: \.self) { option in
                        Button(option.capitalized) {
                            selection = (selection == option) ? nil : option
                        }
                        .buttonStyle(FilterButtonStyle(isSelected: selection == option))
                        .lineLimit(1)
                    }
                    Spacer() // Push buttons to the left
                }
            }
        }
    }
}

struct FilterButtonStyle: ButtonStyle {
    let isSelected: Bool
    
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundColor(isSelected ? .white : .primary)
            .background(isSelected ? Color.accentColor : Color(.systemGray5))
            .cornerRadius(15)
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
    }
}

struct ActiveFiltersRow: View {
    @ObservedObject var viewModel: WorkoutsViewModel
    
    var body: some View {
        HStack(spacing: 5) {
            if let difficulty = viewModel.selectedDifficulty {
                 ActiveFilterPill(text: "Difficulty: \(difficulty.capitalized)") { viewModel.selectedDifficulty = nil }
            }
            if let category = viewModel.selectedCategory {
                 ActiveFilterPill(text: "Category: \(category.capitalized)") { viewModel.selectedCategory = nil }
            }
        }
        .frame(height: (viewModel.selectedDifficulty != nil || viewModel.selectedCategory != nil) ? nil : 0) // Hide if no filters
         .clipped()
    }
}

struct ActiveFilterPill: View {
    let text: String
    let action: () -> Void
    
    var body: some View {
        HStack(spacing: 4) {
            Text(text)
                .font(.caption2)
                .lineLimit(1)
            Button(action: action) {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption2)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.accentColor.opacity(0.2))
        .foregroundColor(.accentColor)
        .cornerRadius(15)
    }
}

struct WorkoutCardView: View {
    let workout: Workout
    @ObservedObject var viewModel: WorkoutsViewModel
    
    private var isSaved: Bool { viewModel.savedWorkoutIDs.contains(workout.workoutId) }
    private var isSaving: Bool { viewModel.savingWorkoutId == workout.workoutId }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header (Title and Save Button)
            HStack(alignment: .top) {
                Text(workout.title)
                    .font(.headline)
                    .lineLimit(2)
                Spacer()
                Button {
                    viewModel.toggleSaveWorkout(workoutId: workout.workoutId)
                } label: {
                    if isSaving {
                        ProgressView().frame(width: 15, height: 15)
                    } else {
                        Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                    }
                }
                .disabled(isSaving)
                .foregroundColor(.accentColor)
            }

            // Categories
            if let categories = workout.categories, !categories.isEmpty {
                HStack {
                    ForEach(categories.prefix(3), id: \.self) { category in
                        Text(category)
                            .font(.caption2)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.1))
                            .cornerRadius(10)
                    }
                }
            }

            // Description
            if let description = workout.description {
                Text(description)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            
            // Equipment
            if let equipment = workout.equipment, !equipment.isEmpty {
                 Text("Equipment: \(equipment.joined(separator: ", "))")
                     .font(.caption2)
                     .foregroundColor(.gray)
                     .lineLimit(1)
            }

            Spacer()

            // Footer (Duration, Difficulty)
            HStack {
                Label("\(workout.duration) min", systemImage: "clock")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Text(workout.difficulty.capitalized)
                    .font(.caption)
                    .fontWeight(.medium)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(difficultyColor(workout.difficulty).opacity(0.2))
                    .foregroundColor(difficultyColor(workout.difficulty))
                    .cornerRadius(10)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 3, x: 0, y: 2)
    }
    
    private func difficultyColor(_ difficulty: String) -> Color {
        switch difficulty.lowercased() {
            case "beginner": return .green
            case "intermediate": return .orange
            case "advanced": return .red
            default: return .gray
        }
    }
}

// Helper for chunking arrays (for filter rows)
extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}

// Helper to hide keyboard
#if canImport(UIKit)
extension View {
    func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
#endif

// MARK: - Shared Workout Visual Language

struct DifficultyBadge: View {
    let difficulty: WorkoutDifficulty

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: difficulty.iconName)
                .accessibilityHidden(true)

            Text(difficulty.displayName)
        }
        .font(.caption.weight(.semibold))
        .foregroundColor(difficulty.color)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(difficulty.color.opacity(0.12))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(difficulty.color.opacity(0.35), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Difficulty: \(difficulty.displayName)")
    }
}

struct WorkoutIdentityIcon: View {
    let systemName: String
    let color: Color

    var body: some View {
        Image(systemName: systemName)
            .font(.title3)
            .foregroundColor(color)
            .frame(width: 38, height: 38)
            .background(color.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(color.opacity(0.3), lineWidth: 1)
            )
            .accessibilityHidden(true)
    }
}

struct WorkoutSectionBadge: View {
    let section: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: WorkoutSectionVisuals.iconName(for: section))
                .accessibilityHidden(true)

            Text(section)
        }
        .font(.caption.weight(.semibold))
        .foregroundColor(WorkoutSectionVisuals.color(for: section))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color(.tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(WorkoutSectionVisuals.color(for: section).opacity(0.35), lineWidth: 1)
        )
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Workout section: \(section)")
    }
}

// MARK: - Workout Difficulty Card
struct WorkoutDifficultyCard: View {
    let workout: WorkoutContainer
    @EnvironmentObject private var library: WorkoutLibrary
    @State private var showPlaylistPicker = false

    private var exerciseCount: Int {
        workout.exercises.count
    }


    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 10) {
                    WorkoutIdentityIcon(
                        systemName: workout.workoutIcon,
                        color: workout.workoutColor
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(workout.name)
                            .font(.subheadline)
                            .fontWeight(.bold)

                        Text("\(exerciseCount) exercises")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()


            }

            HStack {
                Button {
                    library.toggleFavorite(workout.libraryID)
                } label: {
                    Label(
                        library.isFavorite(workout.libraryID) ? "Favorited" : "Favorite",
                        systemImage: library.isFavorite(workout.libraryID) ? "heart.fill" : "heart"
                    )
                }
                .accessibilityLabel(library.isFavorite(workout.libraryID) ? "Remove \(workout.name) from favorites" : "Add \(workout.name) to favorites")
                .accessibilityIdentifier("favorite-\(workout.libraryID)")

                Spacer()

                Button {
                    showPlaylistPicker = true
                } label: {
                    Label("Add to Playlist", systemImage: "text.badge.plus")
                }
                .accessibilityLabel("Add \(workout.name) to a playlist")
                .accessibilityIdentifier("playlist-add-\(workout.libraryID)")
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
            .frame(minHeight: 44)

            HStack(spacing: 8) {
                ForEach(WorkoutDifficulty.allCases, id: \.self) { difficulty in
                    NavigationLink(destination: WorkoutDetailView(
                        workoutName: workout.name,
                        difficulty: difficulty,
                        exercises: workout.exercises,
                        workout: workout
                    )) {
                        VStack(spacing: 6) {
                            DifficultyBadge(difficulty: difficulty)

                            Text(getDifficultyDetails(difficulty))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color(.tertiarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the \(difficulty.displayName.lowercased()) workout")
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(workout.workoutColor.opacity(0.28), lineWidth: 1)
        )
        .sheet(isPresented: $showPlaylistPicker) {
            AddWorkoutToPlaylistView(workout: workout)
        }
    }

    private func getDifficultyDetails(_ difficulty: WorkoutDifficulty) -> String {
        switch difficulty {
        case .beginner: return "Light"
        case .intermediate: return "Moderate"
        case .advanced: return "Optional Progression"
        }
    }
}

// MARK: - Difficulty Tips View
struct DifficultyTipsView: View {
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                Text("Difficulty Levels")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .padding(.top)
                
                VStack(spacing: 16) {
                    DifficultyTipRow(
                        difficulty: .beginner,
                        description: "Start with a manageable range and load. Use the exercise-specific instructions and stop before technique breaks down."
                    )
                    
                    DifficultyTipRow(
                        difficulty: .intermediate,
                        description: "Progress only when the beginner version is comfortable and controlled. Difficulty labels do not determine a safe weight."
                    )
                    
                    DifficultyTipRow(
                        difficulty: .advanced,
                        description: "An optional progression for experienced users. More load, repetitions, or impact is not required for a useful session."
                    )
                }
                .padding()
                
                Spacer()
            }
            .navigationBarItems(
                trailing: Button("Done") {
                    dismiss()
                }
            )
        }
    }
}

struct DifficultyTipRow: View {
    let difficulty: WorkoutDifficulty
    let description: String
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(difficulty.displayName)
                .font(.headline)
                .foregroundColor(.white)
                .frame(width: 100)
                .padding(.vertical, 8)
                .background(difficulty.color)
                .cornerRadius(8)
            
            Text(description)
                .font(.body)
                .foregroundColor(.primary)
                .multilineTextAlignment(.leading)
            
            Spacer()
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(12)
    }
}

#Preview {
    WorkoutsView()
}
