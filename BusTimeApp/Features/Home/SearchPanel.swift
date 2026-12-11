import SwiftUI

/// ホーム画面で経路と運行日・時刻を扱う部品をまとめたファイルです。
///
/// 並びは ルート → 運行日 → 時刻 → 結果 の順です。
/// ルートは起動時に自動で決まる「状態」なので上に置き、
/// 人が触る条件をその下にまとめ、どちらも結果より上に置いています。
/// いずれの操作も触った時点で結果へ反映されるため、実行ボタンは置いていません。

// MARK: - 経路の帯

/// 現在の経路を示し、その場で変更できる帯です。
struct RouteHeaderCard: View {
  @Environment(\.sky) private var sky
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  /// iPhoneの「ボタンの形」設定です。
  @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes

  @ObservedObject var viewModel: HomeViewModel
  let locationAction: () -> Void

  /// 停留所名の基準サイズです。画面の主役の次に目立つ大きさにします。
  private let stopNameSize: CGFloat = 17

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      routeRow
        // 停留所名が変わるときはアニメーションを付けません。
        // 動かすと、古い名前と新しい名前が重なったまま枠の幅や矢印の位置も動くため、
        // 切り替えた直後の一瞬だけ文字が欠けたり重なったりして見えます。
        .animation(nil, value: viewModel.selectedOrigin)
        .animation(nil, value: viewModel.selectedDestination)

      decisionRow

      if let message = viewModel.routeAvailabilityMessage {
        SkyNoticeRow(
          message: message,
          systemImage: "exclamationmark.circle.fill",
          isWarning: true
        )
      }

      if viewModel.isLocationPermissionDenied {
        SkyNoticeRow(
          message: L10n.Route.locationPermissionDenied,
          systemImage: "location.slash.fill",
          isWarning: true
        )
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard(padding: 12)
  }

  /// 出発地と目的地を並べる行です。
  ///
  /// 幅を測って並びを切り替えると、停留所名が変わった直後の一瞬だけ
  /// 前の幅のまま描かれて文字が見切れます。そのため測り直しには頼らず、
  /// 文字サイズだけで縦横を決め、収まらない分は文字を縮めて合わせます。
  @ViewBuilder
  private var routeRow: some View {
    if dynamicTypeSize.isAccessibilitySize {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 8) {
          originMenu
          Spacer(minLength: 0)
          swapButton
        }

        HStack(spacing: 8) {
          Image(systemName: "arrow.turn.down.right")
            .font(.caption.weight(.medium))
            .foregroundStyle(sky.inkSecondary)
          destinationMenu
        }
      }
    } else {
      // 出発地と目的地の枠は、名前によらず同じ幅で固定されています。
      // そのため矢印も入れ替えボタンも常に同じ位置に置かれます。
      HStack(spacing: 4) {
        originMenu
        arrowIcon
        destinationMenu
        Spacer(minLength: 0)
        swapButton
      }
    }
  }

  private var arrowIcon: some View {
    Image(systemName: "arrow.right")
      .dynamicFont(size: 13, relativeTo: .headline, weight: .medium)
      .foregroundStyle(sky.inkSecondary)
      .accessibilityHidden(true)
  }

  private var originMenu: some View {
    endpointMenu(
      title: L10n.Route.originLabel,
      selected: viewModel.selectedOrigin,
      options: viewModel.availableOrigins,
      action: viewModel.selectOrigin
    )
  }

  private var destinationMenu: some View {
    endpointMenu(
      title: L10n.Route.destinationLabel,
      selected: viewModel.selectedDestination,
      options: viewModel.availableDestinations,
      action: viewModel.selectDestination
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
        ZStack(alignment: .leading) {
          // 最も長い停留所名を見えない下敷きとして重ね、枠の幅を固定します。
          // 選んでいる名前の長さで幅が決まると、入れ替えたときに
          // 矢印やボタンだけでなく文字の位置まで動いてしまいます。
          ForEach(HomeViewModel.Stop.allCases) { stop in
            stopNameText(stop.rawValue)
              .hidden()
          }

          stopNameText(selected.rawValue)
        }
        .accessibilityHidden(true)

        Image(systemName: "chevron.down")
          .font(.caption2.weight(.medium))
          .foregroundStyle(sky.inkSecondary)
      }
      .frame(minHeight: SkyMetrics.minimumTapSize)
    }
    .disabled(options.isEmpty)
    .accessibilityLabel(L10n.Route.stopAccessibility(title, selected.rawValue))
    .accessibilityHint(L10n.Route.menuHint)
  }

  /// 停留所名を表す文字です。幅を測る下敷きと実際の表示で同じ体裁を使います。
  private func stopNameText(_ name: String) -> some View {
    Text(name)
      .dynamicFont(
        size: stopNameSize,
        relativeTo: .headline,
        weight: .semibold,
        design: .rounded
      )
      .foregroundStyle(sky.ink)
      .lineLimit(1)
      .minimumScaleFactor(0.6)
  }

  private var swapButton: some View {
    Button {
      // 向きが入れ替わったことが一瞬で終わるので、手応えを添えます。
      SkyHaptics.tap()
      viewModel.swapEndpoints()
    } label: {
      Image(systemName: "arrow.left.arrow.right")
        .dynamicFont(size: 16, relativeTo: .body, weight: .medium)
        // 強調色は主要な操作のために取っておき、入れ替えは文字と同じ色で示します。
        .foregroundStyle(viewModel.canSwapEndpoints ? sky.inkSecondary : sky.inkFaint)
        .scaledTapTarget()
    }
    .buttonStyle(SkyPressStyle())
    .disabled(!viewModel.canSwapEndpoints)
    .accessibilityLabel(L10n.Route.swapLabel)
    .accessibilityHint(
      viewModel.canSwapEndpoints
        ? L10n.Route.swapHintAvailable
        : L10n.Route.swapHintUnavailable
    )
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

      if viewModel.isLocationPermissionDenied {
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

/// 運行日と時刻を選ぶカードです。
///
/// 経路は自動で決まる「状態」なので上に置き、人が触る条件はここへまとめます。
/// 並びは依存の順、つまり運行日を決めてから時刻を決める順にしています。
/// 結果より上に置くことで、変えた場所と変わる場所が同じ視界に入ります。
struct ServiceDayTimeCard: View {
  @State private var showsTimePicker = false
  @Environment(\.locale) private var locale
  @Environment(\.sky) private var sky
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// iPhoneの「ボタンの形」設定です。
  @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes

  @ObservedObject var viewModel: HomeViewModel

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if showsCompactResult {
        DynamicTypeStack(verticalAlignment: .firstTextBaseline, spacing: 6) {
          SkySectionLabel(text: L10n.When.title)
          resultText
            .foregroundStyle(sky.ink)
        }
      } else {
        SkySectionLabel(text: L10n.When.title)
      }

      searchChips
      timeSelection
      if !showsCompactResult {
        resultSummary
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard(padding: 12)
  }

  private var showsCompactResult: Bool {
    !viewModel.searchResults.isEmpty && viewModel.selectedDayHasService
  }

  @ViewBuilder
  private var searchChips: some View {
    if dynamicTypeSize.isAccessibilitySize {
      stackedSearchChips
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 6) {
          serviceDayChips
          searchTypeChips
        }
        stackedSearchChips
      }
    }
  }

  private var stackedSearchChips: some View {
    VStack(spacing: 6) {
      serviceDayChips
      searchTypeChips
    }
  }

  /// 運行日の選択です。平日ダイヤが1本しかないため、
  /// 日付そのものではなく運行日の単位で選びます。
  private var serviceDayChips: some View {
    DynamicTypeStack(spacing: SkySegmentTrackMetrics.inset) {
      ForEach(HomeViewModel.ServiceDay.allCases) { day in
        SkyChip(
          title: viewModel.serviceDayDisplayName(for: day),
          isSelected: viewModel.serviceDay == day
        ) {
          withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            viewModel.serviceDay = day
          }
        }
      }
    }
    .skySegmentTrack()
  }

  private var searchTypeChips: some View {
    DynamicTypeStack(spacing: SkySegmentTrackMetrics.inset) {
      SkyChip(
        title: HomeViewModel.SearchType.departure.shortTitle,
        isSelected: viewModel.searchType == .departure
      ) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
          viewModel.searchType = .departure
        }
      }
      SkyChip(
        title: HomeViewModel.SearchType.arrival.shortTitle,
        isSelected: viewModel.searchType == .arrival
      ) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
          viewModel.searchType = .arrival
        }
      }
    }
    .skySegmentTrack()
  }

  @ViewBuilder
  private var timeSelection: some View {
    // 現在時刻へ戻す操作は、今日の便を見ているときだけ意味を持ちます。
    if !viewModel.isViewingToday {
      timePicker
    } else if dynamicTypeSize.isAccessibilitySize {
      VStack(alignment: .leading, spacing: 12) {
        timePicker
        currentTimeButton
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
    } else {
      HStack(spacing: 12) {
        timePicker
        Spacer(minLength: 4)
        currentTimeButton
      }
    }
  }

  private var timePicker: some View {
    DynamicTypeStack(spacing: 6) {
      Text(viewModel.searchType.timeTitle)
        .dynamicFont(size: 12, relativeTo: .caption, weight: .medium)
        .foregroundStyle(sky.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)

      // ラベル文字列は渡したうえで隠します。見た目は上の見出しが担い、
      // VoiceOverには何の時刻なのかが伝わるようにするためです。
      Button {
        showsTimePicker = true
      } label: {
        Text(TimeDisplayFormatter.string(from: viewModel.searchTime, locale: locale))
          .font(.body)
          .monospacedDigit()
          .foregroundStyle(sky.ink)
          .padding(.horizontal, 12)
          .frame(minHeight: SkyMetrics.minimumTapSize)
          .background(
            RoundedRectangle(cornerRadius: SkyMetrics.controlRadius, style: .continuous)
              .fill(sky.surfaceOpaque)
          )
      }
      .buttonStyle(SkyPressStyle())
      .accessibilityLabel(viewModel.searchType.timeTitle)
      .accessibilityValue(TimeDisplayFormatter.string(from: viewModel.searchTime, locale: locale))
      .accessibilityIdentifier("search-time-picker")
      .sheet(isPresented: $showsTimePicker) {
        NavigationStack {
          DatePicker(
            viewModel.searchType.timeTitle,
            selection: $viewModel.searchTime,
            displayedComponents: .hourAndMinute
          )
          .datePickerStyle(.wheel)
          .labelsHidden()
          .padding()
          .navigationTitle(viewModel.searchType.timeTitle)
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
    }
  }

  private var currentTimeButton: some View {
    Button {
      viewModel.setSearchToCurrentTime()
    } label: {
      Label(L10n.When.currentTime, systemImage: "clock.arrow.circlepath")
        .dynamicFont(size: 13, relativeTo: .footnote, weight: .medium, design: .rounded)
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
    .accessibilityHint(L10n.When.currentTimeHint)
  }

  /// 何件見つかったかを、条件を変えた手元に出します。
  /// 結果カードはこのすぐ下にありますが、条件を変えた瞬間の手応えを
  /// 同じ場所で返すための行です。
  ///
  /// 通常の結果は見出しに並べ、運休時や結果がないときは条件欄の最後に案内します。
  private var resultSummary: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      if viewModel.searchResults.isEmpty {
        Image(systemName: "exclamationmark.circle")
          // 状態はアイコンの形で区別できるため、文字と同じ高コントラスト色を使います。
          // カード背景が時刻・天候で変わっても説明全体を読みやすく保てます。
          .font(.caption.weight(.medium))
          .foregroundStyle(sky.ink)
          .accessibilityHidden(true)
      }
      resultText
        .foregroundStyle(sky.ink)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .frame(maxWidth: .infinity, alignment: .leading)
    // 背景アニメーションの明暗が文字の直下へ透けないようにし、
    // どの時刻・天候でも検索結果の説明を同じコントラストで表示します。
    .background(
      RoundedRectangle(cornerRadius: SkyMetrics.controlRadius, style: .continuous)
        .fill(sky.surfaceOpaque)
    )
  }

  private var resultText: some View {
    Text(viewModel.searchResultDescription)
      .dynamicFont(size: 13, relativeTo: .footnote, weight: .regular, design: .rounded)
      .monospacedDigit()
      .fixedSize(horizontal: false, vertical: true)
  }
}
