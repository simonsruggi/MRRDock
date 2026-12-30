import Foundation
import Combine
import os

/// Fetches every source, converts, aggregates, and records the daily history
/// point. The single place the rest of the app reads numbers from.
@MainActor
final class MetricsService: ObservableObject {
    static let shared = MetricsService()

    @Published private(set) var states: [UUID: SourceState] = [:]
    @Published private(set) var aggregate = Aggregate()
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastRefresh: Date?
    /// Sources whose past can't be read. One is enough to stop the backfill of
    /// the whole chart, so the UI has to name it.
    @Published private(set) var historyErrors: [UUID: String] = [:]

    private let storage = StorageService.shared
    private let fx = FXService.shared
    private let http = HTTPClient()
    private let log = Logger(subsystem: "com.simone.mrrdock", category: "history")
    private var refreshTask: Task<Void, Never>?

    private init() {}

    func state(for source: Source) -> SourceState { states[source.id] ?? SourceState() }

    /// Refreshes every enabled source concurrently. A slow or broken provider
    /// only fails its own row: one dead API key must not blank the total.
    func refresh(force: Bool = false) {
        guard !isRefreshing || force else { return }
        refreshTask?.cancel()
        refreshTask = Task { await performRefresh() }
    }

    func refreshAndWait() async { await performRefresh() }

    private func performRefresh() async {
        let duplicates = Source.duplicateIDs(in: storage.sources)
        let sources = storage.sources.filter { $0.enabled && !duplicates.contains($0.id) }
        guard !sources.isEmpty else {
            states = [:]
            aggregate = Aggregate(currency: storage.displayCurrency)
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }

        for source in sources {
            states[source.id, default: SourceState()].isLoading = true
        }

        let http = self.http
        let currency = storage.displayCurrency
        var results: [UUID: Result<ProviderSnapshot, Error>] = [:]
        await withTaskGroup(of: (UUID, Result<ProviderSnapshot, Error>).self) { group in
            for source in sources {
                let secret = storage.secret(for: source) ?? ""
                group.addTask {
                    let provider = ProviderRegistry.provider(for: source.kind, displayCurrency: currency)
                    do {
                        if secret.isEmpty, source.kind != .custom {
                            throw ProviderError.missingSecret
                        }
                        return (source.id, .success(try await provider.fetch(source: source, secret: secret, http: http)))
                    } catch {
                        return (source.id, .failure(error))
                    }
                }
            }
            for await (id, result) in group { results[id] = result }
        }

        for source in sources {
            switch results[source.id] {
            case .success(let snapshot):
                states[source.id] = SourceState(snapshot: snapshot, error: nil, isLoading: false)
            case .failure(let error):
                // The previous snapshot is kept on purpose: a transient 502 should
                // leave yesterday's MRR on screen with an error badge, not a zero.
                var state = state(for: source)
                state.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                state.isLoading = false
                states[source.id] = state
            case .none:
                states[source.id]?.isLoading = false
            }
        }
        // Drop states for sources deleted while the refresh was in flight.
        let liveIDs = Set(storage.sources.map(\.id))
        states = states.filter { liveIDs.contains($0.key) }

        await convertAndAggregate()
        lastRefresh = Date()
        await backfillHistory(sources: sources)
        recordHistory()
        await notifyIfNeeded()
    }

    private func convertAndAggregate() async {
        let currencies = Set(states.values.flatMap { state -> [String] in
            guard let snapshot = state.snapshot else { return [] }
            return Array(snapshot.mrr.byCurrency.keys) + Array(snapshot.revenue28d.byCurrency.keys)
        })
        await fx.ensureRates(for: currencies, target: storage.displayCurrency)
        let pairs = storage.sources.map { (source: $0, state: state(for: $0)) }
        aggregate = Aggregate.build(states: pairs, currency: storage.displayCurrency) { [fx] from, to in
            fx.cachedRate(from: from, to: to)
        }
    }

    /// Converts what is already loaded, so switching EUR→USD is instant, then
    /// reads the sources and their history again in the new currency.
    func displayCurrencyChanged() {
        storage.lastBackfill = nil
        Task {
            await convertAndAggregate()
            refresh(force: true)
        }
    }

    /// Replaces the past of the chart with what the providers themselves
    /// recorded, so the trend line reflects the business rather than the day
    /// this app was installed. Today is left to `recordHistory`, which is the
    /// only reading taken at a known instant and in a known currency.
    ///
    /// Backfilling runs once a day: the series only changes at that resolution,
    /// and every run is one extra API call per source.
    private func backfillHistory(sources: [Source]) async {
        let mrrSources = sources.filter(\.kind.reportsMRR)
        guard !mrrSources.isEmpty,
              MRRHistory.backfillDue(lastRun: storage.lastBackfill) else { return }

        let http = self.http
        let target = storage.displayCurrency
        var perSource: [UUID: [DailyMRR]] = [:]
        var errors: [UUID: String] = [:]
        await withTaskGroup(of: (UUID, Result<[DailyMRR], Error>).self) { group in
            for source in mrrSources {
                let secret = storage.secret(for: source) ?? ""
                group.addTask {
                    let provider = ProviderRegistry.provider(for: source.kind, displayCurrency: target)
                    do {
                        return (source.id, .success(try await provider.history(source: source, secret: secret,
                                                                               http: http, days: 730)))
                    } catch {
                        return (source.id, .failure(error))
                    }
                }
            }
            for await (id, result) in group {
                switch result {
                case .success(let history): perSource[id] = history
                case .failure(let error): errors[id] = error.localizedDescription
                }
            }
        }
        guard !Task.isCancelled else { return }
        historyErrors = errors
        for source in mrrSources {
            guard let error = errors[source.id] else { continue }
            log.error("\(source.name, privacy: .public): \(error, privacy: .public)")
        }

        // A source that can't answer, or that failed, would drag every day of
        // the total down by its own share. Better no backfill than a chart
        // that invents a dip.
        guard perSource.count == mrrSources.count, perSource.values.allSatisfy({ !$0.isEmpty }) else { return }

        let currencies = Set(perSource.values.flatMap { $0.map(\.money.currency) })
        await fx.ensureRates(for: currencies, target: target)
        let totals = MRRHistory.dailyTotals(perSource, currency: target) { [fx] from, to in
            fx.cachedRate(from: from, to: to)
        }
        guard !totals.isEmpty else { return }
        storage.history = MRRHistory.backfilled(storage.history, with: totals, currency: target)
        storage.lastBackfill = Date()
    }

    private func recordHistory() {
        guard aggregate.sourcesReporting > 0 else { return }
        storage.history = MRRHistory.upsert(storage.history,
                                            value: aggregate.mrr,
                                            currency: storage.displayCurrency)
    }

    private func notifyIfNeeded() async {
        let notifier = WebhookNotifier(urlString: storage.webhookURL)
        guard notifier != nil, aggregate.sourcesReporting > 0 else { return }

        if storage.notifyMilestones,
           let milestone = MilestoneEvaluator.crossed(mrr: aggregate.mrr,
                                                      step: storage.milestoneStep,
                                                      lastMilestone: storage.lastMilestone) {
            storage.lastMilestone = milestone
            await notifier?.send(title: "🎉 New MRR milestone",
                                 body: "MRR just crossed \(Format.money(milestone, currency: aggregate.currency)) — now at \(Format.money(aggregate.mrr, currency: aggregate.currency, decimals: storage.decimals)).",
                                 positive: true)
        }

        if storage.notifyDailySummary,
           MilestoneEvaluator.summaryDue(now: Date(), lastSummaryDay: storage.lastSummaryDay) {
            storage.lastSummaryDay = MilestoneEvaluator.dayKey(Date())
            var body = "MRR \(Format.money(aggregate.mrr, currency: aggregate.currency, decimals: storage.decimals)) · ARR \(Format.money(aggregate.arr, currency: aggregate.currency))"
            if let previous = MRRHistory.value(storage.history, daysAgo: 30),
               let growth = MRRMath.growthPercent(from: previous, to: aggregate.mrr) {
                body += " · \(Format.percent(growth)) vs 30 days ago"
            }
            body += "\n\(aggregate.activeSubscriptions) active subscriptions · \(aggregate.activeTrials) trials"
            await notifier?.send(title: "📊 Daily MRR summary", body: body, positive: aggregate.mrr > 0)
        }
    }

    /// One-off test of a source's credentials, without touching app state.
    func test(source: Source, secret: String) async -> Result<ProviderSnapshot, Error> {
        let provider = ProviderRegistry.provider(for: source.kind, displayCurrency: storage.displayCurrency)
        do { return .success(try await provider.fetch(source: source, secret: secret, http: http)) }
        catch { return .failure(error) }
    }
}
