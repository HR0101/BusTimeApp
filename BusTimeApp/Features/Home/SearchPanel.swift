import SwiftUI

/// ホーム画面で経路と運行日・時刻を扱う部品をまとめたファイルです。
///
/// 並びは ルート → 運行日 → 時刻 → 結果 の順です。
/// ルートは起動時に自動で決まる「状態」なので上に置き、
/// 人が触る条件をその下にまとめ、どちらも結果より上に置いています。
/// いずれの操作も触った時点で結果へ反映されるため、実行ボタンは置いていません。

// MARK: - 経路の帯

struct TripFilterControl: View {
  @Environment(\.accessibilityShowButtonShapes) private var showShapes
  @Binding var filter: TripFilter
  @Environment(\.sky) private var sky

  var body: some View {
    Menu {
      Picker(L10n.TripKind.label, selection: $filter) {
        ForEach(TripFilter.allCases, id: \.self) { kind in
          Text(kind.title).tag(kind)
        }
      }.pickerStyle(.inline)
    } label: {
      HStack(spacing: 4) {
        Image(systemName: filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
          .font(.title3)
        if filter != .all {
          Text(filter.title).font(.caption.bold()).fixedSize(horizontal: false, vertical: true)
        }
      }
      .foregroundStyle(sky.accentReadable)
      .frame(minWidth: 44, minHeight: 44)
      .contentShape(Rectangle())
      .overlay {
        if showShapes { RoundedRectangle(cornerRadius: 12).stroke(sky.inkSecondary) }
      }
    }
    .accessibilityLabel(L10n.TripKind.label)
    .accessibilityValue(filter.title)
    .accessibilityIdentifier("trip-filter")
  }
}

/// 現在の経路を示し、その場で変更できる帯です。
struct RouteSelectionRow: View {
  @Environment(\.sky) private var sky
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let selectedOrigin: BusStop
  let selectedDestination: BusStop
  let availableOrigins: [BusStop]
  let availableDestinations: [BusStop]
  let selectOrigin: (BusStop) -> Void
  let selectDestination: (BusStop) -> Void
  let canSwapEndpoints: Bool
  let swapEndpoints: () -> Void

  /// 停留所名の基準サイズです。画面の主役の次に目立つ大きさにします。
  private let stopNameSize: CGFloat = 17

  var body: some View {
    HStack(spacing: 8) {
      VStack(spacing: 0) {
        HStack(spacing: 10) {
          Image(systemName: "circle.circle.fill")
            .foregroundStyle(sky.accentReadable)
            .frame(width: 20)
            .accessibilityHidden(true)
          originMenu
        }
        Divider().padding(.leading, 30)
          .overlay(alignment: .leading) {
            VStack(spacing: 3) {
              ForEach(0..<3, id: \.self) { _ in
                Circle().fill(sky.inkSecondary).frame(width: 3, height: 3)
              }
            }
            .frame(width: 20)
            .accessibilityHidden(true)
          }
        HStack(spacing: 10) {
          Image(systemName: "mappin.circle.fill")
            .foregroundStyle(.red)
            .frame(width: 20)
            .accessibilityHidden(true)
          destinationMenu
        }
      }
      .font(.title3)
      swapButton
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
  }

  private var originMenu: some View {
    endpointMenu(
      title: L10n.Route.originLabel,
      selected: selectedOrigin,
      options: availableOrigins,
      action: selectOrigin
    )
  }

  private var destinationMenu: some View {
    endpointMenu(
      title: L10n.Route.destinationLabel,
      selected: selectedDestination,
      options: availableDestinations,
      action: selectDestination
    )
  }

  /// 停留所を選ぶメニューです。名前をそのまま見出しとして扱い、
  /// 押せることは下向きの山形で示します。
  private func endpointMenu(
    title: String,
    selected: HomeViewModel.Stop,
    options: [HomeViewModel.Stop],
    action: @escaping (HomeViewModel.Stop) -> Void
  ) -> some View {
    Menu {
      ForEach(options) { stop in
        Button {
          action(stop)
        } label: {
          Label(
            stop.rawValue,
            systemImage: stop == selected ? "checkmark.circle.fill" : stop.systemName
          )
        }
      }
    } label: {
      HStack(spacing: 4) {
        stopNameText(selected.rawValue)
          .multilineTextAlignment(.leading)
          .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.down")
          .font(.system(size: 12, weight: .medium))
          .foregroundStyle(sky.inkSecondary)
      }
      .frame(minHeight: SkyMetrics.minimumTapSize)
      .contentShape(Rectangle())
    }
    .disabled(options.isEmpty)
    .accessibilityLabel(L10n.Route.stopAccessibility(title, selected.rawValue))
    .accessibilityHint(L10n.Route.menuHint)
  }

  private func stopNameText(_ name: String) -> some View {
    Text(name)
      .dynamicFont(
        size: stopNameSize,
        relativeTo: .headline,
        weight: .semibold,
        design: .rounded
      )
      .foregroundStyle(sky.ink)
      .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
      .fixedSize(horizontal: false, vertical: true)
      .minimumScaleFactor(0.6)
  }

  private var swapButton: some View {
    Button {
      // 向きが入れ替わったことが一瞬で終わるので、手応えを添えます。
      SkyHaptics.tap()
      swapEndpoints()
    } label: {
      Image(systemName: "arrow.up.arrow.down")
        .dynamicFont(size: 16, relativeTo: .body, weight: .medium)
        // 強調色は主要な操作のために取っておき、入れ替えは文字と同じ色で示します。
        .foregroundStyle(canSwapEndpoints ? sky.inkSecondary : sky.inkFaint)
        .scaledTapTarget()
        .background(sky.ink.opacity(0.065), in: Circle())
    }
    .buttonStyle(SkyPressStyle())
    .disabled(!canSwapEndpoints)
    .accessibilityLabel(L10n.Route.swapLabel)
    .accessibilityHint(
      canSwapEndpoints
        ? L10n.Route.swapHintAvailable
        : L10n.Route.swapHintUnavailable
    )
  }
}

struct RouteHeaderCard: View {
  @Environment(\.sky) private var sky
  @Environment(\.isShortScreen) private var isShortScreen
  /// iPhoneの「ボタンの形」設定です。
  @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes

  @ObservedObject var viewModel: HomeViewModel
  let locationAction: () -> Void
  var showsLocationDetails = true

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      RouteSelectionRow(
        selectedOrigin: viewModel.selectedOrigin,
        selectedDestination: viewModel.selectedDestination,
        availableOrigins: viewModel.availableOrigins,
        availableDestinations: viewModel.availableDestinations,
        selectOrigin: viewModel.selectOrigin,
        selectDestination: viewModel.selectDestination,
        canSwapEndpoints: viewModel.canSwapEndpoints,
        swapEndpoints: viewModel.swapEndpoints
      )
        // 停留所名が変わるときはアニメーションを付けません。
        // 動かすと、古い名前と新しい名前が重なったまま枠の幅や矢印の位置も動くため、
        // 切り替えた直後の一瞬だけ文字が欠けたり重なったりして見えます。
        .animation(nil, value: viewModel.selectedOrigin)
        .animation(nil, value: viewModel.selectedDestination)

      if showsLocationDetails { decisionRow }

      if !viewModel.hasTimetableData, let message = viewModel.routeAvailabilityMessage {
        SkyNoticeRow(
          message: message,
          systemImage: "exclamationmark.circle.fill",
          isWarning: true
        )
      }

      // 低い画面では、すぐ上の「位置情報の設定を開く」だけで伝えます。
      if showsLocationDetails && viewModel.isLocationPermissionDenied && !isShortScreen {
        SkyNoticeRow(
          message: L10n.Route.locationPermissionDenied,
          systemImage: "location.slash.fill",
          isWarning: true
        )
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard(padding: isShortScreen ? SkyMetrics.shortScreenCardPadding : 12)
  }

  /// 経路がどう決まったかを示す行です。自動で決まっていないときだけ、
  /// 現在地へ合わせ直す操作を添えます。
  private var decisionRow: some View {
    DynamicTypeStack(verticalAlignment: .center, spacing: 8) {
      HStack(spacing: 8) {
        Image(systemName: viewModel.routeDecision.systemName)
          .font(.caption.weight(.medium))
          .foregroundStyle(sky.inkSecondary)

        Text(viewModel.routeDecisionDescription)
          .dynamicFont(size: 12, relativeTo: .caption, weight: .regular)
          .foregroundStyle(sky.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      if showsLocationDetails && viewModel.isLocationPermissionDenied {
        locationButton(L10n.Route.openLocationSettings, systemImage: "gear", action: viewModel.openAppSettings)
      } else if viewModel.routeDecision != .automatic {
        locationButton(L10n.Route.useCurrentLocation, systemImage: "location", action: locationAction)
      }
    }
  }

  private func locationButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
    Button {
      SkyHaptics.tap()
      action()
    } label: {
      Label(title, systemImage: systemImage)
        .dynamicFont(size: 12, relativeTo: .caption, weight: .medium, design: .rounded)
        .foregroundStyle(sky.ink)
        .padding(.horizontal, 12)
        .frame(minHeight: SkyMetrics.minimumTapSize)
        .background(
          RoundedRectangle(cornerRadius: SkyMetrics.controlRadius, style: .continuous)
            .stroke(
              sky.ink.opacity(SkyButtonOutline.opacity(showButtonShapes: showButtonShapes)),
              lineWidth: SkyMetrics.borderWidth
            )
        )
    }
    .buttonStyle(SkyPressStyle())
  }
}

// MARK: - いつのバスか

/// 日付表示と選択操作を共有し、時刻や運休日の扱いは各タブに任せる。
struct ServiceDayPicker: View {
  @State private var showCalendar = false
  let now: Date
  let selected: Date
  let tripFilter: Binding<TripFilter>?
  let resetTitle: String
  let reset: () -> Void
  let select: (Date) -> Void
  @Environment(\.locale) private var locale
  @Environment(\.sky) private var sky
  private let calendar = AppCalendar.japan
  private var dates: [Date] {
    let today = calendar.startOfDay(for: now)
    let day = calendar.startOfDay(for: selected)
    let offset = calendar.dateComponents([.day], from: today, to: day).day ?? 0
    // 深夜の前日ダイヤと、カレンダーから選んだ4週間以上先の日も表示する。
    let first = offset < 0 ? offset : max(0, offset - 27)
    return (first..<(first + 28)).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      DynamicTypeStack(spacing: 6) {
        Button { showCalendar = true } label: {
          HStack(spacing: 4) {
            Text(selected, format: .dateTime.month().day().weekday(.wide))
              .font(.headline)
            Image(systemName: "chevron.down").font(.caption)
          }
          .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("timetable.date")
        .sheet(isPresented: $showCalendar) {
          NavigationStack {
            ScrollView {
              DatePicker(
                L10n.Timetable.title,
                selection: Binding(get: { selected }, set: { date in
                  select(calendar.startOfDay(for: date))
                  showCalendar = false
                }),
                in: min(calendar.startOfDay(for: now), calendar.startOfDay(for: selected))...,
                displayedComponents: .date
              )
              .datePickerStyle(.graphical)
              .padding()
            }
            .toolbar {
              ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Common.done) { showCalendar = false }
              }
            }
          }
          .presentationDetents([.medium, .large])
        }
        if BusServiceCalendar.isPublicHoliday(selected) {
          Text(L10n.When.holiday).font(.caption.bold()).foregroundStyle(sky.ink)
        }
        Button(resetTitle, systemImage: "clock.arrow.circlepath") {
          reset()
        }.font(.subheadline).foregroundStyle(sky.accentReadable).frame(minHeight: 44)
        if let tripFilter { TripFilterControl(filter: tripFilter) }
      }
      ScrollViewReader { proxy in
        ScrollView(.horizontal) {
          HStack(spacing: 6) {
            ForEach(dates, id: \.self) { date in
              dateButton(date).id(date)
            }
          }
        }
        .scrollIndicators(.hidden)
        .onChange(of: calendar.startOfDay(for: selected), initial: true) { _, date in
          proxy.scrollTo(date, anchor: .center)
        }
      }
    }
    .foregroundStyle(sky.ink)
    .environment(\.timeZone, AppCalendar.timeZone)
    .environment(\.calendar, calendar)
  }

  private func weekdayName(_ weekday: Int) -> String {
    var local = calendar
    local.locale = locale
    return local.shortWeekdaySymbols[weekday - 1]
  }

  private func dateButton(_ date: Date) -> some View {
    let active = calendar.isDate(date, inSameDayAs: selected)
    let weekday = calendar.component(.weekday, from: date)
    let holiday = BusServiceCalendar.isPublicHoliday(date)
    let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day
    let title = offset == 0 ? L10n.When.serviceDayTodayName :
      offset == 1 ? L10n.When.tomorrow :
      weekdayName(weekday)
    return Button {
      select(date)
    } label: {
      VStack(spacing: 3) {
        Text(title).font(.caption.bold())
          .foregroundStyle(active ? Color.white : sky.ink)
        Text(String(calendar.component(.day, from: date))).font(.title3.bold())
        if holiday { Text(L10n.When.holiday).font(.caption2.bold()) }
      }
      .overlay(alignment: .bottom) {
        if holiday || weekday == 1 || weekday == 7 {
          Capsule().fill(active ? Color.white : weekday == 7 && !holiday ? .blue : .red)
            .frame(width: 18, height: 3).offset(y: 4)
        }
      }
      .padding(.vertical, 5)
      .fixedSize().padding(.horizontal, 8).frame(minWidth: 44, minHeight: 54)
      .foregroundStyle(active ? Color.white : sky.ink)
      .background(active ? Color(red: 0.06, green: 0.36, blue: 0.72) : sky.ink.opacity(0.065),
                  in: RoundedRectangle(cornerRadius: 15))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
    .accessibilityValue(Text("\(date, format: .dateTime.month().day().weekday(.wide)) \(holiday ? L10n.When.holiday : "")"))
    .accessibilityAddTraits(active ? .isSelected : [])
  }
}

struct ServiceDayTimeCard: View {
  @Binding var search: HomeTripSearch
  let tripFilter: Binding<TripFilter>?
  let now: Date
  @State private var showsTimePicker = false
  @Environment(\.locale) private var locale
  @Environment(\.sky) private var sky
  @Environment(\.isShortScreen) private var isShortScreen
  private let calendar = AppCalendar.japan
  private var selected: Date { search.target(at: now) }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ServiceDayPicker(now: now, selected: selected, tripFilter: tripFilter,
                       resetTitle: L10n.When.reset, reset: { search = HomeTripSearch() }) { date in
        let isToday = calendar.isDate(date, inSameDayAs: now)
        search.day = date
        if isToday && search.type == .departure { search.time = nil }
        if search.time == nil && !isToday {
          search.time = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: date)
        }
      }
      timePicker
    }
    .foregroundStyle(sky.ink)
    .skyCard(padding: isShortScreen ? SkyMetrics.shortScreenCardPadding : 12)
  }

  private var timePicker: some View {
    DynamicTypeStack(spacing: 12) {
      Button {
        showsTimePicker = true
      } label: {
        HStack(spacing: 6) {
          Text(TimeDisplayFormatter.string(from: selected, locale: locale))
            .font(.system(.largeTitle, design: .rounded, weight: .bold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.65)
          Image(systemName: "chevron.down")
            .font(.subheadline.bold())
            .foregroundStyle(sky.accentReadable)
        }
        .frame(minHeight: SkyMetrics.minimumTapSize)
        .contentShape(Rectangle())
      }
      .buttonStyle(SkyPressStyle())
      .accessibilityLabel(search.type.timeTitle)
      .accessibilityValue(TimeDisplayFormatter.string(from: selected, locale: locale))
      .accessibilityIdentifier("search-time-picker")
      .sheet(isPresented: $showsTimePicker) {
        NavigationStack {
          DatePicker(
            search.type.timeTitle,
            selection: Binding(get: { selected }, set: { search.time = $0 }),
            displayedComponents: .hourAndMinute
          )
          .datePickerStyle(.wheel)
          .labelsHidden()
          .padding()
          .navigationTitle(search.type.timeTitle)
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .confirmationAction) {
              Button(L10n.Common.done) { showsTimePicker = false }
            }
          }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
      }

      ViewThatFits(in: .horizontal) {
        HStack(spacing: 0) { searchTypeButtons }
        VStack(spacing: 4) { searchTypeButtons }
      }
      .padding(3)
      .background(sky.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 26))
    }
  }

  private var searchTypeButtons: some View {
    ForEach(HomeViewModel.SearchType.allCases, id: \.self) { type in
      let active = search.type == type
      Button {
        SkyHaptics.tap()
        search.type = type
        if search.time == nil && type == .arrival {
          let deadline = now.addingTimeInterval(1800)
          search.time = deadline
          search.day = calendar.startOfDay(for: deadline)
        }
      } label: {
        Text(type.shortTitle)
          .font(.body.weight(active ? .bold : .medium))
          .foregroundStyle(active ? sky.accentInk : sky.inkSecondary)
          .padding(.horizontal, 5)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, minHeight: SkyMetrics.minimumTapSize)
          .background(active ? sky.accent : Color.clear, in: Capsule())
          .contentShape(Rectangle())
      }
      .buttonStyle(SkyPressStyle())
      .accessibilityAddTraits(active ? .isSelected : [])
    }
  }
}
