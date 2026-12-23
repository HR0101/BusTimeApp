import Foundation

enum BusNotificationPermission: Equatable {
    case notDetermined
    case authorized
    case denied

    var title: String {
        switch self {
        case .notDetermined:
            return L10n.Permission.notDetermined
        case .authorized:
            return L10n.Permission.authorized
        case .denied:
            return L10n.Permission.denied
        }
    }

    var isAuthorized: Bool {
        self == .authorized
    }
}

enum BusNotificationSchedulingError: LocalizedError, Equatable {
    case permissionDenied
    case invalidDeparture
    case tooLate
    case limitReached
    case registrationFailed

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return L10n.ScheduleError.notPermitted
        case .invalidDeparture:
            return L10n.ScheduleError.noDeparture
        case .tooLate:
            return L10n.ScheduleError.tooLate
        case .limitReached:
            return L10n.ScheduleError.limitReached
        case .registrationFailed:
            return L10n.ScheduleError.unknown
        }
    }
}

struct ScheduledBusNotification: Identifiable, Codable, Equatable {
    let id: String
    let busID: String
    let originName: String
    let destinationName: String
    let stopSummary: String?
    let departure: String
    let routeName: String
    let departureDate: Date
    let notificationDate: Date
    let minutesBefore: Int

    // 同じ便・通知時刻を再登録しても以前のLive Activityと紐付けない。
    var registrationID: UUID? = nil

    // 時刻が変わった便を追うための配信データの便ID。以前の版で登録した通知にはありません。
    var tripID: String? = nil

    func belongsToControl(_ id: UUID?) -> Bool {
        id != nil && registrationID == id
    }

    var busDescription: String {
        L10n.Notify.busDescription(departure, stopSummary ?? "\(originName) → \(destinationName)")
    }

    var notificationDescription: String {
        L10n.Notify.minutesBefore(
            minutesBefore,
            BusNotificationTimeCalculator.displayString(notificationDate)
        )
    }
}

enum BusNotificationIdentifier {
    static let prefix = "bus_notification_"

    static func value(for busID: String) -> String {
        prefix + busID
    }
}

/// 時刻表の「午前4時を運行日の境目とする」ルールを通知にも適用します。
/// これにより、深夜0〜3時台の便を通常の暦日だけで判定するずれを防ぎます。
enum BusNotificationTimeCalculator {
    static let serviceDayBoundaryHour = 4

    static func serviceDayBoundary(on date: Date, calendar: Calendar = AppCalendar.japan) -> Date? {
        calendar.date(
            bySettingHour: serviceDayBoundaryHour,
            minute: 0,
            second: 0,
            of: date
        )
    }

    static func departureDate(
        for departure: String,
        onServiceDay serviceDay: Date,
        calendar: Calendar = AppCalendar.japan
    ) -> Date? {
        guard let (hour, minute) = timeComponents(from: departure),
              let serviceStart = serviceDayBoundary(on: serviceDay, calendar: calendar) else {
            return nil
        }
        let targetDay = hour < serviceDayBoundaryHour
            ? calendar.date(byAdding: .day, value: 1, to: serviceStart)
            : serviceStart
        guard let targetDay else { return nil }
        return calendar.date(
            bySettingHour: hour,
            minute: minute,
            second: 0,
            of: targetDay
        )
    }

    /// `now` が属する運行日（午前4時区切り）における出発日時を返します。
    /// 出発済みでも翌日に繰り越さないため、選択中の便そのものの判定に使用できます。
    static func departureDateForCurrentServiceDay(
        for departure: String,
        from now: Date,
        calendar: Calendar = AppCalendar.japan
    ) -> Date? {
        guard let currentServiceDay = serviceDayStart(for: now, calendar: calendar) else {
            return nil
        }
        return departureDate(for: departure, onServiceDay: currentServiceDay, calendar: calendar)
    }

    /// その日時が属する運行日の起点（午前4時）を返します。
    static func serviceDayStart(for date: Date, calendar: Calendar = AppCalendar.japan) -> Date? {
        guard let boundary = serviceDayBoundary(on: date, calendar: calendar) else {
            return nil
        }

        return date >= boundary
            ? boundary
            : calendar.date(byAdding: .day, value: -1, to: boundary)
    }

    /// 次にその便が実際に走る日時を返します。
    ///
    /// 単純に翌日へ繰り越すと、土日や祝日など運休の日を指してしまい、
    /// 走らない日に通知が鳴ります。そのため運行日が見つかるまで日を進めます。
    /// 深夜0〜3時台の便は前日の運行日に属するため、暦日ではなく運行日で判定します。
    static func nextDepartureDate(
        for departure: String,
        from now: Date,
        calendar: Calendar = AppCalendar.japan,
        serviceDate: Date? = nil
    ) -> Date? {
        if let serviceDate {
            guard let candidate = departureDate(for: departure, onServiceDay: serviceDate, calendar: calendar),
                  candidate > now else { return nil }
            return candidate
        }
        guard let baseServiceDay = serviceDayStart(for: now, calendar: calendar) else {
            return nil
        }
        for offset in 0...maximumDaysToFindServiceDay {
            guard let serviceDay = calendar.date(byAdding: .day, value: offset, to: baseServiceDay),
                  BusServiceCalendar.isServiceDay(serviceDay, calendar: calendar),
                  let candidate = departureDate(
                    for: departure,
                    onServiceDay: serviceDay,
                    calendar: calendar
                  ),
                  candidate > now else {
                continue
            }
            return candidate
        }
        return nil
    }

    /// 次の運行日を探すときに、何日先まで見るかです。
    /// 連休が続いても必ず見つかる長さにしています。
    private static let maximumDaysToFindServiceDay = 14

    static func notificationDate(
        for departure: String,
        minutesBefore: Int,
        from now: Date,
        calendar: Calendar = AppCalendar.japan,
        serviceDate: Date? = nil
    ) -> (departureDate: Date, notificationDate: Date)? {
        guard minutesBefore >= 0,
              let departureDate = nextDepartureDate(for: departure, from: now, calendar: calendar, serviceDate: serviceDate),
              let notificationDate = calendar.date(
                byAdding: .minute,
                value: -minutesBefore,
                to: departureDate
              ) else {
            return nil
        }

        let nowComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let nowWithoutSeconds = calendar.date(from: nowComponents) ?? now
        guard notificationDate >= nowWithoutSeconds else { return nil }

        return (departureDate, notificationDate)
    }

    static func displayString(_ date: Date, locale: Locale = .current) -> String {
        // 日本語に固定すると、他の言語でも日本語の暦と書式で出てしまいます。
        // 並べる要素だけを言語ごとに決め、実際の並びと区切りは端末に任せます。
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = AppCalendar.japan
        formatter.timeZone = AppCalendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(L10n.Notify.dateFormat)
        return formatter.string(from: date)
    }

    /// "7:10" のような表記から時と分を取り出します。時刻として成り立たない値はnilです。
    static func timeComponents(from value: String) -> (hour: Int, minute: Int)? {
        let components = value.split(separator: ":").compactMap { Int($0) }
        guard components.count == 2,
              (0...23).contains(components[0]),
              (0...59).contains(components[1]) else {
            return nil
        }
        return (components[0], components[1])
    }
}

extension ScheduledBusNotification {
    func isOnServiceDay(_ day: Date) -> Bool {
        guard let service = BusNotificationTimeCalculator.serviceDayStart(for: departureDate) else { return false }
        return AppCalendar.japan.isDate(service, inSameDayAs: day)
    }

    /// 登録済みの通知を、最新の時刻表と照らし合わせた結果です。
    enum TimetableMatch {
        /// そのままでよい、または時刻表がなく判断できない。
        case unchanged
        /// 同じ便の時刻や停車地が変わった。
        case moved(Bus)
        /// 運休になった、または便がなくなった。
        case removed
    }

    /// 近い時刻の便へ推測で移すことはしません。別の便を案内してしまうためです。
    func match(in snapshots: [String: TimetableSnapshot]) -> TimetableMatch {
        guard let route = BusRoute(rawValue: routeName),
              let snapshot = snapshots[route.timetableID],
              let serviceDay = BusNotificationTimeCalculator.serviceDayStart(for: departureDate),
              snapshot.schedule(on: serviceDay) != nil else { return .unchanged }
        let buses = snapshot.timetable(on: serviceDay)
        if buses.contains(where: { $0.id == busID }) { return .unchanged }
        if let tripID, let bus = buses.first(where: { $0.tripID == tripID }) { return .moved(bus) }
        // 到着時刻や経由地だけが変わった便です。
        if let bus = buses.first(where: { $0.departure == departure }) { return .moved(bus) }
        return .removed
    }
}


extension Bus {
    func activityReminderLead(at now: Date) -> Int? {
        guard let departure = BusNotificationTimeCalculator.nextDepartureDate(
            for: departure, from: now, serviceDate: scheduledServiceDate
        ) else { return nil }
        return Self.activityReminderLead(seconds: departure.timeIntervalSince(now))
    }

    static func activityReminderLead(seconds: TimeInterval) -> Int? {
        guard seconds > 60, seconds < 8 * 3600 else { return nil }
        return seconds > 300 ? 5 : 1
    }

    /// 先の日の予約で、乗車前にLive Activityが終了してしまうのを避ける。
    func canStartActivity(at now: Date) -> Bool {
        guard let departure = BusNotificationTimeCalculator.nextDepartureDate(
            for: self.departure, from: now, serviceDate: scheduledServiceDate
        ) else { return false }
        return departure.timeIntervalSince(now) < 8 * 3600
    }
}
