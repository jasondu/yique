import SwiftUI
import Translation

enum Phase: Equatable {
    case loading, download, ready, stopped, failed(String)
    var busy: Bool { self == .loading || self == .download }
}

struct Card: Identifiable {
    let job: Job
    var id: String { job.model.id }
    var attempt = UUID()
    var phase: Phase = .loading
    var output = ""
    var complete: Bool { phase == .ready && !output.clean.isEmpty }
}

@MainActor final class Board: ObservableObject {
    @Published private(set) var cards: [Card] = []
    @Published var error = ""
    @Published var pending: [Job] = []
    private var tasks: [String:Task<Void,Never>] = [:]
    private var temporaryKey: String?
    private(set) var automatic = false
    var onReady: ((Card) -> Void)?
    var store: Store
    init(_ store: Store) { self.store = store }

    func request(text: String, direction: Direction, models: [Model], prompt: Prompt,
                 automatic: Bool = false, key: String? = nil, reuse: Bool = false) {
        error = ""
        decline()
        guard !text.clean.isEmpty else { error = L("input.empty"); return }
        guard direction.source != direction.target else { error = L("direction.same"); return }
        guard !models.isEmpty else { error = L("model.required"); return }
        let jobs = models.map { Job(model:$0,text:text,direction:direction,prompt:prompt) }
        temporaryKey = key
        if let signature = Job.consent(models), !store.value.approved.contains(signature) {
            pending = jobs
            reusePending = reuse
            automaticPending = automatic && models.count == 1
        } else {
            self.automatic = automatic && models.count == 1
            begin(jobs,reuse:reuse)
        }
    }
    private var reusePending = false
    private var automaticPending = false
    func approve() {
        let jobs = pending
        guard !jobs.isEmpty, let signature = Job.consent(jobs.map(\.model)) else { return }
        store.update { $0.approved.insert(signature) }
        pending = []
        automatic = automaticPending
        begin(jobs,reuse:reusePending)
    }
    func decline() { pending = []; temporaryKey = nil; automatic = false }
    func begin(_ jobs: [Job], reuse: Bool) {
        let previous = cards
        cancelTasks()
        cards = jobs.map { job in
            if reuse, let card = previous.first(where: { $0.complete && $0.job == job }) { return card }
            return Card(job:job)
        }
        for card in cards where !card.complete { launch(card) }
    }
    func disarm() { decline() }
    private func cancelTasks() {
        tasks.values.forEach { $0.cancel() }
        tasks.removeAll()
    }
    func clear() {
        cancelTasks()
        decline()
        cards = []
        error = ""
    }
    func stop(_ id: String) {
        guard let index = cards.firstIndex(where: { $0.id == id && $0.phase.busy }) else { return }
        tasks.removeValue(forKey:id)?.cancel()
        cards[index].phase = .stopped
        automatic = false
    }
    func stopAll() { for card in cards { stop(card.id) } }
    func retry(_ card: Card) {
        guard pending.isEmpty, let index = cards.firstIndex(where: { $0.attempt == card.attempt }) else { return }
        if let signature = Job.consent(cards.map({ $0.job.model })), !store.value.approved.contains(signature) {
            error = L("consent.cleared")
            return
        }
        tasks.removeValue(forKey:card.id)?.cancel()
        automatic = false
        let next = Card(job:card.job)
        cards[index] = next
        launch(next)
    }
    func receive(_ token: UUID, _ phase: Phase, _ text: String = "") {
        guard let i = cards.firstIndex(where: { $0.attempt == token && $0.phase.busy }) else { return }
        cards[i].output = text
        cards[i].phase = phase
        if !phase.busy { tasks[cards[i].id] = nil }
        if cards[i].complete && automatic && cards.count == 1 {
            automatic = false
            onReady?(cards[i])
        }
    }
    func launch(_ card: Card) {
        guard !card.job.model.local else { return }
        let override = temporaryKey
        tasks[card.id] = Task { [weak self] in
            do {
                let key = try override ?? Vault.read(card.job.model.credential)
                let value = try await Client.translate(card.job,key:key) { [weak self] partial in
                    self?.receive(card.attempt,.loading,partial)
                }
                self?.receive(card.attempt,.ready,value)
            } catch {
                self?.receive(card.attempt,.failed(error.localizedDescription))
            }
        }
    }
}

struct AppleTask: View {
    @ObservedObject var board: Board
    let card: Card
    @State private var config: TranslationSession.Configuration?
    var source: Locale.Language { .init(identifier:card.job.direction.source) }
    var target: Locale.Language { .init(identifier:card.job.direction.target) }
    var body: some View {
        VStack(alignment:.leading) {
            if card.phase == .download {
                Text(L("packs.download", Direction.name(card.job.direction.source), Direction.name(card.job.direction.target)))
                Button(L("packs.open")) {
                    board.receive(card.attempt,.loading)
                    config = .init(source:source,target:target)
                }
            }
        }
        .task {
            let status = await LanguageAvailability().status(from:source,to:target)
            if Task.isCancelled { return }
            switch status {
            case .installed: config = .init(source:source,target:target)
            case .supported: board.receive(card.attempt,.download)
            default: board.receive(card.attempt,.failed(L("packs.unsupported")))
            }
        }
        .translationTask(config) { session in
            do {
                try await session.prepareTranslation()
                try Task.checkCancellation()
                let response = try await session.translate(card.job.text)
                guard !response.targetText.clean.isEmpty else { throw Problem(L("packs.empty")) }
                board.receive(card.attempt,.ready,response.targetText)
            } catch {
                board.receive(card.attempt,.failed(L("packs.failed")))
            }
        }
    }
}
