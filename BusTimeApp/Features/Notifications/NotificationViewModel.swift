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

    /// iOSが保留できる通知の上限です。超えた分は何も知らされずに失われます。
    static let maximumPendingNotifications = 64
    /// この秒数以内に鳴る通知は、照合中に鳴って一覧との差が出ても登録し直しません。
    private static let imminentAlertMargin: TimeInterval = 60
    /// 変更のお知らせに並べる件数の上限です。
    private static let maximumListedChanges = 5

    private let center: any BusNotificationCenter
    private let defaults: UserDefaults
    private let calendar: Calendar
    private let storageKey = "scheduledBusNotifications"
    private static let closureNoticeKey = "wantsClosureNotice"
    /// 保存内容を読めなかったときは、OS側の通知を不要と判断して消さないようにします。
    private var isStorageReadable = true
    /// 登録と照合が同時に進むと互いの途中経過を消してしまうため、順番に実行します。
    private var lastOperation: Task<Void, Never>?

    private struct StoredNotifications: Codable {
        let version: Int
        let notifications: [ScheduledBusNotification]
    }

    init(
        center: any BusNotificationCenter = UNUserNotificationCenter.current(),
        defaults: UserDefaults = .standard,
        calendar: Calendar = AppCalendar.japan
    ) {
        self.center = center
        self.defaults = defaults
        self.calendar = calendar
        wantsClosureNotice = defaults.bool(forKey: Self.closureNoticeKey)
        loadNotifications()
        refreshPermissionStatus()
    }

    func refresh() {
        loadNotifications()
        refreshPermissionStatus()
    }

    func notification(for bus: Bus) -> ScheduledBusNotification? {
        guard let day = bus.scheduledServiceDate else { return nil }
        return scheduledNotifications.first { $0.busID == bus.id && $0.isOnServiceDay(day) }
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
                completion(await register(
                    bus: bus, routeName: routeName, minutesBefore: minutesBefore, now: now
                ))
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
            await updateClosureNotices(snapshots, now: now)
            guard isStorageReadable else { return }
            let changes = await applyTimetable(snapshots, now: now) + reconcileWithSystem(now: now)
            announce(changes)
        }.value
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
                cancelNotification(for: item)
                changes.append(L10n.Notify.cancelledByTimetable(item.busDescription))
            case let .moved(bus):
                let moved = makeItem(
                    for: bus, routeName: item.routeName, minutesBefore: item.minutesBefore,
                    now: now, registrationID: item.registrationID
                )
                // 上限に達していても入れ替えられるよう、先に古い通知を外します。
                cancelNotification(for: item)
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
                cancelNotification(for: item)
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
    }

    func cancelNotification(for item: ScheduledBusNotification) {
        center.removePendingNotificationRequests(withIdentifiers: [item.id])
        scheduledNotifications.removeAll { $0.id == item.id }
        persistNotifications()
    }


    func cancelAllNotifications() {
        center.removePendingNotificationRequests(withIdentifiers: scheduledNotifications.map(\.id))
        scheduledNotifications.removeAll()
        persistNotifications()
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

    private func loadNotifications() {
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

        let now = AppDate.now()
        scheduledNotifications = decoded
            .filter { $0.notificationDate >= now }
            .sorted { $0.notificationDate < $1.notificationDate }
        persistNotifications()
    }

    private func upsert(_ item: ScheduledBusNotification) {
        scheduledNotifications.removeAll { $0.id == item.id }
        scheduledNotifications.append(item)
        isStorageReadable = true
        scheduledNotifications.sort { $0.notificationDate < $1.notificationDate }
        persistNotifications()
    }

    private func persistNotifications() {
        do {
            let stored = StoredNotifications(version: 1, notifications: scheduledNotifications)
            defaults.set(try JSONEncoder().encode(stored), forKey: storageKey)
        } catch {
            AppLogger.persistence.error("Notification storage could not be encoded")
        }
    }
}
