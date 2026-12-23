import Foundation

/// 日付は日本の暦日。午前4時より前の便は前日のダイヤから取得する。
struct HomeTripSearch: Equatable {
    static func restored(at now: Date, defaults: UserDefaults = .standard) -> Self {
        guard let date = defaults.object(forKey: "home.tripDate") as? Date,
              date > now else { return Self() }
        return Self(day: AppCalendar.japan.startOfDay(for: date), time: date,
                    type: defaults.bool(forKey: "home.arriving") ? .arrival : .departure)
    }

    func persist(at now: Date, defaults: UserDefaults = .standard) {
        defaults.set(time == nil ? nil : target(at: now), forKey: "home.tripDate")
        defaults.set(type == .arrival, forKey: "home.arriving")
    }

    var day: Date?
    var time: Date?
    var type: HomeViewModel.SearchType = .departure

    func target(at now: Date) -> Date {
        let calendar = AppCalendar.japan
        let clock = calendar.dateComponents([.hour, .minute], from: time ?? now)
        return calendar.date(bySettingHour: clock.hour ?? 0, minute: clock.minute ?? 0,
                             second: 0, of: day ?? now) ?? now
    }

    struct Trip {
        let bus: Bus
        let departure: Date
        let arrival: Date
        let fastestDirect: Int?
    }

    /// 画面に並べる便の最大件数です。
    private static let maximumResults = 4

    func results(at now: Date, filter: TripFilter = .all, timetable: (Date) -> [Bus]) -> [Trip] {
        Array(matches(at: now, filter: filter, timetable: timetable).prefix(Self.maximumResults))
    }

    /// 日時を指定せず、いま乗れる便を探しているかどうかです。
    private var isLive: Bool { day == nil && time == nil && type == .departure }

    /// 条件に合う便を、おすすめの順にすべて返します。
    private func matches(at now: Date, filter: TripFilter, timetable: (Date) -> [Bus]) -> [Trip] {
        let calendar = AppCalendar.japan
        let target = target(at: now)
        var matches: [Trip] = []
        // 現在時刻から探すときは終バス後も次の運行日まで探す。
        let live = isLive
        for offset in -1...(live ? 14 : 0) {
            if offset > 0 && !matches.isEmpty { break }
            guard let date = calendar.date(byAdding: .day, value: offset, to: target),
                  let service = BusNotificationTimeCalculator.serviceDayBoundary(on: date, calendar: calendar) else { continue }
            let services = timetable(service)
            let fastestDirect = services.fastestDirectMinutes
            for var bus in services where filter.includes(bus) {
                guard let departure = BusNotificationTimeCalculator.departureDate(
                    for: bus.departure, onServiceDay: service, calendar: calendar
                ), departure > now,
                let arrival = BusNotificationTimeCalculator.departureDate(
                    for: bus.arrival, onServiceDay: service, calendar: calendar
                ) else { continue }
                let reference = type == .arrival ? arrival : departure
                guard live || calendar.isDate(reference, inSameDayAs: target),
                      type == .arrival ? arrival <= target : departure >= target else { continue }
                bus.scheduledServiceDate = service
                matches.append(Trip(bus: bus, departure: departure, arrival: arrival, fastestDirect: fastestDirect))
            }
        }
        return matches.sorted {
            type == .arrival ? $0.arrival > $1.arrival : $0.departure < $1.departure
        }
    }

    /// 次の便に乗るか、見送るか、歩くかを決めるための目安です。日時を指定した検索では返しません。
    func outlook(at now: Date, filter: TripFilter = .all, walkingMinutes: Int,
                 timetable: (Date) -> [Bus]) -> NextTripOutlook? {
        guard isLive,
              let today = BusNotificationTimeCalculator.serviceDayStart(for: now, calendar: AppCalendar.japan)
        else { return nil }
        // 深夜便と翌朝の始発は別の運行日なので、残りの便に数えません。
        let remaining = matches(at: now, filter: filter, timetable: timetable)
            .filter { $0.bus.scheduledServiceDate == today }
        let status: NextTripOutlook.Status
        if let next = remaining.first {
            if remaining.count > 1 {
                let wait = Int(remaining[1].departure.timeIntervalSince(next.departure) / 60)
                status = .followed(waitMinutes: wait, remaining: remaining.count)
            } else {
                status = .last
            }
        } else {
            status = timetable(today).isEmpty ? .noService : .ended
        }
        let walkingArrival = now.addingTimeInterval(Double(walkingMinutes) * 60)
        return NextTripOutlook(status: status, isFiltered: filter != .all, walkingMinutes: walkingMinutes,
                               walkingArrivesFirst: remaining.first.map { walkingArrival < $0.arrival } ?? false)
    }
}

/// おすすめの便に添える「逃すとどうなるか」です。
struct NextTripOutlook: Equatable {
    enum Status: Equatable {
        /// 同じ運行日に次の便があります。`remaining`はおすすめの便を含みます。
        case followed(waitMinutes: Int, remaining: Int)
        case last
        case ended
        case noService
    }

    let status: Status
    /// 便の種類で絞り込んでいるときは、ほかの種類の便が残っていることがあります。
    let isFiltered: Bool
    let walkingMinutes: Int
    let walkingArrivesFirst: Bool

    /// 最終便や運行終了など、見落とすと困る案内です。
    var warning: String? {
        guard !isFiltered else { return nil }
        switch status {
        case .last: return L10n.Outlook.last
        case .ended: return L10n.Outlook.ended
        case .followed, .noService: return nil
        }
    }

    var details: [String] {
        var details: [String] = []
        if case let .followed(wait, remaining) = status {
            details.append(wait < 60 ? L10n.Outlook.wait(wait) : L10n.Outlook.waitHours(wait / 60, wait % 60))
            if !isFiltered { details.append(L10n.Outlook.remaining(remaining)) }
        }
        details.append(walkingArrivesFirst
            ? L10n.Outlook.walkFirst(walkingMinutes) : L10n.Outlook.walk(walkingMinutes))
        return details
    }
}
