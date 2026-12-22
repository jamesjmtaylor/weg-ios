import SwiftUI

private enum StudyDifficulty: String, CaseIterable, Identifiable {
    case easy = "Easy"
    case medium = "Medium"
    case hard = "Hard"

    var id: String { rawValue }
    var numberOfChoices: Int {
        switch self {
        case .easy: 3
        case .medium: 4
        case .hard: 5
        }
    }
    var timeLimit: Int? {
        switch self {
        case .easy: nil
        case .medium: 11
        case .hard: 6
        }
    }
}

private struct StudySession: Hashable, Identifiable {
    let id = UUID()
    let questions: [CatalogEntry]
    let availableAnswers: [CatalogEntry]
    let difficulty: StudyDifficulty
}

struct StudyProgress: Equatable {
    enum Feedback: Equatable {
        case correct
        case incorrect
        case timedOut
    }

    private(set) var questionIndex = 0
    private(set) var answeredCount = 0
    private(set) var correctCount = 0
    private(set) var feedback: Feedback?
    private(set) var isComplete = false

    var score: Int {
        guard answeredCount > 0 else { return 0 }
        return correctCount * 100 / answeredCount
    }

    mutating func answer(isCorrect: Bool) {
        guard feedback == nil && !isComplete else { return }
        answeredCount += 1
        if isCorrect {
            correctCount += 1
            feedback = .correct
        } else {
            feedback = .incorrect
        }
    }

    mutating func timeOut() {
        guard feedback == nil && !isComplete else { return }
        answeredCount += 1
        feedback = .timedOut
    }

    mutating func advance(questionCount: Int) -> Bool {
        guard feedback != nil && !isComplete else { return false }
        if questionIndex + 1 == questionCount {
            isComplete = true
            return true
        }
        questionIndex += 1
        feedback = nil
        return false
    }
}

struct StudySetupView: View {
    let catalog: Catalog
    @State private var quantity = 20.0
    @State private var difficulty = StudyDifficulty.medium
    @State private var selectedDomains = Set(EquipmentDomain.studyDomains)
    @State private var session: StudySession?
    @State private var message: String?

    var body: some View {
        Form {
            Section("Study set") {
                Picker("Difficulty", selection: $difficulty) {
                    ForEach(StudyDifficulty.allCases) { choice in
                        Text(choice.rawValue).tag(choice)
                    }
                }
                VStack(alignment: .leading) {
                    Text("Questions: \(Int(quantity))")
                    Slider(value: $quantity, in: 5...50, step: 5)
                }
            }

            Section("Equipment types") {
                ForEach(EquipmentDomain.studyDomains) { domain in
                    Toggle(domain.title, isOn: domainBinding(for: domain))
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button("Start study set",
                   systemImage: "play.fill",
                   action: startStudySet
            )
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.bottom)
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $session) { session in
            NavigationStack {
                StudyGameView(session: session, catalog: catalog)
            }
        }
        .alert("Study set unavailable", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
#if DEBUG
        .task {
            if StoreScreenshot.screen == "cards-study" {
                difficulty = .easy
                startStudySet()
            }
        }
#endif
    }

    private func domainBinding(for domain: EquipmentDomain) -> Binding<Bool> {
        Binding(
            get: { selectedDomains.contains(domain) },
            set: { enabled in
                if enabled {
                    selectedDomains.insert(domain)
                } else {
                    selectedDomains.remove(domain)
                }
            }
        )
    }

    private func startStudySet() {
        let pool = catalog.entries.filter { selectedDomains.contains($0.domain) }
        guard !pool.isEmpty else {
            message = "Select at least one equipment type."
            return
        }
        guard pool.count > 1 else {
            message = "The selected equipment type needs at least two records."
            return
        }
        let questions = Array(pool.shuffled().prefix(min(Int(quantity), pool.count)))
        session = StudySession(
            questions: questions,
            availableAnswers: pool,
            difficulty: difficulty
        )
        WEGAnalytics.viewItemList(category: "Cards")
    }
}

private struct StudyGameView: View {
    let session: StudySession
    let catalog: Catalog
    @Environment(\.dismiss) private var dismiss
    @State private var progress = StudyProgress()
    @State private var options = [CatalogEntry]()
    @State private var timeRemaining = 0
    @State private var completed = false

    private var currentQuestion: CatalogEntry { session.questions[progress.questionIndex] }

    var body: some View {
        VStack(spacing: 16) {
            Text("\(progress.questionIndex + 1) of \(session.questions.count)")
                .font(.headline)
            LocalAssetImage(url: imageURL(for: currentQuestion), fit: true)
                .frame(maxHeight: 220)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            if session.difficulty.timeLimit != nil {
                Text(String(format: "00:%02d Remaining", timeRemaining))
                    .monospacedDigit()
                    .foregroundStyle(timeRemaining <= 3 ? .red : .primary)
                    .accessibilityLabel("\(timeRemaining) seconds remaining")
                    .task(id: progress) {
                        await runTimer()
                    }
            }
            if let feedback = progress.feedback {
                Text(feedbackMessage(feedback))
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer()
                Button(progress.questionIndex + 1 == session.questions.count ? "View results" : "Next") {
                    advance()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                        ForEach(options) { option in
                            Button(option.name) {
                                progress.answer(isCorrect: option.id == currentQuestion.id)
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.roundedRectangle)
                            .controlSize(.large)
                            .frame(maxWidth: .infinity, minHeight: 54)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .padding()
        .navigationTitle("Identify the Equipment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Close", systemImage: "xmark") {
                    dismiss()
                }
            }
        }
        .onAppear {
            if options.isEmpty { prepareQuestion() }
        }
        .alert("Study set complete", isPresented: $completed) {
            Button("Study again") { restart() }
            Button("Done", role: .cancel) { dismiss() }
        } message: {
            Text("You got \(progress.score)% correct.")
        }
    }

    private func imageURL(for entry: CatalogEntry) -> URL? {
        try? catalog.assetURL(for: entry.imagePath)
    }

    private func prepareQuestion() {
        let correct = currentQuestion
        let distractors = session.availableAnswers
            .filter { $0.id != correct.id }
            .shuffled()
            .prefix(session.difficulty.numberOfChoices - 1)
        options = (Array(distractors) + [correct]).shuffled()
        timeRemaining = session.difficulty.timeLimit ?? 0
    }

    private func feedbackMessage(_ feedback: StudyProgress.Feedback) -> String {
        switch feedback {
        case .correct:
            "Correct: \(currentQuestion.name)"
        case .incorrect:
            "The answer was \(currentQuestion.name)."
        case .timedOut:
            "Time ran out. The answer was \(currentQuestion.name)."
        }
    }

    private func advance() {
        guard progress.feedback != nil && !progress.isComplete else { return }
        if progress.advance(questionCount: session.questions.count) {
            completed = true
            WEGAnalytics.quizCompleted(score: progress.score, difficulty: session.difficulty.rawValue)
        } else {
            prepareQuestion()
        }
    }

    private func restart() {
        progress = StudyProgress()
        completed = false
        prepareQuestion()
    }

    private func runTimer() async {
        guard progress.feedback == nil && !progress.isComplete else { return }
        while !Task.isCancelled && timeRemaining > 0 {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            guard !Task.isCancelled && progress.feedback == nil else { return }
            timeRemaining -= 1
        }
        if !Task.isCancelled && timeRemaining == 0 {
            progress.timeOut()
        }
    }
}

#if DEBUG
#Preview("Study setup") {
    CatalogPreview { catalog in
        NavigationStack {
            StudySetupView(catalog: catalog)
        }
    }
}

#Preview("Study game") {
    CatalogPreview { catalog in
        if !catalog.entries.isEmpty {
            NavigationStack {
                StudyGameView(
                    session: StudySession(
                        questions: Array(catalog.entries.prefix(10)),
                        availableAnswers: catalog.entries,
                        difficulty: .easy
                    ),
                    catalog: catalog
                )
            }
        } else {
            ContentUnavailableView("No equipment", systemImage: "shippingbox")
        }
    }
}
#endif
