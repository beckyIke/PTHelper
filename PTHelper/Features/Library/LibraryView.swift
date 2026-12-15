import SwiftUI
import SwiftData

struct LibraryView: View {
    @Environment(\.exerciseOwnerID) private var exerciseOwnerID
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Exercise.name) private var storedExercises: [Exercise]
    private var exercises: [Exercise] { storedExercises.filter { $0.isListed(for: exerciseOwnerID) } }

    @State private var searchText = ""
    @State private var selectedCategory: ExerciseCategory?
    @State private var showingAddExercise = false
    @State private var exerciseToDelete: Exercise?
    @State private var deleteError: String?

    var filtered: [Exercise] {
        exercises.filter { ex in
            let matchesSearch = searchText.isEmpty
                || ex.name.localizedCaseInsensitiveContains(searchText)
                || ex.bodyPart.localizedCaseInsensitiveContains(searchText)
            let matchesCategory = selectedCategory == nil || ex.category == selectedCategory?.rawValue
            return matchesSearch && matchesCategory
        }
    }

    var grouped: [(String, [Exercise])] {
        Dictionary(grouping: filtered, by: \.category).sorted { $0.key < $1.key }
    }

    var body: some View {
        NavigationStack {
            List {
                // Category filter chips
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        FilterChip(title: "All", isSelected: selectedCategory == nil) {
                            selectedCategory = nil
                        }
                        ForEach(ExerciseCategory.allCases) { cat in
                            FilterChip(title: cat.rawValue, isSelected: selectedCategory == cat) {
                                selectedCategory = selectedCategory == cat ? nil : cat
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 4)
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .padding(.vertical, 6)

                ForEach(grouped, id: \.0) { category, items in
                    Section {
                        ForEach(items) { exercise in
                            NavigationLink(destination: ExerciseDetailView(exercise: exercise)) {
                                ExerciseRowView(exercise: exercise)
                            }
                            .ptGlassRow()
                            .swipeActions(edge: .trailing) {
                                if exercise.canEdit(as: exerciseOwnerID) {
                                    Button("Delete", systemImage: "trash", role: .destructive) { exerciseToDelete = exercise }
                                }
                            }
                        }
                    } header: {
                        PTSectionHeader(category)
                    }
                }
            }
            .listRowSpacing(8)
            .animation(PTMotion.snappy, value: selectedCategory)
            .ptBackground()
            .searchable(text: $searchText, prompt: "Search exercises or body part")
            .refreshable { await PublicExerciseSync.run(ownerID: exerciseOwnerID, context: modelContext) }
            .navigationTitle("Exercise Library")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingAddExercise = true } label: {
                        Image(systemName: "plus")
                    }.accessibilityLabel("Add an exercise")
                }
            }
            .sheet(isPresented: $showingAddExercise) {
                AddExerciseView()
            }
            .confirmationDialog("Delete \(exerciseToDelete?.name ?? "this exercise")?",
                                isPresented: Binding(get: { exerciseToDelete != nil }, set: { if !$0 { exerciseToDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Delete Exercise", role: .destructive) {
                    guard let exercise = exerciseToDelete else { return }
                    exerciseToDelete = nil
                    do {
                        try CustomExerciseService.delete(exercise, ownerID: exerciseOwnerID, context: modelContext)
                        Task { await PublicExerciseSync.run(ownerID: exerciseOwnerID, context: modelContext) }
                    } catch { deleteError = error.localizedDescription }
                }
            } message: {
                Text(exerciseToDelete.map { CustomExerciseService.deletionSummary($0) } ?? "")
            }
            .alert("Couldn’t delete the exercise", isPresented: Binding(
                get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) {
                Button("OK") { deleteError = nil }
            } message: { Text(deleteError ?? "") }
        }
    }
}

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        PTChip(title: title, isSelected: isSelected) {
            withAnimation(PTMotion.snappy) { action() }
        }
    }
}

struct ExerciseRowView: View {
    @Environment(\.isGuestExerciseOwner) private var isGuest
    let exercise: Exercise

    private var category: ExerciseCategory? { ExerciseCategory(rawValue: exercise.category) }

    private var fallbackIcon: String {
        let kind = exercise.demonstrationKind ?? exercise.sharedMediaKind
        return kind == "video" ? "video" : kind == "image" ? "photo" : category?.systemImage ?? "figure.walk"
    }

    private var privacyIcon: String {
        if exercise.ownerID == nil { return "person.fill" }
        if exercise.isSharedCopy || exercise.isPublic { return "globe" }
        return isGuest ? "iphone" : "lock.fill"
    }

    private var privacyLabel: String {
        if exercise.ownerID == nil { return "Custom exercise" }
        if exercise.isSharedCopy { return "Shared exercise" }
        if exercise.isPublic { return "Public exercise" }
        return isGuest ? "Exercise saved on this device" : "Private exercise"
    }

    var body: some View {
        HStack(spacing: 12) {
            if exercise.isCustom {
                ExerciseThumbnailView(exercise: exercise, fallbackSystemImage: fallbackIcon)
            } else {
                ExerciseIconView(exerciseName: exercise.name, fallbackSystemImage: category?.systemImage ?? "figure.walk")
            }
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(exercise.name)
                    .font(.ptSerif(.body))
                if exercise.isCustom {
                    Image(systemName: privacyIcon)
                        .font(.caption2)
                        .foregroundColor(.ptAccent)
                        .accessibilityLabel(privacyLabel)
                }
            }
            if exercise.isSharedCopy {
                Text("Shared by \(exercise.sharedCreatorName ?? "a PTHelper user")")
                    .font(.caption).foregroundColor(.secondary)
            }
            HStack(spacing: 4) {
                Text(exercise.bodyPart)
                    .font(.caption).foregroundColor(.secondary)
                Text("·")
                    .font(.caption).foregroundColor(.secondary)
                Text(exercise.displayTarget)
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        }
        .padding(.vertical, 4)
    }
}

/// The exercise's photo or video still, or an icon until one is available.
struct ExerciseThumbnailView: View {
    @Environment(\.exerciseOwnerID) private var ownerID
    let exercise: Exercise
    let fallbackSystemImage: String
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: fallbackSystemImage).foregroundStyle(Color.ptAccent)
            }
        }
        .frame(width: 48, height: 48)
        .background(Color.ptAccent.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: PTRadius.sm))
        .accessibilityHidden(true)
        .task(id: "\(exercise.demonstrationFileName ?? "")|\(exercise.sharedThumbnailPath ?? "")") {
            await ExerciseThumbnails.ensure(exercise, ownerID: ownerID)
        }
        .task(id: exercise.thumbnailFileName) {
            guard let thumbnail = exercise.thumbnail,
                  let url = try? ExerciseMediaStore.shared.url(for: thumbnail, viewerID: ownerID) else { image = nil; return }
            image = UIImage(contentsOfFile: url.path)
        }
    }
}
