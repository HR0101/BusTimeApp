import ActivityKit
import CoreLocation
import Foundation
import UserNotifications

extension BusSchedule.UpcomingBus {
  func lead(at now: Date) -> Int? {
    let seconds = departureDate.timeIntervalSince(now)
    guard seconds > 60, seconds <= 3600 else { return nil }
    return seconds > 300 ? 5 : 1
  }
}

@MainActor
enum BusControl {
  private static var busy = false
  private static var lastQuickAction = Date.distantPast
  private static let ownerKey = "controlActivityReminder"
  private typealias Live = Activity<BusActivityAttributes>

  static func candidates(_ route: BusRoute, at now: Date, includeImminent: Bool = false) -> [BusSchedule.UpcomingBus]? {
    let cache = TimetableCacheStore.shared?.load() ?? TimetableCacheStore.standard.load()
    guard let snapshot = cache?.snapshots[route.timetableID] else { return nil }
    let departures = BusSchedule.upcomingDepartures(
      on: route, from: now, limit: 5, snapshot: snapshot
    )
    if includeImminent { return departures }
    return Array(departures.filter { $0.lead(at: now) != nil }.prefix(3))
  }

  // 発車直前の便も順番に含める。「次の次」が3本目にずれないようにする。
  static func presetTrip(_ preset: ControlDeparture, departures: [BusSchedule.UpcomingBus], now: Date) -> BusSchedule.UpcomingBus? {
    guard departures.indices.contains(preset.index) else { return nil }
    let trip = departures[preset.index]
    return trip.lead(at: now) == nil ? nil : trip
  }

  static func route(at now: Date) -> BusRoute {
    if let manual = SharedAppData.manualRoute { return manual }
    let manager = CLLocationManager()
    if [.authorizedAlways, .authorizedWhenInUse].contains(manager.authorizationStatus),
       let fix = manager.location, (0...150).contains(fix.horizontalAccuracy),
       abs(fix.timestamp.timeIntervalSince(now)) <= 120,
       let nearest = BusSchedule.nearestStop(to: fix) {
      let routes = BusRoute.allCases.filter { $0.origin == nearest }
      return routes.first { $0.destination == SharedAppData.preferredPartnerStop }
        ?? routes.first { $0.destination == .mansion } ?? .mansionToStation
    }
    return ShortcutRouteResolver.automaticRoute(at: now)
  }

  static func run(
    route: BusRoute,
    preset: ControlDeparture? = nil,
    selected: BusSchedule.UpcomingBus? = nil,
    expectedLead: Int? = nil,
    stopping: String? = nil
  ) async -> String {
    guard !busy else { return L10n.BusControl.busy }
    if preset != nil {
      guard Date().timeIntervalSince(lastQuickAction) > 1.5 else { return L10n.BusControl.busy }
      lastQuickAction = Date()
    }
    busy = true
    defer { busy = false }
    let alerts = NotificationViewModel.shared
    alerts.refresh()
    let now = Date()
    for activity in Live.activities where activity.attributes.startedFromControl == true && activity.attributes.departureDate <= now {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
    if let active = Live.activities.first(where: { $0.attributes.departureDate > now }) {
      // 便の順番が繰り上がっても、開始したボタンから停止できるようにする。
      if let preset, active.attributes.controlPreset != route.timetableID + "." + preset.rawValue {
        return L10n.LiveActivity.otherBusShowing
      }
      guard selected == nil, stopping == nil || stopping == active.id else { return L10n.BusControl.changed }
      // 通常画面で登録・変更された通知は解除しない。
      let owner = UserDefaults.standard.dictionary(forKey: ownerKey) as? [String: String]
      if let signature = owner?[active.id], let item = alerts.scheduledNotifications.first(where: {
        $0.id + "-\($0.notificationDate.timeIntervalSince1970)" == signature
      }) {
        alerts.cancelNotification(for: item)
      }
      await active.end(nil, dismissalPolicy: .immediate)
      UserDefaults.standard.removeObject(forKey: ownerKey)
      return L10n.BusControl.stopped
    }
    guard stopping == nil else { return L10n.BusControl.changed }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return L10n.LiveActivity.notPermitted }
    guard let choices = candidates(route, at: now, includeImminent: preset != nil) else { return L10n.Sync.openAppToSync }
    let trip: BusSchedule.UpcomingBus
    if let preset {
      guard let target = presetTrip(preset, departures: choices, now: now) else { return L10n.BusControl.presetUnavailable }
      trip = target
    } else if let selected {
      trip = selected
    } else {
      return L10n.BusControl.changed
    }
    let start = Date()
    guard choices.contains(trip), let lead = trip.lead(at: start) else {
      return L10n.BusControl.changed
    }
    let bus = trip.bus
    let previous = alerts.notification(for: bus)
    guard expectedLead == nil || expectedLead == (previous?.minutesBefore ?? lead) else {
      return L10n.BusControl.changed
    }
    if previous == nil && preset != nil {
      let permission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
      guard permission == .authorized || permission == .provisional || permission == .ephemeral else {
        return L10n.ScheduleError.notPermitted
      }
    }
    let item: ScheduledBusNotification
    if let previous {
      item = previous
    } else {
      do {
        item = try await withCheckedThrowingContinuation { callback in
          alerts.scheduleNotification(for: bus, routeName: route.rawValue, minutesBefore: lead, now: start) {
            callback.resume(with: $0)
          }
        }
      } catch {
        return error.localizedDescription
      }
    }
    let attributes = BusActivityAttributes(
      busID: bus.id, busDepartureTime: bus.departure, busArrivalTime: bus.arrival,
      originName: bus.originName, destinationName: bus.destinationName,
      departureDate: trip.departureDate, routeName: route.rawValue, startedFromControl: true,
      controlPreset: preset.map { route.timetableID + "." + $0.rawValue }
    )
    do {
      guard item.departureDate == trip.departureDate, item.notificationDate > Date(),
            Live.activities.allSatisfy({ $0.attributes.departureDate <= Date() }) else {
        throw BusNotificationSchedulingError.tooLate
      }
      let remaining = Int(ceil(trip.departureDate.timeIntervalSinceNow / 60))
      let live = try Live.request(attributes: attributes, content: attributes.content(remainingMinutes: remaining, isDeparted: false))
      if previous == nil {
        let signature = item.id + "-\(item.notificationDate.timeIntervalSince1970)"
        UserDefaults.standard.set([live.id: signature], forKey: ownerKey)
      }
      return L10n.Shortcut.alertScheduled(route.rawValue, bus.departure, item.minutesBefore)
    } catch {
      if previous == nil { alerts.cancelNotification(for: item) }
      return (error as? BusNotificationSchedulingError)?.errorDescription ?? L10n.LiveActivity.startFailed
    }
  }
}
