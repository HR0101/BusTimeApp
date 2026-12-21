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

    func results(at now: Date, filter: TripFilter = .all, timetable: (Date) -> [Bus]) -> [Trip] {
        let calendar = AppCalendar.japan
        let target = target(at: now)
        var matches: [Trip] = []
        // 現在時刻から探すときは終バス後も次の運行日まで探す。
        let live = day == nil && time == nil && type == .departure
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
        return Array(matches.sorted {
            type == .arrival ? $0.arrival > $1.arrival : $0.departure < $1.departure
        }.prefix(4))
    }
}
