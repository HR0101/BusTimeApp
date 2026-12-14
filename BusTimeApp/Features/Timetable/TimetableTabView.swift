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

  @State private var didScrollInitially = false
  @Binding var filter: TripFilter
  @ObservedObject var viewModel: HomeViewModel
  let scheduledBusIDs: Set<String>
  let onSelectBus: (Bus) -> Void

  /// 分のマス1つの高さです。指で押せる大きさを確保します。
  /// 横幅は画面いっぱいに広げるため、列数から割り出します。
  private let cellSize: CGFloat = 44
  /// 時のラベルの幅です。2桁の時が折り返さない幅を確保します。
  private let hourLabelWidth: CGFloat = 24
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
    let buses = viewModel.currentFullTimetable
    return viewModel.selectedRoute.offersTripFilter ? buses.filter(filter.includes) : buses
  }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView(showsIndicators: false) {
        VStack(alignment: .leading, spacing: SkyMetrics.sectionSpacing) {
          header
          if dynamicTypeSize.isAccessibilitySize && viewModel.selectedRoute.offersTripFilter {
            TripFilterControl(filter: $filter).skyCard(padding: 4)
          }
          TimetableSyncBanner(viewModel: viewModel)
          // 運休日でも時刻表そのものは見たい情報なので、案内を出したうえで表示します。
          if let holidayMessage = viewModel.holidayMessage {
            NoticeCard(
              title: L10n.Timetable.serviceNoticeTitle,
              message: holidayMessage,
              systemImage: "calendar.badge.exclamationmark",
              isWarning: true
            )
          }
          if viewModel.hasTimetableData {
            if visibleBuses.isEmpty {
              NoticeCard(
                title: L10n.Timetable.emptyTitle,
                message: filter == .all || viewModel.currentFullTimetable.isEmpty ? L10n.Timetable.emptyMessage : L10n.TripKind.empty,
                systemImage: "bus",
                isWarning: false
              )
            } else {
              timetableGrid
              legend
            }
          }
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.top, 8)
        .padding(.bottom, SkyMetrics.scrollBottomInset)
        // 横に広い画面では、1行が長くなりすぎないところで幅を止めて中央に置きます。
        .frame(maxWidth: SkyMetrics.contentMaxWidth)
        .frame(maxWidth: .infinity)
      }
      .safeAreaInset(edge: .top) {
        if !dynamicTypeSize.isAccessibilitySize && viewModel.selectedRoute.offersTripFilter {
          TripFilterControl(filter: $filter).skyCard(padding: 4).padding(.horizontal, horizontalPadding)
        }
      }
      .onAppear {
        guard !didScrollInitially, let hour = initialScrollHour else { return }
        didScrollInitially = true
        proxy.scrollTo(hour, anchor: .center)
      }
    }
    .refreshable { await viewModel.refreshTimetables(force: true) }
  }

  // MARK: - 見出し

  private var header: some View {
    VStack(alignment: .leading, spacing: 8) {
      SkySectionLabel(text: L10n.Timetable.title)

      DynamicTypeStack(verticalAlignment: .firstTextBaseline, spacing: 12) {
        Text(viewModel.selectedRoute.rawValue)
          .dynamicFont(size: 20, relativeTo: .title3, weight: .semibold, design: .rounded)
          .foregroundStyle(sky.ink)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)

        Text(L10n.Timetable.serviceCount(visibleBuses.count))
          .dynamicFont(size: 13, relativeTo: .footnote, weight: .medium, design: .rounded)
          .monospacedDigit()
          .foregroundStyle(sky.inkSecondary)
      }

      VStack(alignment: .leading, spacing: 4) {
        SkyNoticeRow(
          message: L10n.Timetable.routeHint,
          systemImage: "arrow.left.arrow.right"
        )

        // 通知をまだ使っていない間だけ、操作の仕方を一行で添えます。
        // 表そのものを押し下げないよう、別のカードにはしません。
        // 運休日は通知を設定できないため、案内も出しません。
        if showsNotificationHint {
          SkyNoticeRow(
            message: L10n.Timetable.notificationHintTitle,
            systemImage: "bell"
          )
        }
      }
      .padding(.top, 4)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard()
  }

  /// 通知の操作の仕方を案内するかどうかです。
  /// 1件でも設定されていれば、もう操作を知っているので表示しません。
  private var showsNotificationHint: Bool {
    !visibleBuses.isEmpty
      && scheduledBusIDs.isEmpty
      && !viewModel.isServiceSuspended
  }

  // MARK: - 時刻表

  private var timetableGrid: some View {
    VStack(spacing: 0) {
      ForEach(Array(hourGroups.enumerated()), id: \.element.id) { index, group in
        hourRow(group)
          .id(group.hour)

        if index < hourGroups.count - 1 {
          SkyDivider()
        }
      }
    }
    .skyCard(padding: 0, isDense: true)
    .accessibilityIdentifier("timetable-grid")
  }

  /// 1つの時台を、時のラベルと分のマスで表します。
  private func hourRow(_ group: TimetableHour) -> some View {
    let isCurrentHour = group.hour == currentHour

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
    let isRecommended = viewModel.searchResults.contains { $0.id == bus.id }
    let hasDeparted = hasDeparted(bus)

    return Button {
      onSelectBus(bus)
    } label: {
      VStack(spacing: 0) {
        Text(minuteText(for: bus))
          .dynamicFont(size: 16, relativeTo: .body, weight: .medium, design: .rounded)
          .monospacedDigit()
          .foregroundStyle(isScheduled ? sky.accentInk : sky.ink)

        HStack(spacing: 2) {
          if showKind {
            Image(systemName: bus.serviceSymbol).font(.caption2.bold())
          }
          if (showKind ? bus.additionalNote : bus.note) != nil {
            Circle().frame(width: 4, height: 4)
          }
        }
        .foregroundStyle(isScheduled ? sky.accentInk : sky.ink)
        .accessibilityHidden(true)
      }
      .frame(maxWidth: .infinity)
      .frame(minHeight: cellSize)
      .background(
        RoundedRectangle(cornerRadius: cellRadius, style: .continuous)
          .fill(isScheduled ? sky.accent : showKind && bus.isShoppingService ? sky.warning.opacity(0.18) : Color.clear)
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
      // 出発済みの便は淡くしますが、翌日の同じ便に通知できるので押せるままにします。
      .opacity(hasDeparted ? 0.45 : 1)
    }
    .buttonStyle(SkyPressStyle())
    // 運休日は今日その便が走らないため、通知の設定を受け付けません。
    .disabled(viewModel.isServiceSuspended)
    .accessibilityLabel(accessibilityLabel(for: bus, isScheduled: isScheduled))
    .accessibilityHint(
      viewModel.isServiceSuspended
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
    guard let departure = BusNotificationTimeCalculator.departureDateForCurrentServiceDay(
      for: bus.departure,
      from: viewModel.availabilityReferenceDate
    ) else {
      return false
    }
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
      text += "、" + bus.serviceDescription(fastestDirect: nil)
    } else if let note = bus.note {
      text += "、" + note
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
