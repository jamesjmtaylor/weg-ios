import SwiftUI

private enum StudyDifficulty: String, CaseIterable, Identifiable {
    case easy = "Easy"
    case medium = "Medium"
    case hard = "Hard"

    var id: String { rawValue }
    var numberOfChoices: Int {
        switch self {
        case .easy: 3
        case .medium: 6
        case .hard: 9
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

            Section {
                Button("Start study set", systemImage: "play.fill", action: startStudySet)
                    .frame(maxWidth: .infinity)
            }
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $session) { session in
            StudyGameView(session: session, catalog: catalog)
        }
        .alert("Study set unavailable", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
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
    @State private var questionIndex = 0
    @State private var options = [CatalogEntry]()
    @State private var timeRemaining = 0
    @State private var totalGuesses = 0
    @State private var incorrectGuesses = 0
    @State private var completed = false

    private var currentQuestion: CatalogEntry { session.questions[questionIndex] }
    private var score: Int {
        guard totalGuesses > 0 else { return 0 }
        return Int(Double(totalGuesses - incorrectGuesses) / Double(totalGuesses) * 100)
    }

    var body: some View {
        VStack(spacing: 16) {
            Text("\(questionIndex + 1) of \(session.questions.count)")
                .font(.headline)
            LocalAssetImage(url: imageURL(for: currentQuestion), fit: true)
                .frame(maxHeight: 220)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            if let limit = session.difficulty.timeLimit {
                Text(String(format: "00:%02d Remaining", timeRemaining))
                    .monospacedDigit()
                    .foregroundStyle(timeRemaining <= 3 ? .red : .primary)
                    .accessibilityLabel("\(timeRemaining) seconds remaining")
                    .task(id: questionIndex) {
                        await runTimer(limit: limit)
                    }
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                    ForEach(options) { option in
                        Button(option.name) {
                            choose(option)
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 54)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding()
        .navigationTitle("Identify the Equipment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Close") { dismiss() }
            }
        }
        .onAppear(perform: prepareQuestion)
        .alert("Study set complete", isPresented: $completed) {
            Button("Study again") { restart() }
            Button("Done", role: .cancel) { dismiss() }
        } message: {
            Text("You got \(score)% correct.")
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

    private func choose(_ answer: CatalogEntry) {
        totalGuesses += 1
        guard answer.id == currentQuestion.id else {
            incorrectGuesses += 1
            return
        }
        advance()
    }

    private func advance(timedOut: Bool = false) {
        if timedOut {
            totalGuesses += 1
            incorrectGuesses += 1
        }
        if questionIndex + 1 == session.questions.count {
            completed = true
            WEGAnalytics.quizCompleted(score: score, difficulty: session.difficulty.rawValue)
            return
        }
        questionIndex += 1
        prepareQuestion()
    }

    private func restart() {
        questionIndex = 0
        totalGuesses = 0
        incorrectGuesses = 0
        completed = false
        prepareQuestion()
    }

    private func runTimer(limit: Int) async {
        guard session.difficulty.timeLimit != nil else { return }
        while !Task.isCancelled && timeRemaining > 0 {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            timeRemaining -= 1
        }
        if !Task.isCancelled && timeRemaining == 0 {
            advance(timedOut: true)
        }
    }
}
