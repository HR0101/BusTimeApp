import SwiftUI

struct NotificationOptionsView: View {
  let bus: Bus
  let routeName: String
  let tripReport: TimetableTripReport?
  let scheduledNotification: ScheduledBusNotification?
  let routine: RoutineBusNotice?
  let routineUpdateFailed: Bool
  let nextRoutineDate: Date?
  let canAddRoutine: Bool
  let permissionStatus: BusNotificationPermission
  let isTrackingBus: Bool
  let hasLiveActivity: Bool
  let isLiveActivityEnabled: Bool
  let isLiveActivityAvailable: Bool
  let onOpenNotificationSettings: () -> Void
  let onSchedule: (Int) -> Void
  let onSetRoutine: (Int) -> Void
  let onRemoveRoutine: () -> Void
  let onStartLiveActivity: () -> Void
  let onEndLiveActivity: () -> Void

  @Environment(\.dismiss) private var dismiss
  @Environment(\.sky) private var sky
  @Environment(\.skyWeather) private var skyWeather
  @Environment(\.skyCardOpacity) private var cardOpacity
  @State private var presentedTripReport: TimetableTripReport?

  /// 選べる通知タイミングです。
  private let reminderMinutes = [5, 10, 15]
  /// 通知タイミングの行の角丸半径です。
  private let rowRadius: CGFloat = 16
  /// 通知タイミングの行の内側の余白です。
  private let rowPadding: CGFloat = 16
  /// 押せない部品の中身の濃さです。
  private let disabledContentOpacity: Double = 0.48
  /// 大きなボタンの高さです。
  private let largeButtonHeight: CGFloat = 48

  var body: some View {
    NavigationStack {
      ScrollView(showsIndicators: false) {
        VStack(alignment: .leading, spacing: SkyMetrics.sectionSpacing) {
          busSummary
          localNotificationSection
          if runsOnRegularWeekday { routineSection }
          TimelineView(.everyMinute) { _ in
            if isTrackingBus || bus.canStartActivity(at: AppDate.now()) { liveActivitySection }
          }
        }
        .padding(.horizontal, SkyMetrics.screenPadding)
        .padding(.top, 16)
        .padding(.bottom, 32)
      }
      .background(SkyBackground())
      .navigationTitle(L10n.Options.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .navigationBarTrailing) {
          Button(L10n.Common.close) { dismiss() }
            .fontWeight(.semibold)
            .foregroundStyle(sky.accentReadable)
        }
      }
    }
    .sheet(item: $presentedTripReport) { report in
      InquiryView(tripReport: report)
        .environment(\.sky, sky)
        .environment(\.skyWeather, skyWeather)
        .environment(\.skyCardOpacity, cardOpacity)
        .presentationDragIndicator(.visible)
    }
  }

  // MARK: - 対象の便

  private var busSummary: some View {
    let showsSelectedRoute = routeName != bus.stopSummary
    return VStack(alignment: .leading, spacing: 8) {
      SkySectionLabel(text: L10n.Options.targetSection)

      if let service = bus.scheduledServiceDate,
         let boundary = AppCalendar.japan.date(bySettingHour: BusNotificationTimeCalculator.serviceDayBoundaryHour,
                                              minute: 0, second: 0, of: service),
         let date = BusNotificationTimeCalculator.departureDateForCurrentServiceDay(for: bus.departure, from: boundary) {
        Text(date, format: .dateTime.month().day().weekday(.wide))
          .font(.subheadline).foregroundStyle(sky.ink)
      }
      HStack(alignment: .lastTextBaseline, spacing: 4) {
        Text(bus.departure)
          .dynamicFont(size: 32, relativeTo: .title, weight: .semibold, design: .rounded)
          .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
          .foregroundStyle(sky.ink)
        Text(L10n.Result.departureSuffix)
          .dynamicFont(size: 13, relativeTo: .footnote, weight: .medium)
          .foregroundStyle(sky.inkSecondary)
      }

      Text(showsSelectedRoute ? L10n.Options.tripStops(bus.stopSummary) : bus.stopSummary)
        .dynamicFont(size: 13, relativeTo: .footnote, weight: .regular)
        .foregroundStyle(sky.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)

      if !bus.intermediateStops.isEmpty {
        SkyNoticeRow(
          message: L10n.Options.intermediateStops(
            bus.intermediateStops.map(\.name).joined(separator: L10n.Common.listSeparator)
          ),
          systemImage: "mappin.and.ellipse"
        )
      }

      // 便の停留所の並びと選んでいる経路が同じなら、同じ文を2回並べません。
      // 経由便のように両者が違うときだけ、どの経路の便かを添えます。
      if showsSelectedRoute {
        Text(L10n.Options.selectedRoute(routeName))
          .dynamicFont(size: 12, relativeTo: .caption, weight: .regular)
          .foregroundStyle(sky.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }

      if let tripReport {
        Button {
          presentedTripReport = tripReport
        } label: {
          Label(L10n.Report.title, systemImage: "exclamationmark.bubble")
            .font(.subheadline)
            .frame(minHeight: SkyMetrics.minimumTapSize, alignment: .leading)
        }
        .tint(sky.accentReadable)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard()
  }

  // MARK: - 通常の通知

  private var localNotificationSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 8) {
        SkySectionLabel(text: L10n.Options.standardSection)

        if let scheduledNotification {
          Text(L10n.Options.currentSetting(scheduledNotification.notificationDescription))
            .dynamicFont(size: 13, relativeTo: .footnote, weight: .medium)
            .foregroundStyle(sky.accentReadable)
            .fixedSize(horizontal: false, vertical: true)
          Text(L10n.Options.onlyOnePerBus)
            .dynamicFont(size: 12, relativeTo: .caption, weight: .regular)
            .foregroundStyle(sky.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .skyCaptionSurface(sky)

      ForEach(reminderMinutes, id: \.self) { minutes in
        reminderButton(minutes: minutes)
      }

      if permissionStatus == .denied {
        VStack(alignment: .leading, spacing: 4) {
          SkyNoticeRow(
            message: L10n.Options.notPermitted,
            systemImage: "exclamationmark.circle.fill",
            isWarning: true
          )
          Button(action: onOpenNotificationSettings) {
            Text(L10n.Options.allowInSettings)
              .dynamicFont(size: 13, relativeTo: .footnote, weight: .medium, design: .rounded)
              .foregroundStyle(sky.accentReadable)
              .frame(maxWidth: .infinity, minHeight: SkyMetrics.minimumTapSize, alignment: .leading)
              .contentShape(Rectangle())
          }
        }
        .skyCaptionSurface(sky)
      }

      SkyNoticeRow(message: L10n.Options.timetableCaveat)
        .skyCaptionSurface(sky)
    }
  }

  private func reminderButton(minutes: Int) -> some View {
    let now = AppDate.now()
    let schedule = BusNotificationTimeCalculator.notificationDate(
      for: bus.departure,
      minutesBefore: minutes,
      from: now,
      serviceDate: bus.scheduledServiceDate
    )
    let isAvailable = schedule != nil
    let detail: String
    if let schedule {
      detail = L10n.Options.notificationTime(
        BusNotificationTimeCalculator.displayString(schedule.notificationDate)
      )
    } else if bus.scheduledServiceDate != nil ||
      BusNotificationTimeCalculator.nextDepartureDate(for: bus.departure, from: now) != nil {
      detail = L10n.Options.notificationTimePassed
    } else {
      detail = L10n.Options.notAvailable
    }

    return Button {
      onSchedule(minutes)
    } label: {
      DynamicTypeStack(spacing: 12) {
        Image(systemName: isAvailable ? "bell" : "bell.slash")
          .dynamicFont(size: 16, relativeTo: .body, weight: .medium)
          .foregroundStyle(sky.inkSecondary)
          .accessibilityHidden(true)

        VStack(alignment: .leading, spacing: 4) {
          Text(L10n.Options.minutesBefore(minutes))
            .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
            .foregroundStyle(isAvailable ? sky.ink : sky.inkSecondary)
          Text(detail)
          .dynamicFont(size: 12, relativeTo: .caption, weight: .regular)
          .foregroundStyle(sky.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        if isAvailable {
          Image(systemName: "chevron.right")
            .font(.caption.weight(.medium))
            .foregroundStyle(sky.inkSecondary)
            .accessibilityHidden(true)
        }
      }
      .skyCard(radius: rowRadius, padding: rowPadding)
    }
    .buttonStyle(SkyPressStyle())
    .disabled(!isAvailable)
  }

  // MARK: - いつもの便

  /// 土日や祝日の特別便は、平日に毎回走る便ではないため登録の対象にしません。
  private var runsOnRegularWeekday: Bool {
    bus.scheduledServiceDate.map { BusServiceCalendar.isServiceDay($0) } ?? false
  }

  private var routineSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      SkySectionLabel(text: L10n.Routine.section)

      Text(L10n.Routine.description)
        .dynamicFont(size: 13, relativeTo: .footnote, weight: .regular)
        .foregroundStyle(sky.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)

      if let routine {
        RoutineStatusText(notice: routine, nextDate: nextRoutineDate, updateFailed: routineUpdateFailed)
      }

      if routine != nil || canAddRoutine {
        routineMenu
      } else {
        SkyNoticeRow(message: L10n.Routine.limit(RoutineBusNotice.maximumCount))
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard()
  }

  private var routineMenu: some View {
    Menu {
      ForEach(reminderMinutes, id: \.self) { minutes in
        Button {
          onSetRoutine(minutes)
        } label: {
          if !routineUpdateFailed && routine?.minutesBefore == minutes {
            Label(L10n.Options.minutesBefore(minutes), systemImage: "checkmark")
          } else {
            Text(L10n.Options.minutesBefore(minutes))
          }
        }
      }
      if routine != nil {
        Divider()
        Button(L10n.Routine.remove, systemImage: "trash", role: .destructive, action: onRemoveRoutine)
      }
    } label: {
      Label(
        routine.map {
          routineUpdateFailed ? L10n.Routine.requested($0.minutesBefore) : L10n.Routine.current($0.minutesBefore)
        } ?? L10n.Routine.register,
        systemImage: routineUpdateFailed ? "exclamationmark.triangle" : (routine == nil ? "repeat" : "checkmark.circle.fill")
      )
      .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
      .foregroundStyle(routine == nil ? sky.ink : sky.accentReadable)
      .frame(maxWidth: .infinity, minHeight: largeButtonHeight)
      .background(
        RoundedRectangle(cornerRadius: SkyMetrics.innerRadius, style: .continuous)
          .stroke(sky.accentReadable.opacity(0.5), lineWidth: SkyMetrics.borderWidth)
      )
      .contentShape(Rectangle())
    }
    .accessibilityIdentifier("routine-menu")
  }

  // MARK: - Live Activity

  private var liveActivitySection: some View {
    VStack(alignment: .leading, spacing: 12) {
      SkySectionLabel(text: "Live Activity")

      Text(L10n.Options.liveActivityDescription)
        .dynamicFont(size: 13, relativeTo: .footnote, weight: .regular)
        .foregroundStyle(sky.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)

      liveActivityStatusText
      liveActivityControl
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard()
  }

  @ViewBuilder
  private var liveActivityStatusText: some View {
    if !isLiveActivityAvailable {
      SkyNoticeRow(
        message: L10n.Options.liveActivityUnavailable,
        systemImage: "exclamationmark.circle.fill",
        isWarning: true
      )
    } else if !isLiveActivityEnabled {
      SkyNoticeRow(message: L10n.Options.autoStartOff)
    } else if let scheduledNotification {
      Text(L10n.Options.existingAlertKept(scheduledNotification.minutesBefore))
        .dynamicFont(size: 12, relativeTo: .caption, weight: .medium)
        .foregroundStyle(sky.accentReadable)
        .fixedSize(horizontal: false, vertical: true)
    } else {
      Text(L10n.Options.autoStartDescription)
        .dynamicFont(size: 12, relativeTo: .caption, weight: .medium)
        .foregroundStyle(sky.accentReadable)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder
  private var liveActivityControl: some View {
    if isTrackingBus {
      Button(action: onEndLiveActivity) {
        Label(L10n.Options.endThisDisplay, systemImage: "stop.circle")
          .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
          .foregroundStyle(sky.ink)
          .frame(maxWidth: .infinity, minHeight: largeButtonHeight)
          .background(
            RoundedRectangle(cornerRadius: SkyMetrics.innerRadius, style: .continuous)
              .stroke(sky.warning.opacity(0.5), lineWidth: SkyMetrics.borderWidth)
          )
      }
      .buttonStyle(SkyPressStyle())
    } else if !hasLiveActivity {
      let lead = bus.activityReminderLead(at: AppDate.now())
      let available = isLiveActivityAvailable && (scheduledNotification != nil || lead != nil)
      Button(action: onStartLiveActivity) {
        Label(
          scheduledNotification == nil
            ? (lead.map { L10n.Options.startWithAlert($0) } ?? L10n.Options.notificationTimePassed)
            : L10n.Options.startKeepingAlert,
          systemImage: "lock.rectangle.on.rectangle"
        )
        .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
        .foregroundStyle(sky.accentInk)
        .frame(maxWidth: .infinity, minHeight: largeButtonHeight)
        .background(
          RoundedRectangle(cornerRadius: SkyMetrics.innerRadius, style: .continuous)
            .fill(sky.accent)
        )
      }
      .buttonStyle(SkyPressStyle())
      .disabled(!available)
      .opacity(available ? 1 : disabledContentOpacity)
    } else {
      SkyNoticeRow(message: L10n.Options.otherBusShowing)
    }
  }
}

/// いつもの便の次のお知らせと、鳴らせないときの理由です。
struct RoutineStatusText: View {
  @Environment(\.sky) private var sky

  let notice: RoutineBusNotice
  let nextDate: Date?
  let updateFailed: Bool

  var body: some View {
    if notice.isMissing {
      warning(L10n.Routine.missing)
    } else if let nextDate {
      VStack(alignment: .leading, spacing: 4) {
        Text(L10n.Routine.next(BusNotificationTimeCalculator.displayString(nextDate)))
          .dynamicFont(size: 13, relativeTo: .footnote, weight: .medium)
          .foregroundStyle(sky.accentReadable)
        if updateFailed { warning(L10n.Routine.updateFailed) }
        Text(L10n.Routine.rolling)
          .dynamicFont(size: 12, relativeTo: .caption, weight: .regular)
          .foregroundStyle(sky.inkSecondary)
      }
      .fixedSize(horizontal: false, vertical: true)
    } else {
      warning(L10n.Routine.notRegistered)
    }
  }

  private func warning(_ message: String) -> some View {
    SkyNoticeRow(message: message, systemImage: "exclamationmark.circle.fill", isWarning: true)
  }
}
