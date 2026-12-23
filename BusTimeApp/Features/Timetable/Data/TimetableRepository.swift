import Foundation
import Network

struct RemoteStopTime: Codable, Sendable {
    let stopId: String
    let name: String
    let time: String
}

struct RemoteTrip: Codable, Sendable {
    let id: String
    let routeId: String
    let scheduleId: String
    let stops: [RemoteStopTime]
    let note: String?

    var bus: Bus {
        let displayedNote: String?
        let normalized = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch normalized {
        case "お買い物便": displayedNote = L10n.BusNote.shopping
        case "ヨーカドー経由": displayedNote = L10n.BusNote.viaYokado
        case "海浜幕張駅経由": displayedNote = L10n.BusNote.viaStation
        default: displayedNote = note
        }
        var bus = Bus(stops: stops.map { BusStopTime(name: $0.name, time: $0.time) }, note: displayedNote)
        bus.viaYokado = normalized == "ヨーカドー経由" ||
            stops.dropFirst().dropLast().contains { $0.stopId == BusStop.yokado.identifier }
        bus.shopping = normalized == "お買い物便"
        bus.tripID = id
        return bus
    }
}

struct RemoteSchedule: Codable, Sendable {
    let id: String
    let routeId: String
    let kind: String
    let serviceDate: String?
    let validFrom: String?
    let validUntil: String?
    let isSuspended: Bool
    let priority: Int
}

struct TimetableSnapshot: Codable, Sendable {
    let schemaVersion: Int
    let routeId: String
    let version: Int
    let updatedAt: String
    var schedules: [RemoteSchedule]
    var buses: [RemoteTrip]
    var routeName: String? = nil
    var sourceRevisedOn: String? = nil

    var sourceRevisionDate: Date? {
        let format = Date.ISO8601FormatStyle(timeZone: AppCalendar.timeZone).year().month().day()
        guard let sourceRevisedOn, let date = try? format.parse(sourceRevisedOn),
              format.format(date) == sourceRevisedOn else { return nil }
        return date
    }

    func schedule(on date: Date, calendar: Calendar = AppCalendar.japan) -> RemoteSchedule? {
        let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        let key = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let kind: String
        if parts.weekday == 1 || parts.weekday == 7 { kind = "weekend" }
        else { kind = BusServiceCalendar.isServiceDay(date, calendar: calendar) ? "weekday" : "holiday" }
        return schedules.filter {
            ($0.validFrom == nil || $0.validFrom! <= key) && ($0.validUntil == nil || $0.validUntil! >= key)
            && ($0.kind == "special" ? $0.serviceDate == key : $0.kind == kind)
        }.sorted {
            if ($0.kind == "special") != ($1.kind == "special") { return $0.kind == "special" }
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            return $0.id < $1.id
        }.first
    }

    func timetable(on date: Date, calendar: Calendar = AppCalendar.japan) -> [Bus] {
        guard let schedule = schedule(on: date, calendar: calendar), !schedule.isSuspended else { return [] }
        let serviceDay = BusNotificationTimeCalculator.serviceDayBoundary(on: date, calendar: calendar) ?? date
        return buses.filter { $0.scheduleId == schedule.id }.map {
            var bus = $0.bus
            bus.scheduledServiceDate = serviceDay
            return bus
        }.sorted {
            Self.minutes($0.departure) < Self.minutes($1.departure)
        }
    }

    static func minutes(_ time: String) -> Int {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return -1 }
        return (parts[0] + (parts[0] < 4 ? 24 : 0)) * 60 + parts[1]
    }

    func validate(expectedRoute: String, expectedVersion: Int? = nil) throws {
        guard schemaVersion == 1, version > 0, routeId == expectedRoute,
              expectedVersion == nil || version == expectedVersion,
              Set(buses.map(\.id)).count == buses.count,
              Set(schedules.map(\.id)).count == schedules.count else { throw TimetableAPIError.invalidData }
        for schedule in schedules {
            guard schedule.routeId == routeId, ["weekday", "weekend", "holiday", "special"].contains(schedule.kind),
                  (schedule.kind == "special") == (schedule.serviceDate != nil) else { throw TimetableAPIError.invalidData }
        }
        let endpoints = routeId.split(separator: "-").map(String.init)
        for trip in buses {
            let times = trip.stops.map { Self.minutes($0.time) }
            guard trip.routeId == routeId, schedules.contains(where: { $0.id == trip.scheduleId }),
                  trip.stops.count >= 2, endpoints.count == 2,
                  trip.stops.first?.stopId == endpoints[0], trip.stops.last?.stopId == endpoints[1],
                  !times.contains(-1), zip(times, times.dropFirst()).allSatisfy({ $0 < $1 }) else {
                throw TimetableAPIError.invalidData
            }
        }
    }
}

private struct ClosurePeriod: Decodable, Sendable {
    let from: String
    let to: String

    static func days(_ periods: [Self]) throws -> [String] {
        let format = Date.ISO8601FormatStyle(timeZone: AppCalendar.timeZone).year().month().day()
        var days = [String]()
        for period in periods {
            guard var day = try? format.parse(period.from), format.format(day) == period.from,
                  let end = try? format.parse(period.to), format.format(end) == period.to,
                  day <= end, (days.last ?? "") < period.from else { throw TimetableAPIError.invalidData }
            while day <= end {
                guard days.count < 366 else { throw TimetableAPIError.invalidData }
                days.append(format.format(day))
                if day == end { break }
                guard let next = AppCalendar.japan.date(byAdding: .day, value: 1, to: day) else {
                    throw TimetableAPIError.invalidData
                }
                day = next
            }
        }
        return days
    }

    static func schedules(route: String, days: [String]) -> [RemoteSchedule] {
        func rule(_ kind: String, date: String? = nil) -> RemoteSchedule {
            RemoteSchedule(id: route + "-" + kind + (date.map { "-" + $0 } ?? ""),
                           routeId: route, kind: kind, serviceDate: date, validFrom: nil, validUntil: nil,
                           isSuspended: kind != "weekday", priority: date == nil ? 0 : 10)
        }
        return days.map { rule("special", date: $0) } + [rule("holiday"), rule("weekday"), rule("weekend")]
    }
}

private struct TimetableCatalog: Decodable, Sendable {
    struct Route: Decodable, Sendable {
        let id: String
        let version: Int
        let sourceRevisedOn: String?
        let tripVersion: Int?
        let updatedAt: String?
    }
    let schemaVersion: Int
    let routes: [Route]
    let closures: [ClosurePeriod]?
    let calendarVersion: Int?
}

private struct TimetableDelta: Decodable {
    let schemaVersion: Int
    let routeId: String
    let version: Int
    let updatedAt: String
    let schedules: [RemoteSchedule]
    let upserts: [RemoteTrip]
    let deletedIds: [String]
    let routeName: String?
    let sourceRevisedOn: String?

    func applying(to previous: TimetableSnapshot) throws -> TimetableSnapshot {
        guard routeId == previous.routeId, version >= previous.version,
              Set(upserts.map(\.id)).isDisjoint(with: deletedIds) else { throw TimetableAPIError.invalidData }
        var trips = Dictionary(uniqueKeysWithValues: previous.buses.map { ($0.id, $0) })
        for id in deletedIds { trips.removeValue(forKey: id) }
        for trip in upserts { trips[trip.id] = trip }
        return TimetableSnapshot(schemaVersion: schemaVersion, routeId: routeId, version: version,
                                 updatedAt: updatedAt, schedules: schedules, buses: Array(trips.values),
                                 routeName: routeName ?? previous.routeName, sourceRevisedOn: sourceRevisedOn)
    }
}

enum TimetableAPIError: Error { case invalidData, status(Int) }

enum TimetableRefreshOutcome: Equatable, Sendable {
    case downloaded, updated, unchanged
}

/// Uses public read endpoints only; administrator credentials never enter the app.
actor TimetableRepository {
    struct RefreshResult: Sendable {
        let snapshots: [String: TimetableSnapshot]
        /// 通信を省いたときと、一部の経路しか更新できなかったときはnilです。
        let outcome: TimetableRefreshOutcome?
    }

    private let baseURL: URL
    private let session: URLSession
    private var snapshots: [String: TimetableSnapshot] = [:]
    private var catalogETag: String?
    private var needsLegacyCatalogRefresh: Bool
    /// 前回の更新で取得できなかった経路が残っているかどうかです。残っている間は6時間を待たずに再確認します。
    private var hasPendingRoutes: Bool
    private let cacheStore: TimetableCacheStore?
    private let nowProvider: @Sendable () -> Date
    private var inFlight: Task<RefreshResult, Error>?
    private var isOnline = true
    private var syncInfo: TimetableSyncInfo
    private let pathMonitor: NWPathMonitor?
    nonisolated let connectionUpdates: AsyncStream<Bool>
    nonisolated let initialCache: TimetableCache?

    /// 画面とバックグラウンドの確認で共有します。
    /// 別々に持つと、画面側に残った古い時刻表で、更新した通知を元の時刻へ戻してしまうためです。
    static let shared: TimetableRepository? = configured

    /// 自動で更新を確認する間隔です。
    static let automaticRefreshInterval: TimeInterval = 6 * 60 * 60

    static var configured: TimetableRepository? {
        var endpoint = Bundle.main.object(forInfoDictionaryKey: "TimetableAPIBaseURL") as? String
        #if DEBUG
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "TimetableAPIBaseURL"),
           ProcessInfo.processInfo.arguments.indices.contains(index + 1) {
            endpoint = ProcessInfo.processInfo.arguments[index + 1]
        } else if BusSchedule.usesTestTimetable && !ProcessInfo.processInfo.arguments.contains("-UITestTimetableOffline") {
            return nil
        }
        #endif
        guard let endpoint, let url = URL(string: endpoint), url.host != nil else { return nil }
        #if DEBUG
        guard url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1"].contains(url.host!)) else { return nil }
        #else
        guard url.scheme == "https" else { return nil }
        #endif
        #if DEBUG
        let offline = ProcessInfo.processInfo.arguments.contains("-UITestTimetableOffline")
        #else
        let offline = false
        #endif
        TimetableCacheStore.removeSupersededCopy()
        return TimetableRepository(baseURL: url, cacheStore: .current,
                                   nowProvider: { AppDate.now() }, monitorConnection: !offline, initiallyOnline: !offline)
    }

    init(baseURL: URL, session: URLSession = .shared, cacheStore: TimetableCacheStore? = nil,
         nowProvider: @escaping @Sendable () -> Date = { Date() }, monitorConnection: Bool = false, initiallyOnline: Bool = true,
         connectionStream: AsyncStream<Bool>? = nil) {
        self.baseURL = baseURL
        self.session = session
        self.cacheStore = cacheStore
        self.nowProvider = nowProvider
        self.isOnline = initiallyOnline
        // 別の接続先から取得した時刻表は版番号を比べられないため、保存済みとして扱いません。
        let cache = cacheStore?.load(endpoint: baseURL)
        self.initialCache = cache
        self.snapshots = cache?.snapshots ?? [:]
        // An older client could save the current ETag before it knew about posted dates.
        let needsLegacyCatalogRefresh = cache.map { storedCache in
            storedCache.sourceRevisionDatesChecked != true &&
                storedCache.snapshots.values.contains { $0.sourceRevisedOn == nil }
        } ?? false
        self.needsLegacyCatalogRefresh = needsLegacyCatalogRefresh
        self.catalogETag = needsLegacyCatalogRefresh ? nil : cache?.catalogETag
        self.hasPendingRoutes = cache?.hasPendingRoutes == true
        self.syncInfo = TimetableSyncInfo(connection: initiallyOnline ? .cached : .offline,
                                          verifiedAt: initialCache?.verifiedAt, hasCache: initialCache != nil)
        var continuation: AsyncStream<Bool>.Continuation!
        if let connectionStream { connectionUpdates = connectionStream }
        else { connectionUpdates = AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation = $0 } }
        if monitorConnection && connectionStream == nil {
            let monitor = NWPathMonitor()
            let output = continuation!
            monitor.pathUpdateHandler = { output.yield($0.status == .satisfied) }
            monitor.start(queue: DispatchQueue(label: "TimetableConnectivity"))
            pathMonitor = monitor
        } else {
            continuation?.finish()
            pathMonitor = nil
        }
    }

    deinit { pathMonitor?.cancel() }

    func setConnection(online: Bool) {
        isOnline = online
        if !online { syncInfo.connection = .offline }
    }

    func info() -> TimetableSyncInfo { syncInfo }

    /// いま保持している、検証済みの時刻表です。
    func currentSnapshots() -> [String: TimetableSnapshot] { snapshots }

    /// 進行中の更新確認を中止します。保存済みの時刻表は変わりません。
    func cancelRefresh() { inFlight?.cancel() }

    func refresh(force: Bool = false) async throws -> [String: TimetableSnapshot] {
        try await refreshWithOutcome(force: force).snapshots
    }

    func refreshWithOutcome(force: Bool) async throws -> RefreshResult {
        if let inFlight { return try await inFlight.value }
        guard isOnline else {
            syncInfo.connection = .offline
            syncInfo.didUpdate = false
            return RefreshResult(snapshots: snapshots, outcome: nil)
        }
        // Persisted verification time also throttles checks after an app restart.
        if !force, !needsLegacyCatalogRefresh, !hasPendingRoutes, !snapshots.isEmpty, let verifiedAt = syncInfo.verifiedAt {
            let age = nowProvider().timeIntervalSince(verifiedAt)
            if age >= 0 && age < Self.automaticRefreshInterval {
                syncInfo.connection = .cached
                syncInfo.didUpdate = false
                return RefreshResult(snapshots: snapshots, outcome: nil)
            }
        }
        // Bypass the cooldown once per launch, even if the first request fails.
        needsLegacyCatalogRefresh = false
        syncInfo.connection = .syncing
        syncInfo.didUpdate = false
        let task = Task {
            defer { inFlight = nil }
            do {
                return try await fetchUpdates()
            } catch {
                // Publish the failure before any caller waiting on this request resumes.
                syncInfo.connection = connectionState(after: error)
                throw error
            }
        }
        inFlight = task
        return try await task.value
    }

    private func accept(_ updated: [String: TimetableSnapshot], etag: String?, changed: Bool) throws {
        let verifiedAt = nowProvider()
        let cache = TimetableCache(formatVersion: 1, endpoint: baseURL.absoluteString,
                                  snapshots: updated, catalogETag: etag, verifiedAt: verifiedAt,
                                  sourceRevisionDatesChecked: true)
        try cacheStore?.save(cache)
        snapshots = updated
        catalogETag = etag
        hasPendingRoutes = false
        syncInfo = TimetableSyncInfo(connection: isOnline ? .current : .offline,
                                    verifiedAt: verifiedAt, hasCache: !updated.isEmpty, didUpdate: changed)
    }

    /// 更新できた経路だけを保存します。
    ///
    /// 確認時刻は進めず、ETagも消します。次の確認で必ず経路一覧を受け取り、残りの経路を取り直すためです。
    private func acceptPartially(_ updated: [String: TimetableSnapshot], failure: Error) throws {
        let verifiedAt = syncInfo.verifiedAt ?? nowProvider()
        try cacheStore?.save(TimetableCache(formatVersion: 1, endpoint: baseURL.absoluteString,
                                            snapshots: updated, catalogETag: nil, verifiedAt: verifiedAt,
                                            sourceRevisionDatesChecked: true, hasPendingRoutes: true))
        snapshots = updated
        catalogETag = nil
        hasPendingRoutes = true
        syncInfo = TimetableSyncInfo(connection: connectionState(after: failure),
                                    verifiedAt: verifiedAt, hasCache: true, didUpdate: true)
    }

    private func connectionState(after error: Error) -> TimetableConnectionState {
        !isOnline || Self.isOffline(error) ? .offline : .unavailable
    }

    /// 端末側の回線が原因の失敗かどうかです。タイムアウトなど、サーバー側と区別できないものは含めません。
    private static func isOffline(_ error: Error) -> Bool {
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
             .internationalRoamingOff, .callIsActive: true
        default: false
        }
    }

    private func fetchUpdates() async throws -> RefreshResult {
        var request = URLRequest(url: baseURL.appendingPathComponent("routes"), cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 15
        request.setValue(catalogETag, forHTTPHeaderField: "If-None-Match")
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw TimetableAPIError.invalidData }
        if response.statusCode == 304 {
            guard !snapshots.isEmpty else { throw TimetableAPIError.invalidData }
            try accept(snapshots, etag: catalogETag, changed: false)
            return RefreshResult(snapshots: snapshots, outcome: .unchanged)
        }
        guard response.statusCode == 200 else { throw TimetableAPIError.status(response.statusCode) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let catalog = try decoder.decode(TimetableCatalog.self, from: data)
        let knownRoutes = BusRoute.allCases.map(\.timetableID)
        let catalogRoutes = catalog.routes.filter { knownRoutes.contains($0.id) }
        guard catalog.schemaVersion == 1,
              catalogRoutes.count == knownRoutes.count,
              Set(catalogRoutes.map(\.id)) == Set(knownRoutes),
              catalogRoutes.allSatisfy({ $0.version > 0 }) else {
            throw TimetableAPIError.invalidData
        }
        let days = try catalog.closures.map(ClosurePeriod.days)
        if let calendarVersion = catalog.calendarVersion {
            guard days != nil, calendarVersion > 0, catalog.routes.allSatisfy({ route in
                guard let tripVersion = route.tripVersion, tripVersion > 0 else { return false }
                return max(tripVersion, calendarVersion) == route.version
            }) else { throw TimetableAPIError.invalidData }
        } else if days != nil {
            throw TimetableAPIError.invalidData
        }
        // 経路ごとに並行して取得し、1経路の失敗でほかの経路の更新まで捨てないようにします。
        let known = snapshots
        let results = await withTaskGroup(of: (String, Result<TimetableSnapshot, Error>).self) { group in
            for route in catalogRoutes {
                group.addTask {
                    do {
                        return (route.id, .success(try await self.latestSnapshot(
                            for: route, previous: known[route.id], closureDays: days)))
                    } catch {
                        return (route.id, .failure(error))
                    }
                }
            }
            var results: [String: Result<TimetableSnapshot, Error>] = [:]
            for await (id, result) in group { results[id] = result }
            return results
        }
        var updated = snapshots
        var failures: [Error] = []
        for id in knownRoutes {
            switch results[id] {
            case .success(let snapshot): updated[id] = snapshot
            case .failure(let error): failures.append(error)
            case nil: failures.append(TimetableAPIError.invalidData)
            }
        }
        let changed = updated.contains { route, snapshot in
            snapshots[route]?.version != snapshot.version ||
                snapshots[route]?.sourceRevisedOn != snapshot.sourceRevisedOn
        }
        if let failure = failures.first(where: Self.isOffline) ?? failures.first {
            // 初回は全経路がそろうまで保存しません。欠けた経路を「便なし」と見せないためです。
            guard changed, Set(knownRoutes).isSubset(of: updated.keys) else { throw failure }
            try acceptPartially(updated, failure: failure)
            return RefreshResult(snapshots: snapshots, outcome: nil)
        }
        let outcome: TimetableRefreshOutcome = snapshots.isEmpty ? .downloaded : changed ? .updated : .unchanged
        try accept(updated, etag: response.value(forHTTPHeaderField: "ETag"), changed: outcome == .updated)
        return RefreshResult(snapshots: snapshots, outcome: outcome)
    }

    /// 1経路分の最新の時刻表です。版が同じなら通信せず、変わっていれば差分か全件を取得して検証します。
    private func latestSnapshot(for route: TimetableCatalog.Route, previous: TimetableSnapshot?,
                                closureDays days: [String]?) async throws -> TimetableSnapshot {
        if var cached = previous, cached.version == route.version {
            if cached.sourceRevisedOn == nil, let date = route.sourceRevisedOn {
                cached.sourceRevisedOn = date
                if cached.sourceRevisionDate == nil { cached.sourceRevisedOn = nil }
            }
            return cached
        }
        if let days {
            guard let version = route.tripVersion,
                  let timestamp = route.updatedAt else { throw TimetableAPIError.invalidData }
            if let previous, previous.version >= version, previous.version < route.version {
                let refreshed = TimetableSnapshot(schemaVersion: 1, routeId: route.id, version: route.version,
                    updatedAt: timestamp, schedules: ClosurePeriod.schedules(route: route.id, days: days),
                    buses: previous.buses, routeName: previous.routeName, sourceRevisedOn: route.sourceRevisedOn)
                try refreshed.validate(expectedRoute: route.id, expectedVersion: route.version)
                return refreshed
            }
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let endpoint = days == nil ? "timetables" : "trips"
        let url = baseURL.appendingPathComponent(endpoint).appendingPathComponent(route.id)
        var snapshot: TimetableSnapshot
        if let previous, previous.version < route.version,
           var delta = URLComponents(url: url.appendingPathComponent("changes"), resolvingAgainstBaseURL: false) {
            delta.queryItems = [URLQueryItem(name: "since_version", value: String(previous.version))]
            guard let deltaURL = delta.url else { throw TimetableAPIError.invalidData }
            let (body, status) = try await requestTimetable(deltaURL)
            if status == 422 || status == 404 {
                let (full, fullStatus) = try await requestTimetable(url)
                guard fullStatus == 200 else { throw TimetableAPIError.status(fullStatus) }
                snapshot = try decoder.decode(TimetableSnapshot.self, from: full)
            } else {
                guard status == 200 else { throw TimetableAPIError.status(status) }
                snapshot = try decoder.decode(TimetableDelta.self, from: body).applying(to: previous)
            }
        } else {
            let (body, status) = try await requestTimetable(url)
            guard status == 200 else { throw TimetableAPIError.status(status) }
            snapshot = try decoder.decode(TimetableSnapshot.self, from: body)
        }
        if let days { snapshot.schedules = ClosurePeriod.schedules(route: route.id, days: days) }
        // Catalog and timetable responses can expire at different times in the edge cache.
        try snapshot.validate(expectedRoute: route.id, expectedVersion: route.version)
        return snapshot
    }

    private func requestTimetable(_ url: URL) async throws -> (Data, Int) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw TimetableAPIError.invalidData }
        return (data, response.statusCode)
    }
}
