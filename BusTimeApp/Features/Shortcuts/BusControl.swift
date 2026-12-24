import ActivityKit
import Foundation
import UserNotifications

extension BusSchedule.UpcomingBus {
  func lead(at now: Date, forPicker: Bool = false) -> Int? {
    let seconds = departureDate.timeIntervalSince(now)
    guard forPicker || seconds <= 3600 else { return nil }
    return Bus.activityReminderLead(seconds: seconds)
  }
}

@MainActor
enum BusControl {
  private static var busy = false
  private static var lastQuickAction = Date.distantPast
  private typealias Live = Activity<BusActivityAttributes>

  static func candidates(_ route: BusRoute, at now: Date, includeImminent: Bool = false) -> [BusSchedule.UpcomingBus]? {
    let cache = TimetableCacheStore.current.load()
    guard let snapshot = cache?.snapshots[route.timetableID] else { return nil }
    let departures = BusSchedule.upcomingDepartures(
      on: route, from: now, limit: includeImminent ? 2 : .max,
      before: now.addingTimeInterval(8 * 3600), snapshot: snapshot
    )
    if includeImminent { return departures }
    return departures.filter { $0.lead(at: now, forPicker: true) != nil }
  }

  // 発車直前の便も順番に含める。「次の次」が3本目にずれないようにする。
  static func presetTrip(_ preset: ControlDeparture, departures: [BusSchedule.UpcomingBus], now: Date) -> BusSchedule.UpcomingBus? {
    guard departures.indices.contains(preset.index) else { return nil }
    let trip = departures[preset.index]
    return trip.lead(at: now) == nil ? nil : trip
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
    for activity in Live.ongoing {
      await activity.endIfDeparted(at: now)
    }
    let active = Live.ongoing.first { $0.attributes.departureDate > now }
    // 別のボタンやアプリから始めた表示が残っていても、押した便へ切り替える。
    let replaced = preset.flatMap { preset in
      active?.attributes.controlPreset == route.timetableID + "." + preset.rawValue ? nil : active
    }
    // 便の順番が繰り上がっても、開始したボタンから停止できるようにする。
    if let active, replaced == nil {
      guard selected == nil, stopping == nil || stopping == active.id else { return L10n.BusControl.changed }
      // 通常画面で登録・変更された通知は解除しない。
      if let item = alerts.scheduledNotifications.first(where: {
        $0.belongsToControl(active.attributes.controlReminderID)
      }) {
        alerts.cancelNotification(for: item)
      }
      await active.end(nil, dismissalPolicy: .immediate)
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
    guard choices.contains(trip), let lead = trip.lead(at: start, forPicker: preset == nil) else {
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
      // 切り替え前のコントロールが付けた通知を引き継ぐときは、停止時に一緒に取り消せるようにする。
      controlReminderID: previous == nil || item.belongsToControl(replaced?.attributes.controlReminderID)
        ? item.registrationID : nil,
      controlPreset: preset.map { route.timetableID + "." + $0.rawValue },
      hasLaterBus: laterTrip(than: trip.departureDate, on: route, at: start) != nil
    )
    do {
      guard item.departureDate == trip.departureDate, item.notificationDate > Date(),
            Live.ongoing.allSatisfy({ $0.id == replaced?.id || $0.attributes.departureDate <= Date() }) else {
        throw BusNotificationSchedulingError.tooLate
      }
      let remaining = Int(ceil(trip.departureDate.timeIntervalSinceNow / 60))
      _ = try Live.request(attributes: attributes, content: attributes.content(remainingMinutes: remaining, isDeparted: false))
      // 新しい表示を始められたときだけ、前の表示と、それに付けた通知を外す。
      if let replaced {
        await replaced.end(nil, dismissalPolicy: .immediate)
        if let old = alerts.scheduledNotifications.first(where: {
          $0.id != item.id && $0.belongsToControl(replaced.attributes.controlReminderID)
        }) {
          alerts.cancelNotification(for: old)
        }
      }
      return L10n.Shortcut.alertScheduled(route.rawValue, bus.departure, item.minutesBefore)
    } catch {
      if previous == nil, alerts.notification(for: bus)?.belongsToControl(item.registrationID) == true {
        alerts.cancelNotification(for: item)
      }
      return (error as? BusNotificationSchedulingError)?.errorDescription ?? L10n.LiveActivity.startFailed
    }
  }

  // MARK: - 1本あとの便

  /// 1本あとの便を探す範囲です。Live Activityを表示できる長さに合わせます。
  private static let laterBusSearchRange: TimeInterval = 8 * 3600

  /// 指定した便の次に走る便です。その便が出たあとは、これから出る便を返します。
  static func laterTrip(
    than departureDate: Date, on route: BusRoute, at now: Date, snapshot: TimetableSnapshot? = nil
  ) -> BusSchedule.UpcomingBus? {
    guard let snapshot = snapshot ?? TimetableCacheStore.current.load()?.snapshots[route.timetableID] else { return nil }
    return BusSchedule.upcomingDepartures(
      on: route, from: max(now, departureDate), limit: 1,
      before: now.addingTimeInterval(laterBusSearchRange), snapshot: snapshot
    ).first
  }

  /// 切り替え先の便で使う通知の分数です。前の便と同じ分数が間に合わなければ、開始時と同じ基準で選びます。
  static func reminderMinutes(previous: Int?, departureDate: Date, now: Date) -> Int? {
    let remaining = departureDate.timeIntervalSince(now)
    if let previous, remaining > TimeInterval(previous * 60) + 60 { return previous }
    return Bus.activityReminderLead(seconds: remaining)
  }

  /// 表示中のLive Activityと通知を、1本あとの便へ切り替えます。
  ///
  /// 便の情報は表示の途中で書き換えられないため、新しい表示を始めてから前の表示を消します。
  /// 途中で失敗したときは、前の便の表示と通知をそのまま残します。
  static func switchToLaterBus(from activityID: String) async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    // 続けて押されたときや、すでに切り替わった表示のボタンでは何もしません。
    guard let current = Live.activities.first(where: { $0.id == activityID && $0.activityState != .dismissed }),
          let route = BusRoute(rawValue: current.attributes.routeName),
          let trip = laterTrip(than: current.attributes.departureDate, on: route, at: Date()) else { return }

    let alerts = NotificationViewModel.shared
    alerts.refresh()
    let old = current.attributes
    let oldAlert = alerts.scheduledNotifications.first {
      $0.busID == old.busID && $0.departureDate == old.departureDate
    }
    // 切り替え先の便にすでに通知があれば、その設定を優先します。
    let existingAlert = alerts.notification(for: trip.bus)
    let newAlert = existingAlert == nil
      ? await addAlert(for: trip, route: route, previousMinutes: oldAlert?.minutesBefore) : nil

    let now = Date()
    let attributes = BusActivityAttributes(
      busID: trip.bus.id, busDepartureTime: trip.departure, busArrivalTime: trip.arrival,
      originName: trip.bus.originName, destinationName: trip.bus.destinationName,
      departureDate: trip.departureDate, routeName: old.routeName,
      startedFromControl: old.startedFromControl,
      controlReminderID: old.startedFromControl == true ? newAlert?.registrationID : nil,
      controlPreset: old.controlPreset,
      hasLaterBus: laterTrip(than: trip.departureDate, on: route, at: now) != nil
    )
    do {
      let remaining = Int(ceil(trip.departureDate.timeIntervalSince(now) / 60))
      _ = try Live.request(attributes: attributes, content: attributes.content(remainingMinutes: remaining, isDeparted: false))
    } catch {
      AppLogger.notifications.error(
        "Switching the Live Activity failed: \(error.localizedDescription, privacy: .public)"
      )
      if let newAlert { alerts.cancelNotification(for: newAlert) }
      return
    }
    await current.end(nil, dismissalPolicy: .immediate)
    // 個別の通知を取り消すと、いつもの便の通知が戻ります。見送った日に鳴らないよう、先に止めます。
    await alerts.skipRoutine(
      routeName: old.routeName, departure: old.busDepartureTime, departureDate: old.departureDate
    )
    if let oldAlert { alerts.cancelNotification(for: oldAlert) }
  }

  /// 通知が許可されていないときや間に合わないときは、表示だけを切り替えられるようnilを返します。
  private static func addAlert(
    for trip: BusSchedule.UpcomingBus, route: BusRoute, previousMinutes: Int?
  ) async -> ScheduledBusNotification? {
    let permission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    let now = Date()
    guard permission == .authorized || permission == .provisional || permission == .ephemeral,
          let minutes = reminderMinutes(previous: previousMinutes, departureDate: trip.departureDate, now: now) else {
      return nil
    }
    return await withCheckedContinuation { continuation in
      NotificationViewModel.shared.scheduleNotification(
        for: trip.bus, routeName: route.rawValue, minutesBefore: minutes, now: now
      ) { continuation.resume(returning: try? $0.get()) }
    }
  }
}
