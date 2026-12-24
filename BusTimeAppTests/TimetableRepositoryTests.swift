import Foundation
import Testing
@preconcurrency import UserNotifications
@testable import BusTimeApp

private final class APIStubState: @unchecked Sendable {
    private let lock = NSLock()
    private var _shared = false
    var shared: Bool { get { lock.withLock { _shared } } set { lock.withLock { _shared = newValue } } }
    private var _changed = false
    private var _offline = false
    private var _invalid = false
    private var _staleRouteVersion: Int?
    private var _failure: URLError.Code?
    private var _failingRoutes: Set<String> = []
    private var _sourceRevisedOn: String?
    private var _requests: [URLRequest] = []
    var changed: Bool { get { lock.withLock { _changed } } set { lock.withLock { _changed = newValue } } }
    var offline: Bool { get { lock.withLock { _offline } } set { lock.withLock { _offline = newValue } } }
    var invalid: Bool { get { lock.withLock { _invalid } } set { lock.withLock { _invalid = newValue } } }
    /// 指定した経路だけを失敗させます。空のときは、すべての通信が`failure`で失敗します。
    var failure: URLError.Code? { get { lock.withLock { _failure } } set { lock.withLock { _failure = newValue } } }
    var failingRoutes: Set<String> { get { lock.withLock { _failingRoutes } } set { lock.withLock { _failingRoutes = newValue } } }
    var staleRouteVersion: Int? { get { lock.withLock { _staleRouteVersion } } set { lock.withLock { _staleRouteVersion = newValue } } }
    var sourceRevisedOn: String? { get { lock.withLock { _sourceRevisedOn } } set { lock.withLock { _sourceRevisedOn = newValue } } }
    var requests: [URLRequest] { lock.withLock { _requests } }
    func record(_ request: URLRequest) { lock.withLock { _requests.append(request) } }
    func reset() { lock.withLock { _requests = []; _shared = false; _changed = false; _offline = false; _invalid = false; _staleRouteVersion = nil; _failure = nil; _failingRoutes = []; _sourceRevisedOn = nil } }
}

private final class TimetableURLProtocol: URLProtocol, @unchecked Sendable {
    static let state = APIStubState()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        do {
            Self.state.record(request)
            if Self.state.offline { throw URLError(.notConnectedToInternet) }
            let failingRoutes = Self.state.failingRoutes
            if let failure = Self.state.failure,
               failingRoutes.isEmpty || failingRoutes.contains(where: { request.url!.pathComponents.contains($0) }) {
                throw URLError(failure)
            }
            let payload = try seedPayload()
            let snapshots = payload["snapshots"] as! [[String: Any]]
            let path = request.url!.path
            let changed = Self.state.changed
            let sourceRevisedOn = Self.state.sourceRevisedOn
            let version = changed || sourceRevisedOn != nil ? 2 : 1
            let etag = "\"catalog-\(version)\""
            var result: [String: Any]
            var status = 200
            if path.hasSuffix("/routes") {
                result = ["schema_version": 1, "routes": snapshots.map { snapshot in
                    let id = snapshot["route_id"]!
                    let isUpdatedRoute = id as? String == "mansion-station"
                    var route = ["id": id, "version": isUpdatedRoute ? version : 1]
                    if isUpdatedRoute, let sourceRevisedOn {
                        route["source_revised_on"] = sourceRevisedOn
                    }
                    return route
                }]
                if Self.state.shared {
                    result["calendar_version"] = Self.state.invalid ? 99 : version
                    result["closures"] = changed ? [["from": "2026-12-30", "to": "2027-01-03"]] : []
                    result["routes"] = snapshots.map { ["id": $0["route_id"]!, "version": version,
                        "trip_version": 1, "updated_at": "2026-12-20T01:00:00Z"] }
                }
                if request.value(forHTTPHeaderField: "If-None-Match") == etag { status = 304 }
            } else {
                let route = path.components(separatedBy: "/")[4]
                result = snapshots.first { $0["route_id"] as? String == route }!
                let isUpdatedRoute = route == "mansion-station"
                let responseVersion = isUpdatedRoute ? (Self.state.staleRouteVersion ?? version) : 1
                result["version"] = responseVersion
                if path.contains("/trips/") { result["schedules"] = [] }
                if path.hasSuffix("/changes") {
                    let trips = result.removeValue(forKey: "buses") as! [[String: Any]]
                    result["version"] = responseVersion
                    if changed && responseVersion == version {
                        let deleted = trips[0]["id"]!
                        var updated = trips[1]
                        updated["note"] = "API updated"
                        if Self.state.invalid {
                            var stops = updated["stops"] as! [[String: Any]]
                            stops[0]["time"] = "25:01"
                            updated["stops"] = stops
                        }
                        result["upserts"] = [updated]
                        result["deleted_ids"] = [deleted]
                    } else {
                        if Self.state.invalid { result["version"] = 1 }
                        result["source_revised_on"] = sourceRevisedOn
                        result["updated_at"] = "2026-12-09T00:00:00Z"
                        result["upserts"] = []
                        result["deleted_ids"] = []
                    }
                } else if changed && isUpdatedRoute && responseVersion == version {
                    var trips = result["buses"] as! [[String: Any]]
                    trips.removeFirst()
                    trips[0]["note"] = "API updated"
                    result["buses"] = trips
                }
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["ETag": etag])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if status != 304 { client?.urlProtocol(self, didLoad: try JSONSerialization.data(withJSONObject: result)) }
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
}

private func seedPayload() throws -> [String: Any] {
    let url = Bundle(for: FixtureBundleAnchor.self).url(forResource: "timetableSeed", withExtension: "json")!
    return try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
}
private final class FixtureBundleAnchor: NSObject {}

@MainActor
private final class StubNotificationCenter: BusNotificationCenter {
    private(set) var identifiers: Set<String> = []
    func authorizationStatus() async -> UNAuthorizationStatus { .authorized }
    func requestAuthorization() async throws -> Bool { true }
    func pendingIdentifiers() async -> Set<String> { identifiers }
    func pendingCalendarDates() async -> [String: Date] { [:] }
    func add(_ request: UNNotificationRequest) async throws { identifiers.insert(request.identifier) }
    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        self.identifiers.subtract(identifiers)
    }
}

@Suite(.serialized)
struct TimetableRepositoryTests {
    private func makeIsolatedDefaults() -> UserDefaults {
        let suiteName = "TimetableRepositoryTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private func repository(cacheStore: TimetableCacheStore? = nil,
                            now: Date = Date(), connectionStream: AsyncStream<Bool>? = nil) -> TimetableRepository {
        TimetableURLProtocol.state.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TimetableURLProtocol.self]
        return TimetableRepository(baseURL: URL(string: "https://timetable.test/api/v1")!, session: URLSession(configuration: config),
                                   cacheStore: cacheStore, nowProvider: { now }, connectionStream: connectionStream)
    }


    @MainActor
    @Test func backgroundRefreshUpdatesAlertsWithoutTheScreen() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let start = Date(timeIntervalSince1970: 1786496400)
        let saved = try await repository(cacheStore: store, now: start).refresh()
        let snapshot = try #require(saved["mansion-station"])
        let trip = try #require(snapshot.buses.first)
        let center = StubNotificationCenter()
        let defaults = makeIsolatedDefaults()
        let notifications = NotificationViewModel(center: center, defaults: defaults, loadSnapshots: { saved })
        await notifications.setRoutine(
            for: trip.bus, routeName: BusRoute.mansionToStation.rawValue, minutesBefore: 5, now: start
        )
        let registered = center.identifiers
        #expect(!registered.isEmpty)

        // 6時間たつまでは通信せず、通信に失敗したときは登録済みの通知を残します。
        let early = repository(cacheStore: store, now: start)
        await BackgroundTimetableRefresh.run(repository: early, notifications: notifications, now: start)
        #expect(TimetableURLProtocol.state.requests.isEmpty)
        #expect(center.identifiers == registered)
        let later = start.addingTimeInterval(TimetableRepository.automaticRefreshInterval)
        let repo = repository(cacheStore: store, now: later)
        TimetableURLProtocol.state.offline = true
        await BackgroundTimetableRefresh.run(repository: repo, notifications: notifications, now: start)
        #expect(!TimetableURLProtocol.state.requests.isEmpty)
        #expect(center.identifiers == registered)

        // 便がなくなったら通知を外し、アプリが終了しても次の起動で伝えます。
        TimetableURLProtocol.state.offline = false
        TimetableURLProtocol.state.changed = true
        await BackgroundTimetableRefresh.run(repository: repo, notifications: notifications, now: later)
        #expect(center.identifiers.isEmpty)
        let relaunched = NotificationViewModel(center: center, defaults: defaults, loadSnapshots: { [:] })
        #expect(relaunched.timetableChangeMessage?.contains(trip.bus.departure) == true)
        relaunched.clearTimetableChangeMessage()
        #expect(NotificationViewModel(center: center, defaults: defaults).timetableChangeMessage == nil)
    }

    @MainActor
    @Test func backgroundRefreshSkipsTheNetworkWithoutAlerts() async {
        let repo = repository()
        let notifications = NotificationViewModel(center: StubNotificationCenter(), defaults: makeIsolatedDefaults())
        await BackgroundTimetableRefresh.run(repository: repo, notifications: notifications)
        #expect(TimetableURLProtocol.state.requests.isEmpty)
    }

    @MainActor
    @Test func screenAdoptsTimetablesRefreshedInTheBackground() async throws {
        let repo = repository()
        let viewModel = HomeViewModel(defaults: makeIsolatedDefaults(), timetableRepository: repo)
        #expect(viewModel.timetableSnapshots.isEmpty)
        let latest = try await repo.refresh()
        let requests = TimetableURLProtocol.state.requests.count
        await viewModel.adoptRefreshedTimetables()
        #expect(viewModel.timetableSnapshots.mapValues(\.version) == latest.mapValues(\.version))
        #expect(TimetableURLProtocol.state.requests.count == requests)
    }

    @Test func calendarOnlyRefreshReusesTripsAcrossAllRoutes() async throws {
        let repo = repository()
        let stub = TimetableURLProtocol.state
        stub.shared = true
        let initial = try await repo.refresh()
        #expect(stub.requests.filter { $0.url!.path.contains("/trips/") }.count == 5)
        stub.changed = true
        let updated = try await repo.refresh(force: true)
        #expect(stub.requests.count == 7)
        #expect(updated.count == 5)
        for (id, route) in updated {
            #expect(route.buses.map(\.id) == initial[id]?.buses.map(\.id))
            #expect(route.version == 2)
            #expect(route.schedules.compactMap(\.serviceDate) ==
                ["2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03"])
        }
    }

    @Test func inconsistentCalendarDoesNotReplaceLegacyCache() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let repo = repository(cacheStore: store)
        _ = try await repo.refresh()
        let original = try Data(contentsOf: store.url)
        let stub = TimetableURLProtocol.state
        stub.shared = true
        stub.changed = true
        stub.invalid = true
        await #expect(throws: TimetableAPIError.self) { _ = try await repo.refresh(force: true) }
        #expect(try Data(contentsOf: store.url) == original)
        stub.invalid = false
        let updated = try await repo.refresh(force: true)
        #expect(updated.values.allSatisfy { $0.version == 2 })
        #expect(stub.requests.count == 8)
    }

    @Test func freshDiskCacheAvoidsRequestsAcrossRestartsUntilSixHours() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let start = Date(timeIntervalSince1970: 1786496400)
        _ = try await repository(cacheStore: store, now: start).refresh()
        let original = try Data(contentsOf: store.url)
        let restored = repository(cacheStore: store, now: start.addingTimeInterval(6 * 60 * 60 - 1))
        let cached = try await restored.refresh()
        #expect(cached.count == 5)
        #expect(TimetableURLProtocol.state.requests.isEmpty)
        #expect(try Data(contentsOf: store.url) == original)

        let expired = repository(cacheStore: store, now: start.addingTimeInterval(6 * 60 * 60))
        _ = try await expired.refresh()
        #expect(TimetableURLProtocol.state.requests.count == 1)
        #expect(TimetableURLProtocol.state.requests.first?.value(forHTTPHeaderField: "If-None-Match") == "\"catalog-1\"")
        _ = try await expired.refresh()
        #expect(TimetableURLProtocol.state.requests.count == 1)
    }

    @Test func manualRefreshChecksChangesEvenWithFreshCache() async throws {
        let repo = repository()
        _ = try await repo.refresh()
        TimetableURLProtocol.state.changed = true
        let cached = try await repo.refresh()
        #expect(cached["mansion-station"]?.version == 1)
        #expect(TimetableURLProtocol.state.requests.count == 6)
        let updated = try await repo.refresh(force: true)
        #expect(updated["mansion-station"]?.version == 2)
        #expect(TimetableURLProtocol.state.requests.count == 8)
    }


    @Test @MainActor func displayedUpdateTimeUsesAPIRevisionAndStaysAfter304AndRestart() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let checkedAt = Date(timeIntervalSince1970: 1800000000)
        let repo = repository(cacheStore: store, now: checkedAt)
        let defaults = UserDefaults(suiteName: "TimetableUpdatedAt-" + UUID().uuidString)!
        let model = HomeViewModel(defaults: defaults, timetableRepository: repo)
        await model.refreshTimetables(force: true)
        let apiDate = try Date.ISO8601FormatStyle().parse("2026-10-09T00:00:00Z")
        #expect(model.timetableLastUpdatedAt == apiDate)
        #expect(model.timetableLastUpdatedAt != checkedAt)
        await model.refreshTimetables(force: true)
        #expect(model.timetableLastUpdatedAt == apiDate)
        let restored = repository(cacheStore: store, now: checkedAt)
        let restartedModel = HomeViewModel(defaults: defaults, timetableRepository: restored)
        #expect(restartedModel.timetableLastUpdatedAt == apiDate)
    }

    @Test @MainActor func manualRefreshShowsOutcomeAndClearsItOnFailure() async {
        let repo = repository()
        defer { TimetableURLProtocol.state.reset() }
        let defaults = UserDefaults(suiteName: "ManualTimetableRefresh-" + UUID().uuidString)!
        let model = HomeViewModel(defaults: defaults, timetableRepository: repo)

        await model.refreshTimetables(force: true)
        #expect(model.manualTimetableRefreshNotice == .downloaded)
        await model.refreshTimetables(force: true)
        #expect(model.manualTimetableRefreshNotice == .unchanged)

        TimetableURLProtocol.state.changed = true
        await model.refreshTimetables(force: true)
        #expect(model.manualTimetableRefreshNotice == .updated)
        TimetableURLProtocol.state.offline = true
        await model.refreshTimetables(force: true)
        #expect(model.manualTimetableRefreshNotice == nil)
        #expect(model.timetableSyncInfo.connection == .offline)
        #expect(model.timetableSyncInfo.hasCache)
    }

    @Test @MainActor func automaticRefreshDoesNotShowManualResult() async {
        let repo = repository()
        let defaults = UserDefaults(suiteName: "AutomaticTimetableRefresh-" + UUID().uuidString)!
        let model = HomeViewModel(defaults: defaults, timetableRepository: repo)
        await model.refreshTimetables()
        #expect(model.manualTimetableRefreshNotice == nil)
    }

    @Test func initialDatabaseExactlyPreservesBundledTrips() async throws {
        let snapshots = try await repository().refresh(force: true)
        #expect(snapshots.values.reduce(0) { $0 + $1.buses.count } == 115)
        for route in BusRoute.allCases {
            let snapshot = snapshots[route.origin.identifier + "-" + route.destination.identifier]!
            let date = AppCalendar.japan.date(from: DateComponents(year: 2026, month: 8, day: 12))!
            let remote = snapshot.timetable(on: date)
            let bundled = BusSchedule.timetable(for: route)
            #expect(Set(remote.map(\.id)) == Set(bundled.map(\.id)))
            for trip in remote { #expect(trip.note == bundled.first(where: { $0.id == trip.id })?.note) }
        }
    }

    @Test @MainActor func sourceRevisionUsesJapanDateAndSurvivesMetadataOnlySyncAndRestart() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let defaults = UserDefaults(suiteName: "TimetableSourceRevision-" + UUID().uuidString)!
        let now = AppCalendar.japan.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10))!
        let repo = repository(cacheStore: store, now: now)
        let model = HomeViewModel(nowProvider: { now }, defaults: defaults, timetableRepository: repo)
        await model.refreshTimetables(force: true)
        let route = model.selectedRoute
        let originalBuses = model.currentFullTimetable.map(\.id)
        #expect(model.timetableSourceRevisionDate == nil)

        TimetableURLProtocol.state.sourceRevisedOn = "2026-03-16"
        TimetableURLProtocol.state.invalid = true
        await #expect(throws: TimetableAPIError.self) { try await repo.refresh(force: true) }
        #expect(repo.initialCache == nil)
        #expect(store.load(endpoint: URL(string: "https://timetable.test/api/v1")!)?.snapshots[route.timetableID]?.version == 1)

        TimetableURLProtocol.state.invalid = false
        await model.refreshTimetables(force: true)
        let sourceDate = AppCalendar.japan.date(from: DateComponents(year: 2026, month: 3, day: 16))
        #expect(model.timetableSnapshot(for: route)?.version == 2)
        #expect(model.timetableSourceRevisionDate == sourceDate)
        #expect(model.timetableLastUpdatedAt == (try Date.ISO8601FormatStyle().parse("2026-12-09T00:00:00Z")))
        #expect(model.currentFullTimetable.map(\.id) == originalBuses)
        #expect(TimetableURLProtocol.state.requests.last?.url?.query == "since_version=1")

        let restored = repository(cacheStore: store, now: now)
        let restarted = HomeViewModel(nowProvider: { now }, defaults: defaults, timetableRepository: restored)
        #expect(restarted.timetableSourceRevisionDate == sourceDate)
        #expect(TimetableURLProtocol.state.requests.isEmpty)

        var invalidDate = try #require(restarted.timetableSnapshot(for: route))
        invalidDate.sourceRevisedOn = "2026-02-30"
        #expect(invalidDate.sourceRevisionDate == nil)
    }

    @Test func legacyCacheRecoversThePostedDateWithoutDownloadingTheSameVersionAgain() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let now = Date(timeIntervalSince1970: 1800000000)
        let repo = repository(cacheStore: store, now: now)
        _ = try await repo.refresh()
        TimetableURLProtocol.state.sourceRevisedOn = "2026-03-16"
        var oldSnapshots = try await repo.refresh(force: true)
        oldSnapshots["mansion-station"]?.sourceRevisedOn = nil
        let oldCache = try #require(store.load())
        try store.save(TimetableCache(formatVersion: 1, endpoint: oldCache.endpoint, snapshots: oldSnapshots,
                                      catalogETag: oldCache.catalogETag, verifiedAt: oldCache.verifiedAt,
                                      sourceRevisionDatesChecked: nil))

        let restored = repository(cacheStore: store, now: now)
        TimetableURLProtocol.state.sourceRevisedOn = "2026-03-16"
        await restored.setConnection(online: false)
        let offline = try await restored.refresh()
        #expect(offline["mansion-station"]?.version == 2)
        #expect(offline["mansion-station"]?.sourceRevisedOn == nil)
        #expect(TimetableURLProtocol.state.requests.isEmpty)

        await restored.setConnection(online: true)
        let refreshed = try await restored.refreshWithOutcome(force: false)
        let recovered = try #require(refreshed.snapshots["mansion-station"])
        #expect(refreshed.outcome == .updated)
        #expect(recovered.version == 2)
        #expect(recovered.sourceRevisedOn == "2026-03-16")
        #expect(recovered.buses.map(\.id) == oldSnapshots["mansion-station"]?.buses.map(\.id))
        #expect(TimetableURLProtocol.state.requests.map { $0.url?.path } == ["/api/v1/routes"])
        #expect(TimetableURLProtocol.state.requests.first?.value(forHTTPHeaderField: "If-None-Match") == nil)

        let restarted = repository(cacheStore: store, now: now)
        #expect(restarted.initialCache?.snapshots["mansion-station"]?.sourceRevisedOn == "2026-03-16")
        _ = try await restarted.refresh()
        #expect(TimetableURLProtocol.state.requests.isEmpty)
    }

    @Test func failedLegacyCatalogRefreshRespectsTheCooldownAndCanBeRetriedManually() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let now = Date(timeIntervalSince1970: 1800000000)
        _ = try await repository(cacheStore: store, now: now).refresh()
        let oldCache = try #require(store.load())
        try store.save(TimetableCache(formatVersion: 1, endpoint: oldCache.endpoint, snapshots: oldCache.snapshots,
                                      catalogETag: oldCache.catalogETag, verifiedAt: oldCache.verifiedAt,
                                      sourceRevisionDatesChecked: nil))

        let restored = repository(cacheStore: store, now: now)
        TimetableURLProtocol.state.offline = true
        await #expect(throws: URLError.self) { try await restored.refresh() }
        _ = try await restored.refresh()
        #expect(TimetableURLProtocol.state.requests.count == 1)
        #expect(store.load()?.sourceRevisionDatesChecked == nil)

        TimetableURLProtocol.state.offline = false
        _ = try await restored.refresh(force: true)
        #expect(TimetableURLProtocol.state.requests.count == 2)
        #expect(store.load()?.sourceRevisionDatesChecked == true)
        #expect(store.load()?.snapshots["mansion-station"]?.sourceRevisedOn == nil)
    }

    @Test func refreshUsesETagThenOnlyChangedRouteDeltaIncludingDeletion() async throws {
        let repo = repository()
        let initial = try await repo.refresh(force: true)
        let unchanged = try await repo.refresh(force: true)
        #expect(unchanged["mansion-station"]?.version == 1)
        #expect(TimetableURLProtocol.state.requests.count == 7) // catalogue + five routes + 304 catalogue
        TimetableURLProtocol.state.changed = true
        let updated = try await repo.refresh(force: true)
        #expect(updated["mansion-station"]?.version == 2)
        #expect(updated["mansion-station"]!.buses.count == initial["mansion-station"]!.buses.count - 1)
        #expect(updated["mansion-station"]!.buses.contains { $0.note == "API updated" })
        #expect(TimetableURLProtocol.state.requests.count == 9)
        #expect(TimetableURLProtocol.state.requests.last?.url?.query == "since_version=1")
        #expect(TimetableURLProtocol.state.requests.allSatisfy { $0.value(forHTTPHeaderField: "X-Admin-Key") == nil })
    }

    @Test @MainActor func startupRefreshUpdatesViewModelTimetable() async throws {
        let repo = repository()
        let date = AppCalendar.japan.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 10))!
        let defaults = UserDefaults(suiteName: "TimetableRepositoryTests")!
        defaults.removePersistentDomain(forName: "TimetableRepositoryTests")
        defer { defaults.removePersistentDomain(forName: "TimetableRepositoryTests") }
        let model = HomeViewModel(nowProvider: { date }, defaults: defaults, timetableRepository: repo)
        await model.refreshTimetables(force: true)
        let before = model.currentFullTimetable.count
        TimetableURLProtocol.state.changed = true
        await model.refreshTimetables(force: true)
        #expect(model.currentFullTimetable.count == before - 1)
        #expect(model.currentFullTimetable.contains { $0.note == "API updated" })
    }

    @Test @MainActor func firstLaunchWithoutNetworkDoesNotInventDeparturesOrSuspension() async {
        let repo = repository()
        await repo.setConnection(online: false)
        let saturday = AppCalendar.japan.date(from: DateComponents(year: 2026, month: 8, day: 15, hour: 10))!
        let defaults = UserDefaults(suiteName: "FirstTimetableDownload-" + UUID().uuidString)!
        let model = HomeViewModel(nowProvider: { saturday }, defaults: defaults, timetableRepository: repo)
        await model.refreshTimetables(force: true)

        #expect(!model.hasTimetableData)
        #expect(model.searchResults.isEmpty)
        #expect(model.holidayMessage == nil)
        #expect(model.routeAvailabilityMessage == nil)
        #expect(model.timetableSyncInfo.connection == .offline)
    }

    @Test func specialSuspensionOverridesNormalWeekdayAndDoesNotRepeat() async throws {
        let snapshots = try await repository().refresh(force: true)
        let seed = snapshots["mansion-station"]!
        let special = RemoteSchedule(id: "special", routeId: seed.routeId, kind: "special", serviceDate: "2026-08-12", validFrom: nil, validUntil: nil, isSuspended: true, priority: 10)
        let snapshot = TimetableSnapshot(schemaVersion: 1, routeId: seed.routeId, version: 2, updatedAt: seed.updatedAt, schedules: seed.schedules + [special], buses: seed.buses)
        let day = AppCalendar.japan.date(from: DateComponents(year: 2026, month: 8, day: 12))!
        #expect(snapshot.timetable(on: day).isEmpty)
        #expect(snapshot.timetable(on: AppCalendar.japan.date(byAdding: .day, value: 1, to: day)!).count == seed.buses.count)
        let malformed = TimetableSnapshot(schemaVersion: 2, routeId: seed.routeId, version: 2, updatedAt: seed.updatedAt, schedules: seed.schedules, buses: seed.buses)
        #expect(throws: TimetableAPIError.self) { try malformed.validate(expectedRoute: seed.routeId) }
    }

    @Test func specialWeekendNotificationUsesTheActualServiceDate() {
        let calendar = AppCalendar.japan
        let saturday = calendar.date(from: DateComponents(year: 2026, month: 8, day: 15, hour: 8))!
        let trip = RemoteTrip(id: "special-bus", routeId: "mansion-station", scheduleId: "special", stops: [
            RemoteStopTime(stopId: "mansion", name: "コロンブスシティ", time: "9:00"),
            RemoteStopTime(stopId: "station", name: "海浜幕張駅", time: "9:08")
        ], note: nil)
        let schedule = RemoteSchedule(id: "special", routeId: "mansion-station", kind: "special", serviceDate: "2026-08-15", validFrom: nil, validUntil: nil, isSuspended: false, priority: 10)
        let snapshot = TimetableSnapshot(schemaVersion: 1, routeId: "mansion-station", version: 2, updatedAt: "2026-08-12T01:00:00Z", schedules: [schedule], buses: [trip])
        let bus = snapshot.timetable(on: saturday)[0]
        let dates = BusNotificationTimeCalculator.notificationDate(for: bus.departure, minutesBefore: 5,
            from: saturday, calendar: calendar, serviceDate: bus.scheduledServiceDate)
        #expect(dates?.departureDate == calendar.date(from: DateComponents(year: 2026, month: 8, day: 15, hour: 9)))
        #expect(dates?.notificationDate == calendar.date(from: DateComponents(year: 2026, month: 8, day: 15, hour: 8, minute: 55)))
        let afterDeparture = saturday.addingTimeInterval(2 * 60 * 60)
        #expect(BusNotificationTimeCalculator.nextDepartureDate(for: bus.departure, from: afterDeparture,
            calendar: calendar, serviceDate: bus.scheduledServiceDate) == nil)
    }

    @Test func routeRecommendationUsesSnapshotsAndReportsTheSelectionSource() {
        let calendar = AppCalendar.japan
        let weekdayMorning = calendar.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 10))!
        let saturdayMorning = calendar.date(from: DateComponents(year: 2026, month: 8, day: 15, hour: 8))!
        let trip = RemoteTrip(id: "special-bus", routeId: "station-mansion", scheduleId: "special", stops: [
            RemoteStopTime(stopId: "station", name: "海浜幕張駅", time: "9:00"),
            RemoteStopTime(stopId: "mansion", name: "コロンブスシティ", time: "9:08")
        ], note: nil)
        let schedule = RemoteSchedule(id: "special", routeId: "station-mansion", kind: "special", serviceDate: "2026-08-15", validFrom: nil, validUntil: nil, isSuspended: false, priority: 10)
        let snapshot = TimetableSnapshot(schemaVersion: 1, routeId: "station-mansion", version: 1, updatedAt: "2026-08-12T01:00:00Z", schedules: [schedule], buses: [trip])
        let atStation = BusStop.station.location

        let fromLocation = BusSchedule.recommendation(
            at: saturdayMorning, location: atStation, preferredPartner: .mansion,
            calendar: calendar, snapshots: ["station-mansion": snapshot])
        #expect(fromLocation.route == .stationToMansion)
        #expect(fromLocation.source == .location)

        let manual = BusSchedule.recommendation(
            at: saturdayMorning, location: atStation, preferredPartner: .mansion,
            manualRoute: .mansionToYokado, calendar: calendar, snapshots: ["station-mansion": snapshot])
        #expect(manual.route == .mansionToYokado)
        #expect(manual.source == .manual)

        let noLocation = BusSchedule.recommendation(
            at: saturdayMorning, location: nil, preferredPartner: .mansion, calendar: calendar,
            snapshots: ["station-mansion": snapshot])
        // 朝の向きに便がなければ、アプリと同じく本日便のある経路へ寄せます。
        #expect(noLocation.route == .stationToMansion)
        #expect(noLocation.source == .timeOfDay)

        // 明示的に渡されたキャッシュに該当経路の snapshot がない場合は、DEBUG fixture へフォールバックせず時間帯へ落ちる
        let missingSnapshot = BusSchedule.recommendation(
            at: weekdayMorning, location: atStation, preferredPartner: .station,
            calendar: calendar, snapshots: [:])
        #expect(missingSnapshot.route == .mansionToStation)
        #expect(missingSnapshot.source == .timeOfDay)

        // snapshot の便・スケジュールが空の場合も現在地選択にならず時間帯へ落ちる
        let emptyStationMansion = TimetableSnapshot(
            schemaVersion: 1, routeId: "station-mansion", version: 1,
            updatedAt: "2026-08-12T01:00:00Z", schedules: [], buses: [])
        let emptyStationYokado = TimetableSnapshot(
            schemaVersion: 1, routeId: "station-yokado", version: 1,
            updatedAt: "2026-08-12T01:00:00Z", schedules: [], buses: [])
        let emptySnapshot = BusSchedule.recommendation(
            at: weekdayMorning, location: atStation, preferredPartner: .station,
            calendar: calendar, snapshots: [
                "station-mansion": emptyStationMansion,
                "station-yokado": emptyStationYokado
            ])
        #expect(emptySnapshot.route == .mansionToStation)
        #expect(emptySnapshot.source == .timeOfDay)

        // 運休や適用期間外で有効な運行がない場合も現在地選択にならず時間帯へ落ちる
        let suspendedSchedule = RemoteSchedule(
            id: "suspended", routeId: "station-mansion", kind: "special",
            serviceDate: "2026-08-12", validFrom: nil, validUntil: nil,
            isSuspended: true, priority: 10)
        let expiredSchedule = RemoteSchedule(
            id: "expired", routeId: "station-yokado", kind: "special",
            serviceDate: "2026-08-01", validFrom: nil, validUntil: nil,
            isSuspended: false, priority: 10)
        let yokadoTrip = RemoteTrip(id: "yokado-bus", routeId: "station-yokado", scheduleId: "expired", stops: [
            RemoteStopTime(stopId: "station", name: "海浜幕張駅", time: "10:38"),
            RemoteStopTime(stopId: "yokado", name: "ヨーカドー前", time: "10:42")
        ], note: nil)
        let inactiveStationMansion = TimetableSnapshot(
            schemaVersion: 1, routeId: "station-mansion", version: 1,
            updatedAt: "2026-08-12T01:00:00Z", schedules: [suspendedSchedule], buses: [
                RemoteTrip(id: "suspended-bus", routeId: "station-mansion", scheduleId: "suspended", stops: [
                    RemoteStopTime(stopId: "station", name: "海浜幕張駅", time: "11:00"),
                    RemoteStopTime(stopId: "mansion", name: "コロンブスシティ", time: "11:08")
                ], note: nil)
            ])
        let inactiveStationYokado = TimetableSnapshot(
            schemaVersion: 1, routeId: "station-yokado", version: 1,
            updatedAt: "2026-08-12T01:00:00Z", schedules: [expiredSchedule], buses: [yokadoTrip])
        let inactiveService = BusSchedule.recommendation(
            at: weekdayMorning, location: atStation, preferredPartner: .station,
            calendar: calendar, snapshots: [
                "station-mansion": inactiveStationMansion,
                "station-yokado": inactiveStationYokado
            ])
        #expect(inactiveService.route == .mansionToStation)
        #expect(inactiveService.source == .timeOfDay)
    }

    /// ウィジェットの経路選びが、同じ時刻表・場所・時刻でアプリの画面と一致することを確かめます。
    @Test @MainActor func widgetChoosesTheSameRouteAsTheApp() async throws {
        let calendar = AppCalendar.japan
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let snapshots = try await repository(cacheStore: store).refresh(force: true)
        for partner in [BusStop.station, .yokado] {
            // 平日と土曜の運行日を、午前4時から翌4時まで30分ごとに比べます。
            for day in [12, 15] {
                for step in 8..<56 {
                    let start = calendar.date(from: DateComponents(year: 2026, month: 8, day: day))!
                    let date = start.addingTimeInterval(Double(step) * 1_800)
                    let defaults = UserDefaults(suiteName: "WidgetRouteParityTests")!
                    defaults.removePersistentDomain(forName: "WidgetRouteParityTests")
                    defaults.set(partner.rawValue, forKey: "preferredPartnerStop")
                    let model = HomeViewModel(nowProvider: { date }, defaults: defaults, timetableRepository: repository(cacheStore: store))
                    #expect(model.hasTimetableData)
                    model.setAutomaticUpdatesActive(false)
                    for stop in BusStop.allCases {
                        model.updateOriginForCurrentLocation(stop.location, at: date)
                        let widget = BusSchedule.recommendation(
                            at: date, location: stop.location, preferredPartner: partner,
                            calendar: calendar, snapshots: snapshots)
                        #expect(widget.route == model.selectedRoute, "\(date) \(stop) \(partner)")
                    }
                    model.applyRouteFromTimeOfDay(at: date)
                    let widget = BusSchedule.recommendation(
                        at: date, location: nil, preferredPartner: partner,
                        calendar: calendar, snapshots: snapshots)
                    #expect(widget.route == model.selectedRoute, "\(date) \(partner)")
                }
            }
        }
    }

    /// 先の時刻の表示も、その時刻に選び直した結果と一致することを確かめます。
    @Test func plannedDeparturesMatchAFreshChoiceAtEachMinute() async throws {
        let calendar = AppCalendar.japan
        let snapshots = try await repository().refresh(force: true)
        for hour in [7, 11, 20, 27] {
            let start = calendar.date(from: DateComponents(year: 2026, month: 8, day: 12))!
                .addingTimeInterval(Double(hour) * 3_600 + 20)
            let dates = (0..<120).map { start.addingTimeInterval(Double($0) * 60) }
            for location in [BusStop.mansion.location, BusStop.station.location, nil] {
                let plans = BusSchedule.plannedDepartures(
                    at: dates, location: location, preferredPartner: .yokado, manualRoute: nil,
                    limit: 2, calendar: calendar, snapshots: snapshots)
                #expect(plans.map(\.date) == dates)
                for plan in plans {
                    let fresh = BusSchedule.recommendation(
                        at: plan.date, location: location, preferredPartner: .yokado,
                        calendar: calendar, snapshots: snapshots)
                    #expect(plan.recommendation == fresh, "\(plan.date)")
                    #expect(plan.departures == BusSchedule.upcomingDepartures(
                        on: fresh.route, from: plan.date, limit: 2, calendar: calendar,
                        snapshot: snapshots[fresh.route.timetableID]))
                }
            }
        }
    }

    private func temporaryCache() -> TimetableCacheStore {
        TimetableCacheStore(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("TimetableTests-" + UUID().uuidString).appendingPathComponent("cache.json"))
    }

    @Test @MainActor func cachedAPIChangesDisplayImmediatelyAfterRestartWithoutNetwork() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let first = repository(cacheStore: store)
        _ = try await first.refresh(force: true)
        TimetableURLProtocol.state.changed = true
        let changed = try await first.refresh(force: true)
        #expect(await first.info().didUpdate)
        let restored = repository(cacheStore: store)
        #expect(restored.initialCache?.snapshots["mansion-station"]?.version == 2)
        let date = AppCalendar.japan.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 10))!
        let defaults = UserDefaults(suiteName: "TimetableCacheTests")!
        defaults.removePersistentDomain(forName: "TimetableCacheTests")
        defer { defaults.removePersistentDomain(forName: "TimetableCacheTests") }
        let model = HomeViewModel(nowProvider: { date }, defaults: defaults, timetableRepository: restored)
        #expect(model.currentFullTimetable.count == changed["mansion-station"]!.buses.count)
        #expect(model.currentFullTimetable.contains { $0.note == "API updated" })
        #expect(TimetableURLProtocol.state.requests.isEmpty)
        await restored.setConnection(online: false)
        await model.refreshTimetables(force: true)
        #expect(model.timetableSyncInfo.connection == .offline)
        #expect(model.timetableSyncInfo.hasCache)
        #expect(TimetableURLProtocol.state.requests.isEmpty)
    }

    @Test func connectionFailurePreservesSavedDataAndRecoveryUsesDelta() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        _ = try await repository(cacheStore: store).refresh(force: true)
        let original = try Data(contentsOf: store.url)
        let restored = repository(cacheStore: store)
        TimetableURLProtocol.state.offline = true
        await #expect(throws: URLError.self) { try await restored.refresh(force: true) }
        #expect(await restored.info().connection == .offline)
        #expect(try Data(contentsOf: store.url) == original)
        TimetableURLProtocol.state.offline = false
        TimetableURLProtocol.state.changed = true
        await restored.setConnection(online: true)
        let updated = try await restored.refresh(force: true)
        #expect(updated["mansion-station"]?.version == 2)
        #expect(TimetableURLProtocol.state.requests.last?.url?.query == "since_version=1")
        #expect(store.load(endpoint: URL(string: "https://timetable.test/api/v1")!)?.snapshots["mansion-station"]?.version == 2)
    }

    @Test(arguments: [
        (URLError.Code.notConnectedToInternet, TimetableConnectionState.offline),
        (.networkConnectionLost, .offline), (.dataNotAllowed, .offline),
        (.internationalRoamingOff, .offline), (.callIsActive, .offline),
        (.timedOut, .unavailable), (.cannotFindHost, .unavailable)
    ])
    func connectionErrorsAreClassified(code: URLError.Code, expected: TimetableConnectionState) async throws {
        let repo = repository()
        TimetableURLProtocol.state.failure = code
        await #expect(throws: URLError.self) { try await repo.refresh(force: true) }
        #expect(await repo.info().connection == expected)
    }

    @Test func cacheFromAnotherEndpointIsNotReportedAsSaved() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        _ = try await repository(cacheStore: store).refresh(force: true)
        let moved = TimetableRepository(baseURL: URL(string: "https://another.test/api/v1")!,
                                        cacheStore: store, initiallyOnline: false)
        #expect(moved.initialCache == nil)
        #expect(await moved.info().hasCache == false)
        #expect(await moved.info().verifiedAt == nil)
        #expect(try await moved.refresh().isEmpty)
    }

    /// 1経路の取得に失敗しても、ほかの経路の更新は保存され、次の自動確認で残りだけを取り直します。
    @Test @MainActor func partialFailureKeepsUpdatedRoutesAndRetriesOnlyTheRest() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let now = Date(timeIntervalSince1970: 1786496400)
        let first = repository(cacheStore: store, now: now)
        var older = try await first.refresh(force: true)
        // もう1経路も古い版にして、2経路の更新が必要な状態を作ります。
        let other = try #require(older["station-mansion"])
        older["station-mansion"] = TimetableSnapshot(schemaVersion: 1, routeId: other.routeId, version: 9,
            updatedAt: other.updatedAt, schedules: other.schedules, buses: other.buses)
        try store.save(TimetableCache(formatVersion: 1, endpoint: "https://timetable.test/api/v1", snapshots: older,
                                      catalogETag: "\"catalog-1\"", verifiedAt: now, sourceRevisionDatesChecked: true))

        let repo = repository(cacheStore: store, now: now.addingTimeInterval(60))
        let stub = TimetableURLProtocol.state
        stub.changed = true
        stub.failure = .networkConnectionLost
        stub.failingRoutes = ["station-mansion"]
        let defaults = UserDefaults(suiteName: "PartialTimetableRefresh-" + UUID().uuidString)!
        let model = HomeViewModel(defaults: defaults, timetableRepository: repo)
        await model.refreshTimetables(force: true)
        #expect(model.timetableSnapshots["mansion-station"]?.version == 2)
        #expect(model.timetableSnapshots["station-mansion"]?.version == 9)
        #expect(model.manualTimetableRefreshNotice == nil)
        #expect(model.timetableSyncInfo.connection == .offline)
        #expect(model.timetableSyncInfo.verifiedAt == now)
        let saved = try #require(store.load())
        #expect(saved.snapshots["mansion-station"]?.version == 2)
        #expect(saved.catalogETag == nil)
        #expect(saved.verifiedAt == now)

        // 再起動後の自動確認でも、6時間を待たずに残りの経路だけを取得します。
        let restarted = repository(cacheStore: store, now: now.addingTimeInterval(120))
        stub.changed = true
        let recovered = try await restarted.refresh()
        #expect(recovered["station-mansion"]?.version == 1)
        #expect(stub.requests.map { $0.url!.path } == ["/api/v1/routes", "/api/v1/timetables/station-mansion"])
        #expect(await restarted.info().connection == .current)
        #expect(store.load()?.hasPendingRoutes == nil)
        #expect(store.load()?.catalogETag == "\"catalog-2\"")
        _ = try await restarted.refresh()
        #expect(stub.requests.count == 2)
    }

    @Test func firstDownloadWaitsForEveryRoute() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let repo = repository(cacheStore: store)
        TimetableURLProtocol.state.failure = .timedOut
        TimetableURLProtocol.state.failingRoutes = ["station-mansion"]
        await #expect(throws: URLError.self) { try await repo.refresh() }
        #expect(store.load() == nil)
        #expect(await repo.info().hasCache == false)
        #expect(await repo.info().connection == .unavailable)
        TimetableURLProtocol.state.failure = nil
        #expect(try await repo.refresh().count == 5)
    }

    @Test func brokenCacheTriggersFullRefetchAndReplacement() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        _ = try await repository(cacheStore: store).refresh(force: true)
        try Data("{corrupted".utf8).write(to: store.url)
        let restored = repository(cacheStore: store)
        #expect(restored.initialCache == nil)
        let loaded = try await restored.refresh(force: true)
        #expect(loaded.count == 5)
        #expect(TimetableURLProtocol.state.requests.count == 6)
        #expect(TimetableURLProtocol.state.requests.allSatisfy { $0.url?.query == nil })
        #expect(store.load(endpoint: URL(string: "https://timetable.test/api/v1")!) != nil)
        #expect(store.load(endpoint: URL(string: "https://another.test/api/v1")!) == nil)
    }

    @Test func invalidUpdateDoesNotPoisonCacheOrAdvanceVersion() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let repo = repository(cacheStore: store)
        _ = try await repo.refresh(force: true)
        let original = try Data(contentsOf: store.url)
        TimetableURLProtocol.state.changed = true
        TimetableURLProtocol.state.invalid = true
        await #expect(throws: TimetableAPIError.self) { try await repo.refresh(force: true) }
        #expect(await repo.info().connection == .unavailable)
        #expect(try Data(contentsOf: store.url) == original)
        TimetableURLProtocol.state.invalid = false
        let recovered = try await repo.refresh(force: true)
        #expect(recovered["mansion-station"]?.version == 2)
        #expect(TimetableURLProtocol.state.requests.last?.url?.query == "since_version=1")
    }

    @Test func unchangedServerRefreshesFreshnessAndPersistsETag() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let before = Date(timeIntervalSince1970: 1786496400)
        _ = try await repository(cacheStore: store, now: before).refresh(force: true)
        let after = before.addingTimeInterval(4 * 24 * 60 * 60)
        let restored = repository(cacheStore: store, now: after)
        let stale = await restored.info()
        #expect(stale.isStale(at: before.addingTimeInterval(3 * 24 * 60 * 60)))
        #expect(!stale.isStale(at: before.addingTimeInterval(3 * 24 * 60 * 60 - 1)))
        _ = try await restored.refresh(force: true)
        #expect(TimetableURLProtocol.state.requests.count == 1)
        #expect(TimetableURLProtocol.state.requests.first?.value(forHTTPHeaderField: "If-None-Match") == "\"catalog-1\"")
        #expect(await restored.info().verifiedAt == after)
        #expect(await restored.info().isStale(at: after) == false)
        #expect(store.load(endpoint: URL(string: "https://timetable.test/api/v1")!)?.verifiedAt == after)
    }

    @Test func mismatchedSnapshotVersionDoesNotAdvanceETagOrVerifiedAtAndRecoversOnRetry() async throws {
        let store = temporaryCache()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        let initialTime = Date(timeIntervalSince1970: 1786496400)
        final class LockedClock: @unchecked Sendable {
            private let lock = NSLock()
            private var value: Date
            init(_ value: Date) { self.value = value }
            func now() -> Date { lock.withLock { value } }
            func set(_ newValue: Date) { lock.withLock { value = newValue } }
        }
        let clock = LockedClock(initialTime)
        TimetableURLProtocol.state.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TimetableURLProtocol.self]
        let repo = TimetableRepository(
            baseURL: URL(string: "https://timetable.test/api/v1")!,
            session: URLSession(configuration: config),
            cacheStore: store,
            nowProvider: { clock.now() }
        )

        _ = try await repo.refresh()
        let savedV1 = try #require(store.load())
        #expect(savedV1.catalogETag == "\"catalog-1\"")
        #expect(savedV1.verifiedAt == initialTime)

        // Advance past the 6-hour cooldown; catalog reports v2 while delta/full returns stale v1.
        let retryTime = initialTime.addingTimeInterval(6 * 60 * 60 + 60)
        clock.set(retryTime)
        TimetableURLProtocol.state.changed = true
        TimetableURLProtocol.state.staleRouteVersion = 1

        await #expect(throws: TimetableAPIError.self) {
            _ = try await repo.refresh(force: false)
        }
        #expect(await repo.info().connection == .unavailable)
        #expect(await repo.info().verifiedAt == initialTime)
        let afterMismatch = try #require(store.load())
        #expect(afterMismatch.catalogETag == "\"catalog-1\"")
        #expect(afterMismatch.verifiedAt == initialTime)
        #expect(afterMismatch.snapshots["mansion-station"]?.version == 1)

        // Because verifiedAt and catalogETag were not advanced, the next automatic refresh retries immediately without getting stuck on 304.
        let recoveredTime = retryTime.addingTimeInterval(30)
        clock.set(recoveredTime)
        TimetableURLProtocol.state.staleRouteVersion = nil
        let recovered = try await repo.refresh(force: false)
        #expect(recovered["mansion-station"]?.version == 2)
        #expect(recovered["mansion-station"]?.buses.contains { $0.note == "API updated" } == true)
        #expect(await repo.info().connection == .current)
        #expect(await repo.info().verifiedAt == recoveredTime)
        let savedV2 = try #require(store.load())
        #expect(savedV2.catalogETag == "\"catalog-2\"")
        #expect(savedV2.verifiedAt == recoveredTime)

        // Initial cold download with a mismatched full timetable version also rejects without persisting ETag or verifiedAt.
        let coldStore = temporaryCache()
        defer { try? FileManager.default.removeItem(at: coldStore.url.deletingLastPathComponent()) }
        let coldRepo = TimetableRepository(
            baseURL: URL(string: "https://timetable.test/api/v1")!,
            session: URLSession(configuration: config),
            cacheStore: coldStore,
            nowProvider: { recoveredTime }
        )
        TimetableURLProtocol.state.staleRouteVersion = 1
        await #expect(throws: TimetableAPIError.self) {
            _ = try await coldRepo.refresh(force: false)
        }
        #expect(coldStore.load() == nil)
        #expect(await coldRepo.info().verifiedAt == nil)
    }

    @Test @MainActor func networkReturnAutomaticallySynchronizesViewModel() async throws {
        var continuation: AsyncStream<Bool>.Continuation!
        let stream = AsyncStream<Bool> { continuation = $0 }
        let repo = repository(connectionStream: stream)
        let date = AppCalendar.japan.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 10))!
        let defaults = UserDefaults(suiteName: "TimetableConnectionTests")!
        defaults.removePersistentDomain(forName: "TimetableConnectionTests")
        defer { defaults.removePersistentDomain(forName: "TimetableConnectionTests") }
        let model = HomeViewModel(nowProvider: { date }, defaults: defaults, timetableRepository: repo)
        let watcher = Task { await model.watchTimetableConnectivity() }
        defer { watcher.cancel(); continuation.finish() }
        continuation.yield(false)
        for _ in 0..<500 {
            if model.timetableSyncInfo.connection == .offline { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(model.timetableSyncInfo.connection == .offline)
        #expect(TimetableURLProtocol.state.requests.isEmpty)
        continuation.yield(true)
        for _ in 0..<500 {
            if model.timetableSyncInfo.connection == .current { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(model.timetableSyncInfo.connection == .current)
        #expect(TimetableURLProtocol.state.requests.count == 6)
    }

}
