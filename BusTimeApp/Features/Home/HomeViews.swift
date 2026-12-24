import SwiftUI

// MARK: - ヘッダー

/// ホーム画面上部の、アプリ名と各種操作をまとめた行です。
struct HomeHeaderBar: View {
  @Environment(\.sky) private var sky

  let hasScheduledNotification: Bool
  let notificationAction: () -> Void
  let settingsAction: () -> Void
  let helpAction: () -> Void

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) {
        brand
        actions
      }

      VStack(alignment: .leading, spacing: 12) {
        brand
        actions
          .dynamicTypeSize(...DynamicTypeSize.accessibility2)
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
    }
  }

  private var brand: some View {
    DynamicTypeStack(spacing: 8) {
      Image(systemName: "bus.fill")
        .dynamicFont(size: 16, relativeTo: .headline, weight: .medium)
        .foregroundStyle(sky.accentReadable)

      VStack(alignment: .leading, spacing: 2) {
        Text(L10n.Home.brandName)
          .dynamicFont(size: 16, relativeTo: .headline, weight: .semibold, design: .rounded)
          .foregroundStyle(sky.ink)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
        Text(L10n.Home.serviceName)
          .font(.caption2.weight(.medium))
          .foregroundStyle(sky.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    // 空の明るさやカード透明度に左右されず、文字との対比を確保します。
    .background(Capsule().fill(sky.surfaceOpaque))
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  private var actions: some View {
    HStack(spacing: 8) {
      SkyIconButton(
        systemImage: hasScheduledNotification ? "bell.badge.fill" : "bell",
        accessibilityLabel: L10n.Home.notificationsButton,
        isHighlighted: hasScheduledNotification,
        action: notificationAction
      )
      SkyIconButton(
        systemImage: "gearshape",
        accessibilityLabel: L10n.Home.settingsButton,
        action: settingsAction
      )
      SkyIconButton(
        systemImage: "questionmark",
        accessibilityLabel: L10n.Home.tutorialButton,
        action: helpAction
      )
    }
  }
}

struct RecommendedTrips: View {
  let showsServiceKind: Bool
  @Environment(\.dynamicTypeSize) private var size
  @Environment(\.sky) private var sky
  @Environment(\.isShortScreen) private var isShortScreen
  let trips: [HomeTripSearch.Trip]
  let search: HomeTripSearch
  let now: Date
  let outlook: NextTripOutlook?
  let scheduled: (Bus) -> Bool
  let select: (Bus) -> Void

  private func detail(_ trip: HomeTripSearch.Trip) -> String {
    if search.time == nil {
      let minutes = Int(ceil(trip.departure.timeIntervalSince(now) / 60))
      if minutes < 60 { return L10n.Countdown.minutes(minutes) }
      return L10n.Countdown.hoursMinutes(minutes / 60, minutes % 60)
    }
    let arrival = search.type == .arrival
    let delta = Int(abs((arrival ? trip.arrival : trip.departure).timeIntervalSince(search.target(at: now))) / 60)
    if delta == 0 { return L10n.When.onTime }
    return arrival ? L10n.When.before(delta) : L10n.When.after(delta)
  }

  var body: some View {
    if let best = trips.first {
      VStack(alignment: .leading, spacing: isShortScreen ? SkyMetrics.shortScreenSpacing : 10) {
        DynamicTypeStack(spacing: 6) {
          Text(L10n.When.best).accessibilityAddTraits(.isHeader).font(.headline).foregroundStyle(sky.accentReadable)
            .frame(maxWidth: .infinity, alignment: .leading)
          Text(detail(best)).font(.subheadline)
        }
        times(best, large: true)
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("next-bus-times")
        // 低い画面では、スクロールせずに押せるように通知の操作を補足より先に置きます。
        if isShortScreen {
          notifyButton(best)
          tripDetails(best)
        } else {
          tripDetails(best)
          notifyButton(best)
        }
        if trips.count > 1 {
          SkyDivider()
          Text(search.type == .arrival ? L10n.When.earlier : L10n.Result.followingTitle)
            .font(.subheadline.bold()).foregroundStyle(sky.inkSecondary)
          ForEach(Array(trips.dropFirst()), id: \.departure) { trip in
            Button { select(trip.bus) } label: {
              DynamicTypeStack(spacing: 8) {
                VStack(alignment: .leading) {
                  times(trip, large: false)
                  serviceBadge(trip)
                }
                Image(systemName: scheduled(trip.bus) ? "bell.fill" : "bell")
                  .foregroundStyle(sky.accentReadable)
              }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(SkyPressStyle())
            .accessibilityValue(scheduled(trip.bus) ? L10n.Result.rowLabelScheduled : "")
            .accessibilityHint(scheduled(trip.bus) ? L10n.Result.notifyScheduledHint : L10n.Result.notifyHint)
          }
        }
      }
      .foregroundStyle(sky.ink)
      .skyCard(padding: isShortScreen ? SkyMetrics.shortScreenCardPadding : 16)
    }
  }

  @ViewBuilder
  private func tripDetails(_ trip: HomeTripSearch.Trip) -> some View {
    serviceBadge(trip)
    if let outlook { outlookSummary(outlook) }
  }

  @ViewBuilder
  private func notifyButton(_ trip: HomeTripSearch.Trip) -> some View {
    if scheduled(trip.bus) {
      SkySecondaryButton(title: L10n.Result.notifyScheduled, systemImage: "bell.fill") { select(trip.bus) }
    } else {
      SkyPrimaryButton(title: L10n.Result.notify, systemImage: "bell") { select(trip.bus) }
    }
  }

  /// 乗るか、見送るかを選ぶための目安です。
  @ViewBuilder
  private func outlookSummary(_ outlook: NextTripOutlook) -> some View {
    // 運休日などで伝えることがなければ、空の行を残しません。
    if outlook.warning != nil || !outlook.details.isEmpty {
      VStack(alignment: .leading, spacing: 2) {
        if let warning = outlook.warning {
          Label(warning, systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline.bold()).foregroundStyle(sky.warning)
        }
        if !outlook.details.isEmpty {
          Text(outlook.details.joined(separator: " · "))
            .font(.caption).foregroundStyle(sky.inkSecondary)
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("next-bus-outlook")
    }
  }

  @ViewBuilder
  private func serviceBadge(_ trip: HomeTripSearch.Trip) -> some View {
    let bus = trip.bus
    let tint = bus.isShoppingService ? sky.warning : sky.accent
    if !showsServiceKind {
      Text([bus.note, L10n.TripKind.duration(bus.durationMinutes)].compactMap { $0 }.joined(separator: " · "))
        .font(.caption)
    } else {
      Label(bus.serviceDescription(fastestDirect: trip.fastestDirect), systemImage: bus.serviceSymbol)
      .font(.caption.weight(.semibold))
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 9).padding(.vertical, 4)
      .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
      .overlay(alignment: .leading) { Capsule().fill(tint).frame(width: 4) }
    }
  }

  private func times(_ trip: HomeTripSearch.Trip, large: Bool) -> some View {
    DynamicTypeStack(spacing: 8) {
      TripEndpointTime(stop: trip.bus.originName, text: trip.bus.departure,
                       suffix: L10n.Result.departureSuffix, large: large, day: dayLabel(trip.departure))
      if !size.isAccessibilitySize {
        Spacer(minLength: 0)
        Image(systemName: "arrow.right").font(.caption).foregroundStyle(sky.inkSecondary)
          .accessibilityHidden(true)
        Spacer(minLength: 0)
      }
      TripEndpointTime(stop: trip.bus.destinationName, text: trip.bus.arrival,
                       suffix: L10n.Result.arrivalSuffix, large: large, day: dayLabel(trip.arrival))
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private func dayLabel(_ date: Date) -> Date? {
    AppCalendar.japan.isDate(date, inSameDayAs: search.target(at: now)) ? nil : date
  }
}

struct TripEndpointTime: View {
  let stop: String
  let text: String
  let suffix: String
  var large = true
  var day: Date?

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      if large {
        Text(stop).font(.subheadline.weight(.semibold))
          .fixedSize(horizontal: false, vertical: true)
      }
      if let day {
        Text(day, format: .dateTime.month().day()).font(.caption)
      }
      HStack(alignment: .lastTextBaseline, spacing: 4) {
        Text(text).font(large ? .title.bold() : .title3.weight(.medium))
          .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
          .accessibilityLabel(large ? text : "\(stop) \(text)")
        Text(suffix).font(.caption)
      }
    }
  }
}

// MARK: - お知らせ

/// 運休や検索結果なしなど、便を表示できない場合のカードです。
struct NoticeCard: View {
  @Environment(\.sky) private var sky

  let title: String
  let message: String
  let systemImage: String
  let isWarning: Bool

  var body: some View {
    DynamicTypeStack(verticalAlignment: .top, spacing: 12) {
      Image(systemName: systemImage)
        .dynamicFont(size: 20, relativeTo: .title3, weight: .medium)
        .foregroundStyle(isWarning ? sky.warning : sky.inkSecondary)

      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .dynamicFont(size: 17, relativeTo: .headline, weight: .semibold, design: .rounded)
          .foregroundStyle(sky.ink)
          .fixedSize(horizontal: false, vertical: true)
        Text(message)
          .dynamicFont(size: 13, relativeTo: .footnote, weight: .regular)
          .foregroundStyle(sky.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard(padding: 20)
    .accessibilityElement(children: .combine)
  }
}
