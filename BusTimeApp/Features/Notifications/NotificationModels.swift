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

/// 運行のある平日に毎回知らせる、いつもの便です。
struct RoutineBusNotice: Identifiable, Codable, Equatable {
    static let notificationPrefix = "routine_notice_"
    /// 登録できる便の数です。1件あたりの登録日数が短くなりすぎないようにします。
    static let maximumCount = 4
    /// 何日先までの平日を調べるかです。長い連休をはさんでも次の運行日が見つかる長さです。
    private static let searchDays = 31

    let id: UUID
    let routeName: String
    var tripID: String?
    var departure: String
    var stopSummary: String
    var minutesBefore: Int
    /// 便がなくなったことを、すでに画面で伝えたかどうかです。
    var isMissing = false
    /// 「1本あとの便へ」で見送った運行日です。この日だけ鳴らさず、次の運行日からは元どおり鳴らします。
    var skippedServiceDay: Date?

    var busDescription: String { L10n.Notify.busDescription(departure, stopSummary) }

    /// この便の通知だけに付く、通知IDの先頭部分です。
    var identifierPrefix: String { Self.notificationPrefix + id.uuidString + "_" }

    func matches(_ bus: Bus, routeName: String) -> Bool {
        guard self.routeName == routeName else { return false }
        return (tripID != nil && tripID == bus.tripID) || departure == bus.departure
    }

    func isSkipped(on serviceDay: Date) -> Bool {
        skippedServiceDay.map { AppCalendar.japan.isDate($0, inSameDayAs: serviceDay) } ?? false
    }

    /// これから鳴らす通知を、日付の早い順に返します。
    ///
    /// 土日・祝日と、この便が走らない日は含めません。
    /// 便がなくなったときに、近い時刻の別の便へ推測で移すこともしません。
    func alerts(in snapshot: TimetableSnapshot, now: Date) -> [RoutineAlert] {
        let calendar = AppCalendar.japan
        guard let today = BusNotificationTimeCalculator.serviceDayStart(for: now) else { return [] }
        return (0..<Self.searchDays).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  BusServiceCalendar.isServiceDay(day),
                  let bus = bus(in: snapshot.timetable(on: day)),
                  let departureDate = BusNotificationTimeCalculator.departureDate(
                    for: bus.departure, onServiceDay: day
                  ) else { return nil }
            let date = departureDate.addingTimeInterval(-TimeInterval(minutesBefore * 60))
            guard date > now else { return nil }
            return RoutineAlert(notice: self, bus: bus, serviceDay: day, notificationDate: date)
        }
    }

    /// 便IDか出発時刻が変わった便に合わせます。便の時刻が変わったときだけtrueを返します。
    mutating func follow(_ snapshot: TimetableSnapshot) -> Bool {
        if let trip = snapshot.buses.first(where: { $0.id == tripID }) {
            let bus = trip.bus
            let isMoved = bus.departure != departure
            departure = bus.departure
            stopSummary = bus.stopSummary
            return isMoved
        }
        // 時刻表の改定で便IDだけが変わった場合に、次の変更も追えるようにします。
        let weekdays = Set(snapshot.schedules.filter { $0.kind == "weekday" }.map(\.id))
        if let trip = snapshot.buses.first(where: {
            weekdays.contains($0.scheduleId) && $0.bus.departure == departure
        }) { tripID = trip.id }
        return false
    }

    private func bus(in timetable: [Bus]) -> Bus? {
        timetable.first { tripID != nil && $0.tripID == tripID }
            ?? timetable.first { $0.departure == departure }
    }
}

/// いつもの便のお知らせを、1日分の通知に直したものです。
struct RoutineAlert: Equatable {
    let noticeID: UUID
    /// 日付ごとに1つのIDにし、時刻が変わったときは同じIDで上書きします。
    let identifier: String
    let busID: String
    let busDescription: String
    let minutesBefore: Int
    let serviceDay: Date
    var notificationDate: Date

    init(notice: RoutineBusNotice, bus: Bus, serviceDay: Date, notificationDate: Date) {
        noticeID = notice.id
        identifier = notice.identifierPrefix + serviceDay.formatted(
            Date.ISO8601FormatStyle(timeZone: AppCalendar.timeZone).year().month().day()
        )
        busID = bus.id
        busDescription = L10n.Notify.busDescription(bus.departure, bus.stopSummary)
        minutesBefore = notice.minutesBefore
        self.serviceDay = serviceDay
        self.notificationDate = notificationDate
    }
}

/// 平日を含む連続した運休です。毎週の土日だけの運休は含めません。
struct ClosurePeriodNotice: Equatable {
    /// 運休が始まる日と終わる日の、日本時間の午前0時です。
    let firstDay: Date
    let lastDay: Date

    static let notificationPrefix = "closure_notice_"
    /// 前日の何時に知らせるかです。
    private static let notificationHour = 21
    /// 何日先に始まる運休まで、前もって通知を登録するかです。
    private static let searchDays = 60
    /// 1回の運休として数える最長の日数です。
    private static let maximumLength = 31

    var notificationIdentifier: String {
        Self.notificationPrefix + firstDay.formatted(
            Date.ISO8601FormatStyle(timeZone: AppCalendar.timeZone).year().month().day()
        )
    }

    var notificationDate: Date? {
        let calendar = AppCalendar.japan
        return calendar.date(byAdding: .day, value: -1, to: firstDay).flatMap {
            calendar.date(bySettingHour: Self.notificationHour, minute: 0, second: 0, of: $0)
        }
    }

    var message: String {
        firstDay == lastDay
            ? L10n.Holiday.tomorrowClosed(Self.dayText(firstDay))
            : L10n.Holiday.tomorrowClosedUntil(Self.dayText(firstDay), Self.dayText(lastDay))
    }

    /// 明日から始まる運休です。
    static func startingTomorrow(
        in snapshots: [String: TimetableSnapshot], now: Date
    ) -> ClosurePeriodNotice? {
        starting(daysAfter: 1, now: now, in: snapshots)
    }

    /// 前日の通知を登録する対象の、これから始まる運休です。
    static func upcoming(in snapshots: [String: TimetableSnapshot], now: Date) -> [ClosurePeriodNotice] {
        guard !snapshots.isEmpty else { return [] }
        return (1...searchDays).compactMap { starting(daysAfter: $0, now: now, in: snapshots) }
    }

    private static func starting(
        daysAfter offset: Int, now: Date, in snapshots: [String: TimetableSnapshot]
    ) -> ClosurePeriodNotice? {
        let calendar = AppCalendar.japan
        let today = calendar.startOfDay(for: now)
        guard let firstDay = calendar.date(byAdding: .day, value: offset, to: today),
              let previousDay = calendar.date(byAdding: .day, value: -1, to: firstDay),
              isClosed(firstDay, in: snapshots), !isClosed(previousDay, in: snapshots) else { return nil }
        var lastDay = firstDay
        var includesWeekday = !calendar.isDateInWeekend(firstDay)
        for length in 1..<maximumLength {
            guard let day = calendar.date(byAdding: .day, value: length, to: firstDay),
                  isClosed(day, in: snapshots) else { break }
            lastDay = day
            includesWeekday = includesWeekday || !calendar.isDateInWeekend(day)
        }
        return includesWeekday ? ClosurePeriodNotice(firstDay: firstDay, lastDay: lastDay) : nil
    }

    /// 一部の経路だけの運休を全体の運休と案内しないよう、全経路が運休の日だけを数えます。
    private static func isClosed(_ day: Date, in snapshots: [String: TimetableSnapshot]) -> Bool {
        !snapshots.isEmpty && snapshots.values.allSatisfy { $0.schedule(on: day)?.isSuspended == true }
    }

    private static func dayText(_ day: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.calendar = AppCalendar.japan
        formatter.timeZone = AppCalendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMMdE")
        return formatter.string(from: day)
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
