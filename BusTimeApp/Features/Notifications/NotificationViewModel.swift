import Combine
import Foundation
import UIKit
@preconcurrency import UserNotifications

/// 通知の登録先です。テストではiOSの通知センターの代わりを渡します。
@MainActor
protocol BusNotificationCenter: AnyObject, Sendable {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization() async throws -> Bool
    func pendingIdentifiers() async -> Set<String>
    func pendingCalendarDates() async -> [String: Date]
    func add(_ request: UNNotificationRequest) async throws
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
}

extension UNUserNotificationCenter: BusNotificationCenter {
    func authorizationStatus() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            getNotificationSettings { continuation.resume(returning: $0.authorizationStatus) }
        }
    }

    func requestAuthorization() async throws -> Bool {
        try await requestAuthorization(options: [.alert, .sound, .badge])
    }

    func pendingCalendarDates() async -> [String: Date] {
        await withCheckedContinuation { continuation in
            getPendingNotificationRequests { requests in
                var dates: [String: Date] = [:]
                for request in requests {
                    let trigger = request.trigger as? UNCalendarNotificationTrigger
                    dates[request.identifier] = trigger?.nextTriggerDate()
                }
                continuation.resume(returning: dates)
            }
        }
    }

    func pendingIdentifiers() async -> Set<String> {
        await withCheckedContinuation { continuation in
            getPendingNotificationRequests { continuation.resume(returning: Set($0.map(\.identifier))) }
        }
    }
}

@MainActor
final class NotificationViewModel: ObservableObject {
    static let shared = NotificationViewModel()
    @Published private(set) var scheduledNotifications: [ScheduledBusNotification] = []
    @Published private(set) var permissionStatus: BusNotificationPermission = .notDetermined

    /// 時刻表の変更で通知を動かした・取り消したときに、画面で伝える文です。
    @Published private(set) var timetableChangeMessage: String?

    /// 運休の前日に知らせるかどうかです。希望した人にだけ届けるため、最初はオフです。
    @Published private(set) var wantsClosureNotice: Bool

    /// 運行のある平日に毎回知らせる便です。
    @Published private(set) var routineNotices: [RoutineBusNotice] = []
    /// いつもの便のうち、実際に登録できている通知です。日付の早い順です。
    @Published private(set) var routineAlerts: [RoutineAlert] = []

    /// 希望した時刻と実際の予約が一致しなかった便です。
    @Published private(set) var unconfirmedRoutineIDs: Set<UUID> = []

    /// iOSが保留できる通知の上限です。超えた分は何も知らされずに失われます。
    static let maximumPendingNotifications = 64
    /// この秒数以内に鳴る通知は、照合中に鳴って一覧との差が出ても登録し直しません。
    private static let imminentAlertMargin: TimeInterval = 60
    /// 変更のお知らせに並べる件数の上限です。
    private static let maximumListedChanges = 5
    /// いつもの便の通知を、全体で何件先まで登録するかです。
    /// 1便なら約1か月、4便なら約1週間分で、便ごとの通知を設定する余地も残します。
    static let maximumRoutineAlerts = 20

    private let center: any BusNotificationCenter
    private let defaults: UserDefaults
    private let calendar: Calendar
    /// 通知時刻を過ぎた個別予約は一覧に出さず、発車まで同じ日の定期通知だけを抑える。
    private var elapsedOneOffs: [ScheduledBusNotification] = []
    private let storageKey = "scheduledBusNotifications"
    private static let closureNoticeKey = "wantsClosureNotice"
    private static let routineStorageKey = "routineBusNotices"
    private static let changeMessageKey = "timetableChangeMessage"
    private let loadSnapshots: () -> [String: TimetableSnapshot]
    /// 最後に照合した時刻表です。通知を設定・解除した直後の計算にも使います。
    private var latestSnapshots: [String: TimetableSnapshot] = [:]
    /// 保存内容を読めなかったときは、登録済みの通知を不要と判断して消さないようにします。
    private var isRoutineStorageReadable = true
    /// 保存内容を読めなかったときは、OS側の通知を不要と判断して消さないようにします。
    private var isStorageReadable = true
    /// 登録と照合が同時に進むと互いの途中経過を消してしまうため、順番に実行します。
    private var lastOperation: Task<Void, Never>?

    private struct StoredNotifications: Codable {
        let version: Int
        let notifications: [ScheduledBusNotification]
    }

    private struct StoredRoutines: Codable {
        let version: Int
        let notices: [RoutineBusNotice]
    }

    init(
        center: any BusNotificationCenter = UNUserNotificationCenter.current(),
        defaults: UserDefaults = .standard,
        calendar: Calendar = AppCalendar.japan,
        loadSnapshots: @escaping () -> [String: TimetableSnapshot] = {
            TimetableCacheStore.current.load()?.snapshots ?? [:]
        }
    ) {
        self.loadSnapshots = loadSnapshots
        self.center = center
        self.defaults = defaults
        self.calendar = calendar
        wantsClosureNotice = defaults.bool(forKey: Self.closureNoticeKey)
        timetableChangeMessage = defaults.string(forKey: Self.changeMessageKey)
        loadNotifications()
        loadRoutines()
        refreshPermissionStatus()
    }

    func refresh(now: Date = AppDate.now()) {
        loadNotifications(now: now)
        refreshPermissionStatus()
    }

    /// 時刻表の変更に合わせ続ける必要がある通知を、1つでも登録しているかどうかです。
    var hasAlertsToMaintain: Bool {
        !routineNotices.isEmpty || !scheduledNotifications.isEmpty || wantsClosureNotice
    }

    func notification(for bus: Bus) -> ScheduledBusNotification? {
        guard let day = bus.scheduledServiceDate else { return nil }
        return scheduledNotifications.first { $0.busID == bus.id && $0.isOnServiceDay(day) }
    }

    /// その日に通知が鳴る便のIDです。便ごとの通知と、いつもの便の両方を含みます。
    func alertedBusIDs(on day: Date) -> Set<String> {
        Set(scheduledNotifications.filter { $0.isOnServiceDay(day) }.map(\.busID))
            .union(routineAlerts.filter { calendar.isDate($0.serviceDay, inSameDayAs: day) }.map(\.busID))
    }

    func hasAlert(for bus: Bus) -> Bool {
        bus.scheduledServiceDate.map { alertedBusIDs(on: $0).contains(bus.id) } ?? false
    }

    func scheduleNotification(
        for bus: Bus,
        routeName: String,
        minutesBefore: Int,
        now: Date = AppDate.now(),
        completion: @escaping (Result<ScheduledBusNotification, BusNotificationSchedulingError>) -> Void
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }

            let permission = await resolvePermission()
            guard permission.isAuthorized else {
                completion(.failure(.permissionDenied))
                return
            }

            enqueue { [weak self] in
                guard let self else { return }
                let result = await register(
                    bus: bus, routeName: routeName, minutesBefore: minutesBefore, now: now
                )
                announce(await updateRoutineAlerts(now: now))
                completion(result)
            }
        }
    }

    private func register(
        bus: Bus,
        routeName: String,
        minutesBefore: Int,
        now: Date
    ) async -> Result<ScheduledBusNotification, BusNotificationSchedulingError> {
        guard BusNotificationTimeCalculator.nextDepartureDate(
            for: bus.departure,
            from: now,
            calendar: calendar,
            serviceDate: bus.scheduledServiceDate
        ) != nil else {
            return .failure(.invalidDeparture)
        }

        guard let item = makeItem(
            for: bus, routeName: routeName, minutesBefore: minutesBefore, now: now, registrationID: UUID()
        ), item.notificationDate > AppDate.now() else {
            return .failure(.tooLate)
        }

        let pending = await center.pendingIdentifiers()
        guard pending.contains(item.id) || pending.count < Self.maximumPendingNotifications else {
            return .failure(.limitReached)
        }

        do {
            try await center.add(makeRequest(for: item))
            upsert(item)
            return .success(item)
        } catch {
            AppLogger.notifications.error(
                "Notification registration failed: \(error.localizedDescription, privacy: .public)"
            )
            return .failure(.registrationFailed)
        }
    }

    private func makeItem(
        for bus: Bus,
        routeName: String,
        minutesBefore: Int,
        now: Date,
        registrationID: UUID?
    ) -> ScheduledBusNotification? {
        guard let dates = BusNotificationTimeCalculator.notificationDate(
            for: bus.departure,
            minutesBefore: minutesBefore,
            from: now,
            calendar: calendar,
            serviceDate: bus.scheduledServiceDate
        ) else { return nil }
        return ScheduledBusNotification(
            id: scheduledNotifications.first {
                $0.busID == bus.id && $0.departureDate == dates.departureDate
            }?.id ?? BusNotificationIdentifier.value(for: bus.id + "-\(Int(dates.departureDate.timeIntervalSince1970))"),
            busID: bus.id,
            originName: bus.originName,
            destinationName: bus.destinationName,
            stopSummary: bus.stopSummary,
            departure: bus.departure,
            routeName: routeName,
            departureDate: dates.departureDate,
            notificationDate: dates.notificationDate,
            minutesBefore: minutesBefore,
            registrationID: registrationID,
            tripID: bus.tripID
        )
    }

    private func makeRequest(for item: ScheduledBusNotification) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = L10n.Notify.pushTitle
        content.body = L10n.Notify.pushBody(item.busDescription, item.minutesBefore)
        content.sound = .default

        var components = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: item.notificationDate
        )
        components.timeZone = calendar.timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)
    }

    @discardableResult
    private func enqueue(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let previous = lastOperation
        let task = Task { @MainActor in
            await previous?.value
            await operation()
        }
        lastOperation = task
        return task
    }

    // MARK: - 時刻表とOSの登録状態に合わせる

    /// 登録済みの通知を、最新の時刻表とOSに実際に登録されている通知へ合わせます。
    func synchronize(with snapshots: [String: TimetableSnapshot], now: Date = AppDate.now()) async {
        await enqueue { [weak self] in
            guard let self else { return }
            if !snapshots.isEmpty { latestSnapshots = snapshots }
            await updateClosureNotices(snapshots, now: now)
            var changes: [String] = []
            if isStorageReadable {
                changes = await applyTimetable(snapshots, now: now) + reconcileWithSystem(now: now)
            }
            // 便ごとの通知が決まったあとで、同じ日の同じ便へ二重に登録しないようにします。
            changes += await updateRoutineAlerts(now: now)
            announce(changes)
        }.value
    }

    // MARK: - いつもの便

    var canAddRoutine: Bool { routineNotices.count < RoutineBusNotice.maximumCount }

    func routine(for bus: Bus, routeName: String) -> RoutineBusNotice? {
        routineNotices.first { $0.matches(bus, routeName: routeName) }
    }

    func nextRoutineAlert(for notice: RoutineBusNotice) -> RoutineAlert? {
        let now = AppDate.now()
        return routineAlerts.first { $0.noticeID == notice.id && $0.notificationDate > now }
    }

    /// 通知が許可されていなくても登録は残し、許可されたあとの照合で通知を登録します。
    func setRoutine(
        for bus: Bus, routeName: String, minutesBefore: Int, now: Date = AppDate.now()
    ) async {
        _ = await resolvePermission()
        await refreshRoutineAlerts(now: now) { [weak self] in
            guard let self else { return }
            isRoutineStorageReadable = true
            if let index = routineNotices.firstIndex(where: { $0.matches(bus, routeName: routeName) }) {
                routineNotices[index].minutesBefore = minutesBefore
                // 選び直した便は、見送った日でも鳴らします。
                routineNotices[index].skippedServiceDay = nil
            } else if canAddRoutine {
                routineNotices.append(RoutineBusNotice(
                    id: UUID(), routeName: routeName, tripID: bus.tripID, departure: bus.departure,
                    stopSummary: bus.stopSummary, minutesBefore: minutesBefore
                ))
            }
        }.value
    }

    func removeRoutine(_ notice: RoutineBusNotice, now: Date = AppDate.now()) async {
        await refreshRoutineAlerts(now: now) { [weak self] in
            self?.routineNotices.removeAll { $0.id == notice.id }
        }.value
    }

    /// 見送った便がいつもの便なら、その運行日の通知だけを止めます。登録は残します。
    /// - Parameter departureDate: 見送った便の出発日時です。深夜の便は前日の運行日として扱います。
    func skipRoutine(
        routeName: String, departure: String, departureDate: Date, now: Date = AppDate.now()
    ) async {
        guard let serviceDay = BusNotificationTimeCalculator.serviceDayStart(for: departureDate),
              routineNotices.contains(where: { $0.routeName == routeName && $0.departure == departure }) else { return }
        await refreshRoutineAlerts(now: now) { [weak self] in
            guard let self else { return }
            for index in routineNotices.indices
            where routineNotices[index].routeName == routeName && routineNotices[index].departure == departure {
                routineNotices[index].skippedServiceDay = serviceDay
            }
        }.value
    }

    @discardableResult
    private func refreshRoutineAlerts(
        now: Date, applying change: @escaping @MainActor () -> Void = {}
    ) -> Task<Void, Never> {
        enqueue { [weak self] in
            guard let self else { return }
            announce(await updateRoutineAlerts(now: now, applying: change))
        }
    }

    /// いつもの便の通知を、最新の時刻表・運休日・便ごとの通知に合わせて登録し直します。
    /// - Parameter change: 登録内容への変更です。画面に途中の状態を見せないよう、次回の日時と同時に反映します。
    /// - Returns: 画面で伝える変更です。
    private func updateRoutineAlerts(
        now: Date, applying change: @MainActor () -> Void = {}
    ) async -> [String] {
        var pending = await center.pendingIdentifiers()
        let isAuthorized = Self.permissionStatus(from: await center.authorizationStatus()).isAuthorized
        change()
        guard isRoutineStorageReadable else { return [] }
        // コントロールから起動したときなど、画面での照合より前は保存済みの時刻表を使います。
        if latestSnapshots.isEmpty, !routineNotices.isEmpty { latestSnapshots = loadSnapshots() }

        var changes: [String] = []
        var alerts: [RoutineAlert] = []
        // 時刻表をまだ読めていない経路では、登録済みの通知を消しません。
        var keptPrefixes: [String] = []
        let oneOffs = scheduledNotifications + elapsedOneOffs.filter { $0.departureDate > now }
        for index in routineNotices.indices {
            var notice = routineNotices[index]
            guard let route = BusRoute(rawValue: notice.routeName),
                  let snapshot = latestSnapshots[route.timetableID] else {
                keptPrefixes.append(notice.identifierPrefix)
                continue
            }
            let previousDescription = notice.busDescription
            if notice.follow(snapshot) {
                changes.append(L10n.Notify.movedByTimetable(previousDescription, notice.departure))
            }
            let upcoming = notice.alerts(in: snapshot, now: now)
            if upcoming.isEmpty, !notice.isMissing {
                changes.append(L10n.Routine.stopped(notice.busDescription))
            }
            notice.isMissing = upcoming.isEmpty
            routineNotices[index] = notice
            // 同じ日の同じ便に個別の通知があれば、そちらだけを鳴らします。見送った日は鳴らしません。
            alerts += upcoming.filter { alert in
                !notice.isSkipped(on: alert.serviceDay) && !oneOffs.contains {
                    $0.busID == alert.busID && $0.isOnServiceDay(alert.serviceDay)
                }
            }
        }
        persistRoutines()

        alerts.sort { $0.notificationDate < $1.notificationDate }
        alerts = Array(alerts.prefix(Self.maximumRoutineAlerts))
        // 登録を待つあいだに古い時刻や未登録の警告を見せないよう、先に予定を反映し、最後に実際の予約へ直します。
        routineAlerts = isAuthorized ? alerts : []
        let wanted = Set(alerts.map(\.identifier))
        let outdated = pending.filter { id in
            id.hasPrefix(RoutineBusNotice.notificationPrefix) && !wanted.contains(id)
                && !keptPrefixes.contains(where: id.hasPrefix)
        }
        if !outdated.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: Array(outdated))
            pending.subtract(outdated)
        }

        let earliest = now.addingTimeInterval(Self.imminentAlertMargin)
        var registered: [RoutineAlert] = []
        var uncertain: [RoutineAlert] = []
        for (index, alert) in alerts.enumerated() where isAuthorized {
            let exists = pending.contains(alert.identifier)
            // 直前の予約は上書きせず、OSに残っている時刻を確認します。
            if exists && alert.notificationDate <= earliest {
                uncertain.append(alert)
                continue
            }
            guard exists || pending.count < Self.maximumPendingNotifications else {
                uncertain.append(alert)
                continue
            }
            let isLast = !alerts[(index + 1)...].contains { $0.noticeID == alert.noticeID }
            if await add(alert, isLast: isLast) {
                pending.insert(alert.identifier)
                registered.append(alert)
            } else {
                uncertain.append(alert)
            }
        }
        // 同じIDでの更新に失敗しても、変更前の予約が残っていることがあります。
        var unconfirmed: Set<UUID> = []
        if !uncertain.isEmpty {
            let dates = await center.pendingCalendarDates()
            for var alert in uncertain {
                guard let actual = dates[alert.identifier], actual > now else {
                    unconfirmed.insert(alert.noticeID)
                    continue
                }
                if actual != alert.notificationDate {
                    unconfirmed.insert(alert.noticeID)
                    alert.notificationDate = actual
                }
                registered.append(alert)
            }
            registered.sort { $0.notificationDate < $1.notificationDate }
        }
        if unconfirmed != unconfirmedRoutineIDs { unconfirmedRoutineIDs = unconfirmed }
        if registered != routineAlerts { routineAlerts = registered }
        return changes
    }

    private func add(_ alert: RoutineAlert, isLast: Bool) async -> Bool {
        let content = UNMutableNotificationContent()
        content.title = L10n.Notify.pushTitle
        content.body = L10n.Notify.pushBody(alert.busDescription, alert.minutesBefore)
        // 続きはアプリを開いたときに登録するため、最後の1件では途切れることを伝えます。
        if isLast { content.body += "\n" + L10n.Routine.lastAlert }
        content.sound = .default
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: alert.notificationDate)
        components.timeZone = calendar.timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: alert.identifier, content: content, trigger: trigger))
            return true
        } catch {
            AppLogger.notifications.error(
                "Routine alert registration failed: \(error.localizedDescription, privacy: .public)"
            )
            return false
        }
    }

    private func loadRoutines() {
        guard let data = defaults.data(forKey: Self.routineStorageKey) else { return }
        if let stored = try? JSONDecoder().decode(StoredRoutines.self, from: data), stored.version == 1 {
            routineNotices = stored.notices
        } else {
            isRoutineStorageReadable = false
            AppLogger.persistence.error("Routine storage could not be decoded")
        }
    }

    private func persistRoutines() {
        guard isRoutineStorageReadable else { return }
        do {
            let stored = StoredRoutines(version: 1, notices: routineNotices)
            defaults.set(try JSONEncoder().encode(stored), forKey: Self.routineStorageKey)
        } catch {
            AppLogger.persistence.error("Routine storage could not be encoded")
        }
    }

    // MARK: - 運休の前日のお知らせ

    /// 通知が許可されていなくても希望は残し、許可されたあとの照合で登録します。
    func setClosureNoticeEnabled(
        _ isEnabled: Bool, snapshots: [String: TimetableSnapshot], now: Date = AppDate.now()
    ) async {
        wantsClosureNotice = isEnabled
        defaults.set(isEnabled, forKey: Self.closureNoticeKey)
        if isEnabled { _ = await resolvePermission() }
        await enqueue { [weak self] in
            await self?.updateClosureNotices(snapshots, now: now)
        }.value
    }

    /// 登録済みの前日のお知らせを、最新の運休日に合わせます。
    private func updateClosureNotices(_ snapshots: [String: TimetableSnapshot], now: Date) async {
        // 時刻表をまだ読めていないときは、登録済みのお知らせを消しません。
        guard !wantsClosureNotice || !snapshots.isEmpty else { return }
        let notices = wantsClosureNotice
            ? ClosurePeriodNotice.upcoming(in: snapshots, now: now).filter { ($0.notificationDate ?? now) > now }
            : []
        var pending = await center.pendingIdentifiers()
        let wanted = Set(notices.map(\.notificationIdentifier))
        let outdated = pending.filter { $0.hasPrefix(ClosurePeriodNotice.notificationPrefix) && !wanted.contains($0) }
        if !outdated.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: Array(outdated))
            pending.subtract(outdated)
        }
        guard !notices.isEmpty,
              Self.permissionStatus(from: await center.authorizationStatus()).isAuthorized else { return }
        for notice in notices {
            // 同じ運休の期間や表示言語が変わったときは、同じIDで上書きします。
            let id = notice.notificationIdentifier
            guard pending.contains(id) || pending.count < Self.maximumPendingNotifications,
                  let date = notice.notificationDate else { continue }
            let content = UNMutableNotificationContent()
            content.title = L10n.Holiday.noticeTitle
            content.body = notice.message
            content.sound = .default
            var components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            components.timeZone = calendar.timeZone
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                pending.insert(id)
            } catch {
                AppLogger.notifications.error(
                    "Closure notice registration failed: \(error.localizedDescription, privacy: .public)"
                )
            }
        }
    }

    func clearTimetableChangeMessage() {
        timetableChangeMessage = nil
        defaults.removeObject(forKey: Self.changeMessageKey)
    }

    private func applyTimetable(_ snapshots: [String: TimetableSnapshot], now: Date) async -> [String] {
        var changes: [String] = []
        for item in scheduledNotifications where item.notificationDate > now {
            // 待っているあいだに利用者が解除した通知は扱いません。
            guard scheduledNotifications.contains(item) else { continue }
            switch item.match(in: snapshots) {
            case .unchanged:
                continue
            case .removed:
                remove(item)
                changes.append(L10n.Notify.cancelledByTimetable(item.busDescription))
            case let .moved(bus):
                let moved = makeItem(
                    for: bus, routeName: item.routeName, minutesBefore: item.minutesBefore,
                    now: now, registrationID: item.registrationID
                )
                // 上限に達していても入れ替えられるよう、先に古い通知を外します。
                remove(item)
                guard let moved, moved.notificationDate > now, await restore(moved) else {
                    changes.append(L10n.Notify.cancelledByTimetable(item.busDescription))
                    continue
                }
                if moved.departureDate != item.departureDate {
                    changes.append(L10n.Notify.movedByTimetable(item.busDescription, moved.departure))
                }
            }
        }
        return changes
    }

    /// 一覧にあるのにOSにない通知は登録し直し、OSにだけ残る通知は外します。
    private func reconcileWithSystem(now: Date) async -> [String] {
        let isAuthorized = Self.permissionStatus(from: await center.authorizationStatus()).isAuthorized
        var pending = await center.pendingIdentifiers()
        let known = Set(scheduledNotifications.map(\.id))
        let orphans = pending.filter { $0.hasPrefix(BusNotificationIdentifier.prefix) && !known.contains($0) }
        if !orphans.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: Array(orphans))
            pending.subtract(orphans)
        }

        // 許可がないあいだは登録し直せないため、一覧はそのまま残します。
        guard isAuthorized else { return [] }
        var changes: [String] = []
        let earliest = now.addingTimeInterval(Self.imminentAlertMargin)
        for item in scheduledNotifications where item.notificationDate > earliest && !pending.contains(item.id) {
            guard scheduledNotifications.contains(item) else { continue }
            if pending.count < Self.maximumPendingNotifications, await add(item) {
                pending.insert(item.id)
                // 登録を待つあいだに解除されていたら、登録した分も外します。
                if !scheduledNotifications.contains(item) {
                    center.removePendingNotificationRequests(withIdentifiers: [item.id])
                }
            } else {
                remove(item)
                changes.append(L10n.Notify.cancelledByTimetable(item.busDescription))
            }
        }
        return changes
    }

    private func restore(_ item: ScheduledBusNotification) async -> Bool {
        guard await add(item) else { return false }
        upsert(item)
        return true
    }

    private func add(_ item: ScheduledBusNotification) async -> Bool {
        do {
            try await center.add(makeRequest(for: item))
            return true
        } catch {
            AppLogger.notifications.error(
                "Notification re-registration failed: \(error.localizedDescription, privacy: .public)"
            )
            return false
        }
    }

    private func announce(_ changes: [String]) {
        guard !changes.isEmpty else { return }
        var lines = changes.prefix(Self.maximumListedChanges).joined(separator: "\n")
        if changes.count > Self.maximumListedChanges {
            lines += "\n" + L10n.Notify.moreChanges(changes.count - Self.maximumListedChanges)
        }
        // まだ見せていないお知らせがあれば、上書きせずに続けます。
        timetableChangeMessage = timetableChangeMessage.map { $0 + "\n" + lines }
            ?? L10n.Notify.timetableChanged(lines)
        // 画面を出さずに照合したあとアプリが終了しても、次に開いたときに伝えます。
        defaults.set(timetableChangeMessage, forKey: Self.changeMessageKey)
    }

    func cancelNotification(for item: ScheduledBusNotification) {
        remove(item)
        // 同じ日に止めていた、いつもの便の通知を戻します。
        if !routineNotices.isEmpty { refreshRoutineAlerts(now: AppDate.now()) }
    }

    private func remove(_ item: ScheduledBusNotification) {
        center.removePendingNotificationRequests(withIdentifiers: [item.id])
        scheduledNotifications.removeAll { $0.id == item.id }
        persistNotifications()
    }

    /// 便ごとの通知をすべて外します。いつもの便の登録は残します。
    func cancelAllNotifications() {
        center.removePendingNotificationRequests(withIdentifiers: scheduledNotifications.map(\.id))
        scheduledNotifications.removeAll()
        persistNotifications()
        if !routineNotices.isEmpty { refreshRoutineAlerts(now: AppDate.now()) }
    }

    func openNotificationSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func refreshPermissionStatus() {
        Task { [weak self, center] in
            let status = await center.authorizationStatus()
            self?.permissionStatus = Self.permissionStatus(from: status)
        }
    }

    private func resolvePermission() async -> BusNotificationPermission {
        var status = Self.permissionStatus(from: await center.authorizationStatus())

        if status == .notDetermined {
            do {
                _ = try await center.requestAuthorization()
            } catch {
                AppLogger.notifications.error(
                    "Notification permission request failed: \(error.localizedDescription, privacy: .public)"
                )
            }
            status = Self.permissionStatus(from: await center.authorizationStatus())
        }

        permissionStatus = status
        return status
    }

    private static func permissionStatus(
        from authorizationStatus: UNAuthorizationStatus
    ) -> BusNotificationPermission {
        switch authorizationStatus {
        case .notDetermined:
            return .notDetermined
        case .authorized, .provisional, .ephemeral:
            return .authorized
        case .denied:
            return .denied
        @unknown default:
            return .denied
        }
    }

    private func loadNotifications(now: Date = AppDate.now()) {
        elapsedOneOffs = []
        isStorageReadable = true
        guard let data = defaults.data(forKey: storageKey) else {
            scheduledNotifications = []
            return
        }

        let decoder = JSONDecoder()
        let decoded: [ScheduledBusNotification]
        do {
            if let stored = try? decoder.decode(StoredNotifications.self, from: data),
               stored.version == 1 {
                decoded = stored.notifications
            } else {
                // v0は配列を直接保存していました。読み込めたらv1へ移行します。
                decoded = try decoder.decode([ScheduledBusNotification].self, from: data)
                AppLogger.persistence.info("Migrating notification storage from v0 to v1")
            }
        } catch {
            scheduledNotifications = []
            isStorageReadable = false
            AppLogger.persistence.error("Notification storage could not be decoded")
            return
        }

        elapsedOneOffs = decoded.filter { $0.notificationDate < now && now < $0.departureDate }
        scheduledNotifications = decoded
            .filter { $0.notificationDate >= now }
            .sorted { $0.notificationDate < $1.notificationDate }
        persistNotifications()
    }

    private func upsert(_ item: ScheduledBusNotification) {
        scheduledNotifications.removeAll { $0.id == item.id }
        elapsedOneOffs.removeAll { $0.id == item.id }
        scheduledNotifications.append(item)
        isStorageReadable = true
        scheduledNotifications.sort { $0.notificationDate < $1.notificationDate }
        persistNotifications()
    }

    private func persistNotifications() {
        do {
            let stored = StoredNotifications(version: 1, notifications: scheduledNotifications + elapsedOneOffs)
            defaults.set(try JSONEncoder().encode(stored), forKey: storageKey)
        } catch {
            AppLogger.persistence.error("Notification storage could not be encoded")
        }
    }
}
