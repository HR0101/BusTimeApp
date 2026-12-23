import CoreLocation
import SwiftUI
import WidgetKit

/// ホーム画面に置く「次のバス」ウィジェットです。
///
/// アプリを開かなくても、次の便とその次の便が分かるようにします。
/// どの経路を出すかは現在地から決め、位置情報が使えないときは
/// 時間帯と前回の行き先から決めます。
struct NextBusWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: SharedAppData.widgetKind, provider: NextBusProvider()) { entry in
      NextBusWidgetView(entry: entry)
        .widgetContainerBackground()
    }
    .configurationDisplayName(L10n.Widget.displayName)
    .description(L10n.Widget.description)
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
  }
}

private extension View {
  /// ウィジェットの地を敷きます。
  ///
  /// iOS 17からは、ウィジェット自身が地を宣言する形に変わりました。
  /// 16でも動かす必要があるので、使える場合だけ敷きます。
  @ViewBuilder
  func widgetContainerBackground() -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(.fill.tertiary, for: .widget)
    } else {
      self
    }
  }
}

// MARK: - 表示する内容

/// ウィジェットが1回の表示で使うデータです。
struct NextBusEntry: TimelineEntry {
  let date: Date
  let route: BusRoute
  /// 現在地から経路が決まったかどうかです。決め方を小さく添えるために持ちます。
  let isFromLocation: Bool
  /// これから出発する便です。早い順に入ります。
  let departures: [BusSchedule.UpcomingBus]
  let needsTimetable: Bool

  var next: BusSchedule.UpcomingBus? { departures.first }
  var emptyMessage: String { needsTimetable ? L10n.Sync.openAppToSync : L10n.Widget.noService }
  var following: BusSchedule.UpcomingBus? {
    departures.count > 1 ? departures[1] : nil
  }

  /// 見本として出す内容です。ウィジェットを選ぶ画面で使われます。
  static func placeholder(at date: Date = Date()) -> NextBusEntry {
    let route = BusRoute.mansionToStation
    return NextBusEntry(
      date: date,
      route: route,
      isFromLocation: false,
      departures: [],
      needsTimetable: true
    )
  }
}

// MARK: - 表示を組み立てる

struct NextBusProvider: TimelineProvider {
  /// 1回の表示に出す便の数です。「次」と「その次」を出します。
  private static let displayedDepartureCount = 2
  /// 1分ごとの表示を、何分先まで用意しておくかです。
  /// システムが作り直しに来られなくても、この時間は残り時間が正しく進みます。
  private static let plannedMinuteCount = 120

  func placeholder(in context: Context) -> NextBusEntry {
    NextBusEntry.placeholder()
  }

  func getSnapshot(in context: Context, completion: @escaping (NextBusEntry) -> Void) {
    Task {
      let now = Date()
      completion(await makeEntries(at: [now]).first ?? NextBusEntry.placeholder(at: now))
    }
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<NextBusEntry>) -> Void) {
    Task {
      let now = Date()
      // 出発までの時間は分単位で出すので、1分ごとの表示をまとめて用意します。
      // 便が出発した時点で「次」と「その次」が繰り上がるのも、この並びで表せます。
      let calendar = Calendar.current
      let firstMinute = calendar.date(
        bySetting: .second,
        value: 0,
        of: now
      ) ?? now
      let laterDates = (1..<Self.plannedMinuteCount).compactMap {
        calendar.date(byAdding: .minute, value: $0, to: firstMinute)
      }

      let planned = await makeEntries(at: [now] + laterDates)
      let hasDepartures = planned.first?.next != nil
      // 案内できる便がなければ、同じ表示を並べずに1つだけ出します。
      let entries = hasDepartures ? Array(planned.prefix { $0.next != nil }) : Array(planned.prefix(1))

      // 用意した分を出しきったら、そこで作り直してもらいます。
      let reloadDate = hasDepartures
        ? max(entries.last?.date ?? now, now.addingTimeInterval(60))
        : now.addingTimeInterval(60 * 60)
      completion(Timeline(entries: entries, policy: .after(reloadDate)))
    }
  }

  /// 現在地と設定から、それぞれの時刻に表示する内容を作ります。
  private func makeEntries(at dates: [Date]) async -> [NextBusEntry] {
    // 自分で選んだ経路があるときは、アプリと食い違わないようそれを使います。
    // その場合は現在地を使わないので、測位を待ちません。
    let manualRoute = SharedAppData.manualRoute
    let location = manualRoute == nil ? await WidgetLocationProvider.shared.currentLocation() : nil
    let cached = TimetableCacheStore.current.load()?.snapshots ?? [:]
    return BusSchedule.plannedDepartures(
      at: dates,
      location: location,
      preferredPartner: SharedAppData.preferredPartnerStop,
      manualRoute: manualRoute,
      limit: Self.displayedDepartureCount,
      snapshots: cached
    ).map { plan in
      NextBusEntry(
        date: plan.date,
        route: plan.recommendation.route,
        isFromLocation: plan.recommendation.source == .location,
        departures: plan.departures,
        needsTimetable: cached[plan.recommendation.route.timetableID] == nil
      )
    }
  }
}

// MARK: - 現在地

/// ウィジェットから現在地を1回だけ取りに行くための入れ物です。
///
/// ウィジェットは自分で位置情報の許可を求められません。
/// アプリが許可を得ている場合にだけ使えるので、使えるかどうかを先に確かめます。
/// 測位の通知はCLLocationManagerを作ったスレッドへ届くため、メインに固定します。
@MainActor
private final class WidgetLocationProvider: NSObject, CLLocationManagerDelegate {
  /// 複数の大きさのウィジェットが同時に作られても、測位は1回にまとめます。
  static let shared = WidgetLocationProvider()

  private let manager = CLLocationManager()
  private lazy var request = OneShotLocationRequest(
    start: { [manager] in manager.requestLocation() },
    stop: { [manager] in manager.stopUpdatingLocation() }
  )

  private override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
  }

  /// 現在地です。取れない・古い・粗いときはnilを返します。
  func currentLocation() async -> CLLocation? {
    guard manager.isAuthorizedForWidgetUpdates else { return nil }
    return await request.location(cached: manager.location)
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    let location = locations.last
    Task { @MainActor in request.finish(with: location) }
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    Task { @MainActor in request.finish(with: nil) }
  }
}
