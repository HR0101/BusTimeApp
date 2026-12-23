import SwiftUI

/// 同じ時台の便をまとめた単位です。
private struct TimetableHour: Identifiable {
  /// 0〜23の時です。深夜便もそのままの値で持ちます。
  let hour: Int
  /// その時台の便を、分の早い順に並べたものです。
  let buses: [Bus]

  var id: Int { hour }

  /// 運行日の並び順です。
  /// 午前4時より前の便は前日の続きなので、一覧では最後に置きます。
  var serviceOrder: Int {
    hour < BusNotificationTimeCalculator.serviceDayBoundaryHour ? hour + 24 : hour
  }
}

/// 選択中の経路の全便を時刻表として一覧するタブです。
///
/// 駅の時刻表と同じく、時を行、分をその中のマスとして並べます。
/// マスをタップすると、その便の通知を設定できます。
struct TimetableTabView: View {
  @Environment(\.sky) private var sky
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  /// iPhoneの「色を使わず区別」設定です。
  /// オンのときは、色だけで示していた状態に形の手がかりを足します。
  @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
  /// iPhoneの「ボタンの形」設定です。
  @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes

  @Environment(\.verticalSizeClass) private var verticalSizeClass
  @State private var didScrollInitially = false
  @Binding var filter: TripFilter
  @ObservedObject var viewModel: HomeViewModel
  let scheduledBusIDs: Set<String>
  let onSelectBus: (Bus) -> Void
  @Binding var selectedDay: Date?
  let baseDay: Date
  let displayDay: Date

  private var isCurrentDay: Bool {
    guard let start = BusNotificationTimeCalculator.serviceDayStart(for: viewModel.availabilityReferenceDate)
    else { return false }
    return AppCalendar.japan.isDate(displayDay, inSameDayAs: start)
  }
  private var closed: Bool { viewModel.isClosed(on: displayDay) }

  /// 分のマス1つの高さです。指で押せる大きさを確保します。
  /// 横幅は画面いっぱいに広げるため、列数から割り出します。
  private let cellSize: CGFloat = 44
  /// 時のラベルの幅です。文字の大きさに合わせて広げ、2桁の時が欠けないようにします。
  @ScaledMetric(relativeTo: .body) private var hourLabelWidth: CGFloat = 24
  /// 時のラベルと分のマスのあいだの間隔です。
  private let hourLabelSpacing: CGFloat = 8
  /// マス同士の間隔です。
  private let cellSpacing: CGFloat = 2
  /// 行の左右の余白です。
  private let rowPadding: CGFloat = 8
  /// 行の上下の余白です。
  private let rowVerticalPadding: CGFloat = 4
  /// マスの角丸半径です。
  private let cellRadius: CGFloat = SkyMetrics.controlRadius
  /// 画面左右の余白です。マスの幅を稼ぐため、他の画面より狭くしています。
  private var horizontalPadding: CGFloat {
    dynamicTypeSize.isAccessibilitySize ? SkyMetrics.compactScreenPadding : 16
  }

  /// 1行に並べる分のマスの数です。
  /// 最も便の多い時台が6便なので、折り返しが起きないよう6列に固定します。
  private var columnCount: Int {
    dynamicTypeSize.isAccessibilitySize ? 4 : 6
  }

  private var visibleBuses: [Bus] {
    let buses = viewModel.timetableForDisplay(on: displayDay)
    return viewModel.selectedRoute.offersTripFilter ? buses.filter(filter.includes) : buses
  }

  // 現在時刻へ自動スクロールしても経路を変更できるようにする。
  // 横向きや大きな文字では表の表示領域を優先し、カードも一緒にスクロールする。
  private var pinsRoute: Bool {
    !dynamicTypeSize.isAccessibilitySize && verticalSizeClass != .compact
  }

  private var routeCard: some View {
    RouteHeaderCard(viewModel: viewModel, locationAction: viewModel.useCurrentLocationForRoute,
                    showsLocationDetails: false)
  }

  var body: some View {
    VStack(spacing: 0) {
      if pinsRoute {
        VStack(spacing: 8) {
          routeCard
          header
        }
        .frame(maxWidth: SkyMetrics.contentMaxWidth)
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, 8)
      }
      timetable
    }
  }

  private var timetable: some View {
    ScrollViewReader { proxy in
      ScrollView(showsIndicators: false) {
        VStack(alignment: .leading, spacing: SkyMetrics.sectionSpacing) {
          if !pinsRoute {
            routeCard
            header
          }
          TimetableSyncBanner(viewModel: viewModel)
          if viewModel.hasTimetableData {
            if closed {
              NoticeCard(title: L10n.Timetable.serviceNoticeTitle, message: L10n.Timetable.closed,
                         systemImage: "calendar.badge.exclamationmark", isWarning: true)
              if let next = viewModel.nextTimetableDay(after: displayDay) {
                Button(L10n.Timetable.nextService) { selectedDay = next }
                  .buttonStyle(.borderedProminent)
              }
            } else if visibleBuses.isEmpty {
              NoticeCard(
                title: L10n.Timetable.emptyTitle,
                message: filter == .all || viewModel.timetableForDisplay(on: displayDay).isEmpty ? L10n.Timetable.emptyMessage : L10n.TripKind.empty,
                systemImage: "bus",
                isWarning: false
              )
            } else {
              timetableGrid
              legend
            }
          } else {
            TimetableEmptyState(viewModel: viewModel)
          }
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.top, pinsRoute ? 0 : 8)
        .padding(.bottom, SkyMetrics.scrollBottomInset)
        // 横に広い画面では、1行が長くなりすぎないところで幅を止めて中央に置きます。
        .frame(maxWidth: SkyMetrics.contentMaxWidth)
        .frame(maxWidth: .infinity)
      }
      .onChange(of: baseDay) { _, _ in selectedDay = nil }
      .onChange(of: displayDay) { _, _ in
        if let first = hourGroups.first, pinsRoute { proxy.scrollTo(first.hour, anchor: .top) }
      }
      // 別の経路の表に、前の経路で見ていた位置を引き継がないようにします。
      .onChange(of: viewModel.selectedRoute) { _, _ in scrollToNextBus(proxy) }
      // 絞り込むと行が減り、元の位置のままでは次の便が上へ隠れることがあります。
      .onChange(of: filter) { _, _ in scrollToNextBus(proxy) }
      // 初回の取得を待つあいだに開いていた場合は、表が出た時点で位置を合わせます。
      .onChange(of: viewModel.hasTimetableData) { _, _ in scrollInitially(proxy) }
      .onAppear { scrollInitially(proxy) }
    }
    .refreshable { await viewModel.refreshTimetables(force: true) }
  }

  /// 経路や便の種類を切り替えたときに、次の便がある時台を表示します。
  /// カードも一緒に動く表示では、操作した場所から離れないよう位置を変えません。
  private func scrollToNextBus(_ proxy: ScrollViewProxy) {
    guard pinsRoute, let hour = initialScrollHour ?? hourGroups.first?.hour else { return }
    proxy.scrollTo(hour, anchor: .center)
  }

  /// 開いたときに一度だけ、次の便がある時台を表示します。
  private func scrollInitially(_ proxy: ScrollViewProxy) {
    guard !didScrollInitially, let hour = initialScrollHour else { return }
    didScrollInitially = true
    proxy.scrollTo(hour, anchor: .center)
  }

  // MARK: - 見出し

  private var header: some View {
    VStack(alignment: .leading, spacing: 8) {
      DynamicTypeStack(spacing: 4) {
        SkySectionLabel(text: L10n.Timetable.title)
          .frame(maxWidth: .infinity, alignment: .leading)
        Text(L10n.Timetable.serviceCount(visibleBuses.count))
          .font(.footnote.monospacedDigit())
          .foregroundStyle(sky.inkSecondary)
      }
      ServiceDayPicker(
        now: viewModel.availabilityReferenceDate,
        selected: displayDay,
        tripFilter: viewModel.selectedRoute.offersTripFilter ? $filter : nil,
        resetTitle: L10n.Timetable.backToToday,
        reset: { selectedDay = AppCalendar.japan.startOfDay(for: viewModel.availabilityReferenceDate) },
        select: { selectedDay = $0 }
      )
      if selectedDay == nil && displayDay != baseDay {
        SkyNoticeRow(message: L10n.Timetable.showingNext, systemImage: "calendar")
      } else if showsNotificationHint {
        SkyNoticeRow(message: L10n.Timetable.notificationHintTitle, systemImage: "bell")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard(padding: 12)
  }

  /// 通知の操作の仕方を案内するかどうかです。
  /// 1件でも設定されていれば、もう操作を知っているので表示しません。
  private var showsNotificationHint: Bool {
    !visibleBuses.isEmpty
      && scheduledBusIDs.isEmpty
      && !closed
  }

  // MARK: - 時刻表

  private var timetableGrid: some View {
    let groups = hourGroups
    return VStack(spacing: 0) {
      ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
        hourRow(group)
          .id(group.hour)

        if index < groups.count - 1 {
          SkyDivider()
        }
      }
    }
    .skyCard(padding: 0, isDense: true)
    .accessibilityIdentifier("timetable-grid")
  }

  /// 1つの時台を、時のラベルと分のマスで表します。
  private func hourRow(_ group: TimetableHour) -> some View {
    let isCurrentHour = isCurrentDay && group.hour == currentHour

    return HStack(alignment: .top, spacing: hourLabelSpacing) {
      // 時刻の数字そのものです。翻訳の対象ではないので verbatim で渡します。
      Text(verbatim: "\(group.hour)")
        .dynamicFont(size: 16, relativeTo: .body, weight: .semibold, design: .rounded)
        .monospacedDigit()
        .foregroundStyle(isCurrentHour ? sky.accentReadable : sky.inkSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: hourLabelWidth, alignment: .trailing)
        .frame(minHeight: cellSize)

      LazyVGrid(
        columns: Array(
          repeating: GridItem(.flexible(), spacing: cellSpacing),
          count: columnCount
        ),
        alignment: .leading,
        spacing: cellSpacing
      ) {
        ForEach(group.buses) { bus in
          minuteCell(bus)
        }
      }
      // 残りの幅をすべて使い、マスを画面いっぱいに広げます。
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.horizontal, rowPadding)
    .padding(.vertical, rowVerticalPadding)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(isCurrentHour ? sky.accentSoft : Color.clear)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(L10n.Timetable.hourAccessibility(group.hour))
  }

  /// 1便を表す分のマスです。押すとその便の通知を設定できます。
  private func minuteCell(_ bus: Bus) -> some View {
    let showKind = viewModel.selectedRoute.offersTripFilter
    let isScheduled = scheduledBusIDs.contains(bus.id)
    let isRecommended = isCurrentDay && viewModel.searchResults.contains { $0.id == bus.id }
    // 出発済みの便は控えめにしますが、翌日の同じ便に通知できるので読める濃さを保ちます。
    let isDimmed = hasDeparted(bus) && !isScheduled
    let ink = isScheduled ? sky.accentInk : isDimmed ? sky.inkSecondary : sky.ink

    return Button {
      onSelectBus(bus)
    } label: {
      VStack(spacing: 0) {
        Text(minuteText(for: bus))
          .strikethrough(differentiateWithoutColor && isDimmed)
          .dynamicFont(size: 16, relativeTo: .body, weight: isDimmed ? .regular : .semibold, design: .rounded)
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.7)
          .foregroundStyle(ink)

        HStack(spacing: 2) {
          if showKind {
            Image(systemName: bus.serviceSymbol).font(.caption2.bold())
          }
          if (showKind ? bus.additionalNote : bus.note) != nil {
            Circle().frame(width: 4, height: 4)
          }
        }
        .foregroundStyle(ink)
        .accessibilityHidden(true)
      }
      .frame(maxWidth: .infinity)
      .frame(minHeight: cellSize)
      .background(
        RoundedRectangle(cornerRadius: cellRadius, style: .continuous)
          .fill(isScheduled ? sky.accent : showKind && bus.isShoppingService && !isDimmed ? sky.warning.opacity(0.18) : Color.clear)
      )
      .overlay(
        RoundedRectangle(cornerRadius: cellRadius, style: .continuous)
          .stroke(
            cellStrokeColor(isRecommended: isRecommended && !isScheduled),
            style: cellStrokeStyle(isRecommended: isRecommended && !isScheduled)
          )
      )
      // 色を使わず区別する設定では、通知済みであることをベルの形でも示します。
      .overlay(alignment: .topTrailing) {
        if differentiateWithoutColor, isScheduled {
          Image(systemName: "bell.fill")
            .dynamicFont(size: 9, relativeTo: .caption2, weight: .medium)
            .foregroundStyle(sky.accentInk)
            .padding(4)
        }
      }
    }
    .buttonStyle(SkyPressStyle())
    // 運休日は今日その便が走らないため、通知の設定を受け付けません。
    .disabled(closed)
    .accessibilityLabel(accessibilityLabel(for: bus, isScheduled: isScheduled))
    .accessibilityHint(
      closed
        ? L10n.Timetable.cannotNotifyHint
        : L10n.Result.notifyHint
    )
  }

  private var legend: some View {
    VStack(alignment: .leading, spacing: 8) {
      // 色を使わず区別する設定では、色ではなく形の説明に切り替えます。
      SkyNoticeRow(
        message: differentiateWithoutColor
          ? L10n.Timetable.legendScheduledMark
          : L10n.Timetable.legendScheduled,
        systemImage: "bell.fill"
      )

      if differentiateWithoutColor {
        SkyNoticeRow(
          message: L10n.Timetable.legendRecommendedMark,
          systemImage: "rectangle.dashed"
        )
        SkyNoticeRow(message: L10n.Timetable.legendDepartedMark, systemImage: "strikethrough")
      }

      if viewModel.selectedRoute.offersTripFilter {
        SkyNoticeRow(message: L10n.TripKind.direct, systemImage: "arrow.right")
        SkyNoticeRow(message: viewModel.selectedRoute == .stationToMansion
                     ? L10n.TripKind.via : L10n.TripKind.shopping, systemImage: "cart.fill")
      }
      if visibleBuses.contains(where: { (viewModel.selectedRoute.offersTripFilter ? $0.additionalNote : $0.note) != nil }) {
        SkyNoticeRow(message: L10n.Timetable.legendNote, systemImage: "smallcircle.filled.circle")
      }
    }
    .skyCaptionSurface(sky)
  }

  /// マスの枠線の色です。
  ///
  /// 駅の時刻表と同じく、ふだんの分は枠で囲まずに数字だけを並べます。
  /// 枠を引くのは検索条件に合う便だけにして、表の中で目立つものを絞ります。
  /// 「ボタンの形」がオンのときは、押せる範囲が分かるようすべてのマスに枠を引きます。
  private func cellStrokeColor(isRecommended: Bool) -> Color {
    if isRecommended {
      return sky.accent
    }
    return showButtonShapes
      ? sky.ink.opacity(SkyButtonOutline.emphasized)
      : Color.clear
  }

  /// マスの枠線です。
  /// 色を使わず区別する設定では、検索条件に合う便を破線で示します。
  private func cellStrokeStyle(isRecommended: Bool) -> StrokeStyle {
    let width: CGFloat = isRecommended ? 2 : SkyMetrics.borderWidth
    guard differentiateWithoutColor, isRecommended else {
      return StrokeStyle(lineWidth: width)
    }
    return StrokeStyle(lineWidth: width, dash: [4, 3])
  }

  // MARK: - 時刻の組み立て

  /// 時台ごとにまとめ、運行日の順に並べます。
  private var hourGroups: [TimetableHour] {
    let grouped = Dictionary(grouping: visibleBuses) { bus in
      Self.timeComponents(from: bus.departure)?.hour ?? 0
    }

    return grouped
      .map { hour, buses in
        TimetableHour(
          hour: hour,
          buses: buses.sorted { lhs, rhs in
            (Self.timeComponents(from: lhs.departure)?.minute ?? 0)
              < (Self.timeComponents(from: rhs.departure)?.minute ?? 0)
          }
        )
      }
      .sorted { $0.serviceOrder < $1.serviceOrder }
  }

  /// 初回表示時だけ、検索の先頭候補がある時台へ移動します。
  private var initialScrollHour: Int? {
    guard isCurrentDay else { return nil }
    if viewModel.selectedRoute.offersTripFilter, filter != .all {
      let next = visibleBuses.first { !hasDeparted($0) } ?? visibleBuses.first
      return next.flatMap { Self.timeComponents(from: $0.departure)?.hour }
    }
    if let recommended = viewModel.searchResults.first,
       let hour = Self.timeComponents(from: recommended.departure)?.hour {
      return hour
    }
    return hourGroups.first(where: { $0.hour == currentHour })?.hour ?? hourGroups.last?.hour
  }

  /// いま何時台かです。該当する行を強調するために使います。
  private var currentHour: Int {
    AppCalendar.japan.component(.hour, from: viewModel.availabilityReferenceDate)
  }

  /// その便がすでに出発したかどうかです。
  private func hasDeparted(_ bus: Bus) -> Bool {
    guard isCurrentDay else { return false }
    let departure = viewModel.resolvedDepartureDate(for: bus, defaultServiceDay: displayDay)
      ?? BusNotificationTimeCalculator.departureDateForCurrentServiceDay(
        for: bus.departure,
        from: viewModel.availabilityReferenceDate
      )
    guard let departure else { return false }
    return departure <= viewModel.availabilityReferenceDate
  }

  private func minuteText(for bus: Bus) -> String {
    guard let minute = Self.timeComponents(from: bus.departure)?.minute else {
      return bus.departure
    }
    return String(format: "%02d", minute)
  }

  private func accessibilityLabel(for bus: Bus, isScheduled: Bool) -> String {
    var text = L10n.Timetable.cellAccessibility(bus.departure, bus.arrival)

    if viewModel.selectedRoute.offersTripFilter {
      text += L10n.Common.listSeparator + bus.serviceDescription(fastestDirect: nil)
    } else if let note = bus.note {
      text += L10n.Common.listSeparator + note
    }
    if isScheduled {
      text += L10n.Timetable.cellScheduled
    }
    if hasDeparted(bus) {
      text += L10n.Timetable.cellDeparted
    }
    return text
  }

  /// "7:10" のような表記から時と分を取り出します。
  private static func timeComponents(from value: String) -> (hour: Int, minute: Int)? {
    let parts = value.split(separator: ":").compactMap { Int($0) }
    guard parts.count == 2 else { return nil }
    return (parts[0], parts[1])
  }
}
