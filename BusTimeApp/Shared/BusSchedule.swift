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

  /// 停留所間を歩いたときの所要時間の目安です。
  ///
  /// 直線ではなく、OpenStreetMapの徒歩経路で測った距離をもとにしています。
  var walkingMinutes: Int {
    let meters: Double
    switch self {
    case .mansionToStation, .stationToMansion: meters = 1_956
    case .mansionToYokado, .yokadoToMansion: meters = 2_020
    case .stationToYokado: meters = 1_563
    }
    return Int((meters / Self.walkingMetersPerMinute).rounded(.up))
  }

  /// 不動産の徒歩所要時間の表示と同じ、分速80mで計算します。
  private static let walkingMetersPerMinute = 80.0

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
  /// 経路選びに使う位置の、測ってからの経過時間の上限（秒）です。
  static let maxLocationAge: TimeInterval = 120
  /// 経路選びに使う位置の、水平方向の誤差の上限（m）です。
  static let maxLocationAccuracy: CLLocationAccuracy = 500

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

  /// 経路選びに使えるほど新しく、正確な位置かどうかです。
  static func isReliable(_ location: CLLocation, at now: Date) -> Bool {
    location.horizontalAccuracy >= 0
      && location.horizontalAccuracy <= maxLocationAccuracy
      && abs(location.timestamp.timeIntervalSince(now)) <= maxLocationAge
  }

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
    func nextToday(_ route: BusRoute) -> Date? {
      nextDepartureToday(on: route, at: date, calendar: calendar, snapshots: snapshots)
    }
    if let location, let origin = nearestStop(to: location) {
      if let route = earliestRoute(from: origin, nextDeparture: nextToday) {
        return RouteRecommendation(route: route, source: .location)
      }
      // 本日の便がどの経路にも残っていなければ、次の運行日の便をその停留所から案内します。
      if BusRoute.allCases.allSatisfy({ nextToday($0) == nil }),
         let route = routesAfterService(from: origin, preferredPartner: preferredPartner).first(where: {
           hasUpcomingService(on: $0, from: date, calendar: calendar, snapshots: snapshots)
         }) {
        return RouteRecommendation(route: route, source: .location)
      }
    }
    return RouteRecommendation(
      route: routeFromTimeOfDay(
        at: date, preferredPartner: preferredPartner, calendar: calendar, nextDeparture: nextToday
      ),
      source: .timeOfDay
    )
  }

  // MARK: 経路選びの規則（アプリの画面とウィジェットで共有します）

  /// その停留所から出る経路のうち、次の便が最も早いものです。
  static func earliestRoute(from origin: BusStop, nextDeparture: (BusRoute) -> Date?) -> BusRoute? {
    earliestRoute(among: BusRoute.allCases.filter { $0.origin == origin }, nextDeparture: nextDeparture)
  }

  private static func earliestRoute(
    among routes: [BusRoute], nextDeparture: (BusRoute) -> Date?
  ) -> BusRoute? {
    routes
      .compactMap { route in nextDeparture(route).map { (route: route, date: $0) } }
      .min { $0.date < $1.date }?
      .route
  }

  /// 本日の運行がないときの候補です。前回の行き先、自宅方面、その他の順に並べます。
  static func routesAfterService(from origin: BusStop, preferredPartner: BusStop) -> [BusRoute] {
    let candidates = BusRoute.allCases.filter { $0.origin == origin }
    let preferred = candidates.filter { $0.destination == preferredPartner }
    let home = candidates.filter { $0.destination == homeStop && $0.destination != preferredPartner }
    return preferred + home + candidates.filter { !preferred.contains($0) && !home.contains($0) }
  }

  /// 時間帯で向きを決め、前回使った行き先を引き継いで経路を組み立てます。
  ///
  /// 前回の経路の便が終わっていれば、同じ向きで次の便が最も早い経路、
  /// それもなければ全経路で最も早い経路を選びます。
  static func routeFromTimeOfDay(
    at date: Date,
    preferredPartner: BusStop,
    calendar: Calendar = AppCalendar.japan,
    nextDeparture: (BusRoute) -> Date?
  ) -> BusRoute {
    let isOutbound = calendar.component(.hour, from: date) < outboundEndHour
    let preferred = isOutbound
      ? BusRoute.route(from: homeStop, to: preferredPartner)
      : BusRoute.route(from: preferredPartner, to: homeStop)
    if let preferred, nextDeparture(preferred) != nil { return preferred }

    let sameDirection = BusRoute.allCases.filter {
      isOutbound ? $0.origin == homeStop : $0.destination == homeStop
    }
    return earliestRoute(among: sameDirection, nextDeparture: nextDeparture)
      ?? earliestRoute(among: BusRoute.allCases, nextDeparture: nextDeparture)
      ?? preferred
      ?? (isOutbound ? .mansionToStation : .stationToMansion)
  }

  /// 本日の運行日（午前4時区切り）に残っている、次の便の出発日時です。
  private static func nextDepartureToday(
    on route: BusRoute, at date: Date, calendar: Calendar, snapshots: [String: TimetableSnapshot]?
  ) -> Date? {
    guard let today = BusNotificationTimeCalculator.serviceDayStart(for: date, calendar: calendar),
          let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
    if let snapshots, snapshots[route.timetableID] == nil { return nil }
    return upcomingDepartures(
      on: route, from: date, limit: 1, before: tomorrow, calendar: calendar,
      snapshot: snapshots?[route.timetableID]
    ).first?.departureDate
  }

  private static func hasUpcomingService(
    on route: BusRoute, from date: Date, calendar: Calendar, snapshots: [String: TimetableSnapshot]?
  ) -> Bool {
    if let snapshots, snapshots[route.timetableID] == nil { return false }
    return !upcomingDepartures(
      on: route, from: date, limit: 1, calendar: calendar, snapshot: snapshots?[route.timetableID]
    ).isEmpty
  }

  // MARK: 先の時刻の表示をまとめて作る

  /// ある時刻に案内する経路と、そこから先の便です。
  struct PlannedDepartures {
    let date: Date
    let recommendation: RouteRecommendation
    let departures: [UpcomingBus]
  }

  /// ウィジェットに用意する表示の時刻です。いまと、続く毎分ちょうどの時刻を返します。
  ///
  /// 便は毎分ちょうどに出発するため、次の1分から欠かさず並べます。
  static func timelineDates(from now: Date, count: Int) -> [Date] {
    let secondsPerMinute: TimeInterval = 60
    let elapsed = now.timeIntervalSinceReferenceDate
    let currentMinute = (elapsed / secondsPerMinute).rounded(.down) * secondsPerMinute
    return [now] + (1..<max(count, 1)).map {
      Date(timeIntervalSinceReferenceDate: currentMinute + Double($0) * secondsPerMinute)
    }
  }

  /// 並んだ時刻のそれぞれで案内する経路と便を求めます。ウィジェットの先の表示に使います。
  ///
  /// 経路が変わりうるのは、案内中の便が出たときと時間帯が変わったときだけなので、
  /// そのときにだけ選び直します。
  static func plannedDepartures(
    at dates: [Date],
    location: CLLocation?,
    preferredPartner: BusStop,
    manualRoute: BusRoute?,
    limit: Int,
    calendar: Calendar = AppCalendar.japan,
    snapshots: [String: TimetableSnapshot]
  ) -> [PlannedDepartures] {
    var plans: [PlannedDepartures] = []
    for date in dates {
      if let last = plans.last,
         calendar.isDate(last.date, equalTo: date, toGranularity: .hour),
         last.departures.first.map({ $0.departureDate > date }) ?? true {
        plans.append(PlannedDepartures(
          date: date, recommendation: last.recommendation, departures: last.departures
        ))
        continue
      }
      let choice = recommendation(
        at: date, location: location, preferredPartner: preferredPartner,
        manualRoute: manualRoute, calendar: calendar, snapshots: snapshots
      )
      let snapshot = snapshots[choice.route.timetableID]
      plans.append(PlannedDepartures(
        date: date,
        recommendation: choice,
        departures: upcomingDepartures(
          on: choice.route, from: date, limit: limit, calendar: calendar, snapshot: snapshot
        )
      ))
    }
    return plans
  }
}

/// 現在地を1回だけ、決めた時間まで待って受け取ります。
///
/// 成功・失敗・時間切れのどれが先でも、待っている側へは1回だけ返します。
/// 測位そのものは外から渡すため、テストでは実際の位置情報を使わずに確かめられます。
@MainActor
final class OneShotLocationRequest {
  /// 測位を待つ上限です。ウィジェットは長く待つと、表示を作る前にシステムに止められます。
  nonisolated static let defaultTimeout: Duration = .seconds(4)

  private let timeout: Duration
  private let nowProvider: () -> Date
  private let start: () -> Void
  private let stop: () -> Void
  private var waiters: [CheckedContinuation<CLLocation?, Never>] = []
  private var timeoutTask: Task<Void, Never>?

  /// 結果を待っている依頼の数です。
  var waitingCount: Int { waiters.count }

  init(
    timeout: Duration = OneShotLocationRequest.defaultTimeout,
    nowProvider: @escaping () -> Date = Date.init,
    start: @escaping () -> Void,
    stop: @escaping () -> Void
  ) {
    self.timeout = timeout
    self.nowProvider = nowProvider
    self.start = start
    self.stop = stop
  }

  /// 使える位置を返します。取れない・古い・粗いときはnilです。
  func location(cached: CLLocation?) async -> CLLocation? {
    if let cached, BusSchedule.isReliable(cached, at: nowProvider()) { return cached }

    return await withCheckedContinuation { continuation in
      waiters.append(continuation)
      // 測位中に重なった依頼は、同じ結果を待ちます。
      guard waiters.count == 1 else { return }
      timeoutTask = Task { [weak self, timeout] in
        try? await Task.sleep(for: timeout)
        guard !Task.isCancelled, let self else { return }
        self.stop()
        self.finish(with: nil)
      }
      start()
    }
  }

  /// 測位の結果を渡します。待っている側がいなければ何もしません。
  func finish(with location: CLLocation?) {
    timeoutTask?.cancel()
    timeoutTask = nil
    let usable = location.flatMap { BusSchedule.isReliable($0, at: nowProvider()) ? $0 : nil }
    let finished = waiters
    waiters = []
    finished.forEach { $0.resume(returning: usable) }
  }
}
