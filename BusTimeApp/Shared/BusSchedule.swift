import CoreLocation
import Foundation

/// 路線の停留所です。
enum BusStop: String, CaseIterable, Identifiable {
  case mansion = "コロンブスシティ"
  case station = "海浜幕張駅"
  case yokado = "ヨーカドー前"

  var id: Self { self }

  var systemName: String {
    switch self {
    case .mansion:
      return "building.2.fill"
    case .station:
      return "tram.fill"
    case .yokado:
      return "cart.fill"
    }
  }

  /// URLなど、日本語を載せられないところで使う識別子です。
  var identifier: String {
    switch self {
    case .mansion:
      return "mansion"
    case .station:
      return "station"
    case .yokado:
      return "yokado"
    }
  }

  /// 停留所の位置です。現在地から最も近い停留所を選ぶために使います。
  var location: CLLocation {
    switch self {
    case .mansion:
      return CLLocation(latitude: 35.6589411, longitude: 140.0357708)
    case .station:
      return CLLocation(latitude: 35.6485608, longitude: 140.0416924)
    case .yokado:
      return CLLocation(latitude: 35.6569440, longitude: 140.0510100)
    }
  }
}

/// 出発地と目的地の組み合わせです。
enum BusRoute: String, CaseIterable {
  case mansionToStation = "コロンブスシティ → 海浜幕張駅"
  case stationToMansion = "海浜幕張駅 → コロンブスシティ"
  case mansionToYokado = "コロンブスシティ → ヨーカドー前"
  case stationToYokado = "海浜幕張駅 → ヨーカドー前"
  case yokadoToMansion = "ヨーカドー前 → コロンブスシティ"

  var origin: BusStop {
    switch self {
    case .mansionToStation, .mansionToYokado:
      return .mansion
    case .stationToMansion, .stationToYokado:
      return .station
    case .yokadoToMansion:
      return .yokado
    }
  }

  var destination: BusStop {
    switch self {
    case .mansionToStation:
      return .station
    case .stationToMansion, .yokadoToMansion:
      return .mansion
    case .mansionToYokado, .stationToYokado:
      return .yokado
    }
  }

  var timetableID: String { origin.identifier + "-" + destination.identifier }

  var guidance: String {
    switch self {
    case .stationToMansion:
      return L10n.Route.guidanceViaYokado
    case .mansionToYokado:
      return L10n.Route.guidanceToYokado
    default:
      return L10n.Route.guidanceDefault
    }
  }

  static func route(from origin: BusStop, to destination: BusStop) -> BusRoute? {
    allCases.first { $0.origin == origin && $0.destination == destination }
  }
}

/// 全経路の時刻表と、そこから次の便を探す処理です。
///
/// アプリ本体とウィジェットの両方から使うため、
/// 画面や通知に依存しない形でここにまとめています。
enum BusSchedule {
  /// 自宅にあたる停留所です。この停留所を起点に、行き先を決めます。
  static let homeStop: BusStop = .mansion
  /// 朝の向き（自宅から出る向き）として扱う時刻の上限です。
  static let outboundEndHour = 12
  /// 現在地から停留所を選ぶときに、離れていても選ぶ距離の上限です。
  static let maxAutoRouteDistance: CLLocationDistance = 1_500

  static var usesTestTimetable: Bool {
    #if DEBUG
    let process = ProcessInfo.processInfo
    return process.arguments.contains("-UITestResetState")
      || process.environment["XCTestConfigurationFilePath"] != nil
      || NSClassFromString("XCTestCase") != nil
    #else
    return false
    #endif
  }

  /// Test runs share the timetable fixture with the API tests.
  static func timetable(for route: BusRoute) -> [Bus] {
    #if DEBUG
    if usesTestTimetable { return testTimetables[route.timetableID] ?? [] }
    #endif
    return []
  }

  #if DEBUG
  private static let testTimetables: [String: [Bus]] = {
    struct Fixture: Decodable { let snapshots: [TimetableSnapshot] }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard let url = Bundle.main.url(forResource: "timetableSeed", withExtension: "json"),
          let data = try? Data(contentsOf: url),
          let fixture = try? decoder.decode(Fixture.self, from: data) else { return [:] }
    return Dictionary(uniqueKeysWithValues: fixture.snapshots.map { ($0.routeId, $0.buses.map(\.bus)) })
  }()
  #endif

  // MARK: - 次の便を探す

  /// これから出発する便を、早い順に返します。
  ///
  /// 運休日や午前4時の運行日境界は `BusNotificationTimeCalculator` が面倒を見るので、
  /// 便ごとに「次に実際に走る日時」を求めて並べ替えるだけで、
  /// 土日祝をまたいだ次の運行日の始発まで正しく拾えます。
  static func upcomingDepartures(
    on route: BusRoute,
    from now: Date,
    limit: Int,
    before cutoff: Date? = nil,
    calendar: Calendar = AppCalendar.japan,
    snapshot: TimetableSnapshot? = nil
  ) -> [UpcomingBus] {
    guard limit > 0 else { return [] }
    if let snapshot,
       let firstDay = BusNotificationTimeCalculator.serviceDayStart(for: now, calendar: calendar) {
      var departures: [UpcomingBus] = []
      for offset in 0...14 {
        guard let day = calendar.date(byAdding: .day, value: offset, to: firstDay) else { continue }
        for bus in snapshot.timetable(on: day, calendar: calendar) {
          guard let date = BusNotificationTimeCalculator.departureDateForCurrentServiceDay(
            for: bus.departure, from: day, calendar: calendar
          ), date > now else { continue }
          if let cutoff, date >= cutoff { return departures }
          departures.append(UpcomingBus(bus: bus, departureDate: date))
          if departures.count == limit { return departures }
        }
      }
      return departures
    }
    return timetable(for: route)
      .compactMap { bus -> UpcomingBus? in
        guard let date = BusNotificationTimeCalculator.nextDepartureDate(
          for: bus.departure,
          from: now,
          calendar: calendar
        ) else {
          return nil
        }
        if let cutoff, date >= cutoff { return nil }
        return UpcomingBus(bus: bus, departureDate: date)
      }
      .sorted { $0.departureDate < $1.departureDate }
      .prefix(limit)
      .map { $0 }
  }

  /// これから出発する1本の便です。
  struct UpcomingBus: Identifiable, Equatable {
    let bus: Bus
    /// 実際に出発する日時です。日付をまたぐ便もこの値で正しく並びます。
    let departureDate: Date

    var id: String { "\(bus.id)-\(departureDate.timeIntervalSince1970)" }

    var departure: String { bus.departure }
    var arrival: String { bus.arrival }
    var note: String? { bus.note }

    static func == (lhs: UpcomingBus, rhs: UpcomingBus) -> Bool {
      lhs.id == rhs.id
    }
  }

  // MARK: - 経路を決める

  /// 現在地に最も近い停留所です。どの停留所からも離れていればnilを返します。
  static func nearestStop(to location: CLLocation) -> BusStop? {
    let nearest = BusStop.allCases
      .map { (distance: location.distance(from: $0.location), stop: $0) }
      .min { $0.distance < $1.distance }

    guard let nearest, nearest.distance <= maxAutoRouteDistance else { return nil }
    return nearest.stop
  }

  /// 現在地と時刻から経路を決めます。
  ///
  /// 位置が分かるときは、そこから出る便のある経路を選びます。
  /// 分からないときは、朝は自宅から出る向き、昼以降は自宅へ帰る向きとして、
  /// 行き先だけを前回の設定から引き継ぎます。
  /// 前回の経路をそのまま復元すると、朝と夕方で向きが逆になり半分の場面で外れるためです。
  static func recommendedRoute(
    at date: Date,
    location: CLLocation?,
    preferredPartner: BusStop,
    calendar: Calendar = AppCalendar.japan,
    snapshots: [String: TimetableSnapshot]? = nil
  ) -> BusRoute {
    recommendation(
      at: date,
      location: location,
      preferredPartner: preferredPartner,
      calendar: calendar,
      snapshots: snapshots
    ).route
  }

  /// 経路がどの根拠で選ばれたかです。
  enum RouteSelectionSource: Equatable {
    case manual
    case location
    case timeOfDay
  }

  struct RouteRecommendation: Equatable {
    let route: BusRoute
    let source: RouteSelectionSource
  }

  /// 経路と、その選択元（手動・現在地・時間帯）を返します。
  /// 時刻表の保存データ（snapshots、キーは timetableID）を渡すと、Release でも現在地から選べます。
  static func recommendation(
    at date: Date,
    location: CLLocation?,
    preferredPartner: BusStop,
    manualRoute: BusRoute? = nil,
    calendar: Calendar = AppCalendar.japan,
    snapshots: [String: TimetableSnapshot]? = nil
  ) -> RouteRecommendation {
    if let manualRoute {
      return RouteRecommendation(route: manualRoute, source: .manual)
    }
    if let location, let origin = nearestStop(to: location),
       let route = routeFrom(
         origin: origin,
         at: date,
         preferredPartner: preferredPartner,
         calendar: calendar,
         snapshots: snapshots
       ) {
      return RouteRecommendation(route: route, source: .location)
    }
    return RouteRecommendation(
      route: routeFromTimeOfDay(at: date, preferredPartner: preferredPartner, calendar: calendar),
      source: .timeOfDay
    )
  }

  /// その停留所から出る経路のうち、次の便が最も早いものです。
  private static func routeFrom(
    origin: BusStop,
    at date: Date,
    preferredPartner: BusStop,
    calendar: Calendar,
    snapshots: [String: TimetableSnapshot]?
  ) -> BusRoute? {
    let candidates = BusRoute.allCases.filter { $0.origin == origin }
    guard !candidates.isEmpty else { return nil }

    func next(_ route: BusRoute) -> UpcomingBus? {
      if let snapshots {
        guard let snapshot = snapshots[route.timetableID] else { return nil }
        return upcomingDepartures(
          on: route,
          from: date,
          limit: 1,
          calendar: calendar,
          snapshot: snapshot
        ).first
      }
      return upcomingDepartures(
        on: route,
        from: date,
        limit: 1,
        calendar: calendar
      ).first
    }

    // 前回と同じ行き先が使えるなら、それを優先します。
    if let preferred = candidates.first(where: { $0.destination == preferredPartner }),
       next(preferred) != nil {
      return preferred
    }

    return candidates
      .compactMap { route -> (route: BusRoute, date: Date)? in
        guard let found = next(route) else { return nil }
        return (route, found.departureDate)
      }
      .min { $0.date < $1.date }?
      .route
  }

  /// 時間帯から経路を決めます。
  private static func routeFromTimeOfDay(
    at date: Date,
    preferredPartner: BusStop,
    calendar: Calendar = AppCalendar.japan
  ) -> BusRoute {
    let hour = calendar.component(.hour, from: date)
    let isOutbound = hour < outboundEndHour

    let preferred = isOutbound
      ? BusRoute.route(from: homeStop, to: preferredPartner)
      : BusRoute.route(from: preferredPartner, to: homeStop)

    return preferred ?? (isOutbound ? .mansionToStation : .stationToMansion)
  }
}
