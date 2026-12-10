import SwiftUI

// MARK: - タブ

/// 画面下部のタブです。
enum MainTab: String, Hashable {
  case home
  case timetable

  var title: String {
    switch self {
    case .home:
      return L10n.Tab.home
    case .timetable:
      return L10n.Timetable.title
    }
  }

  var systemName: String {
    switch self {
    case .home:
      return "house.fill"
    case .timetable:
      return "clock.fill"
    }
  }

  var accessibilityLabel: String {
    switch self {
    case .home:
      return L10n.Tab.homeAccessibility
    case .timetable:
      return L10n.Tab.timetableAccessibility
    }
  }
}

/// iOS 26より前の環境で使う、自前のタブバーです。
private struct SkyTabBar: View {
  @Binding var selection: MainTab
  @Environment(\.sky) private var sky
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 4) {
      tabButton(.home)
      tabButton(.timetable)
    }
    .padding(4)
    .background(Capsule().fill(sky.surface))
    .overlay(Capsule().stroke(sky.surfaceBorder, lineWidth: SkyMetrics.borderWidth))
    .padding(.horizontal, SkyMetrics.screenPadding)
    .padding(.top, 8)
  }

  private func tabButton(_ tab: MainTab) -> some View {
    let isSelected = selection == tab

    return Button {
      withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
        selection = tab
      }
    } label: {
      Label(tab.title, systemImage: tab.systemName)
        .dynamicFont(size: 14, relativeTo: .subheadline, weight: .semibold, design: .rounded)
        .foregroundStyle(isSelected ? sky.accentInk : sky.ink)
        .frame(maxWidth: .infinity, minHeight: SkyMetrics.minimumTapSize)
        .background(Capsule().fill(isSelected ? sky.accent : Color.clear))
    }
    .buttonStyle(SkyPressStyle())
    .accessibilityLabel(tab.accessibilityLabel)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

// MARK: - メイン画面

struct ContentView: View {
  @StateObject private var viewModel = HomeViewModel()
  @StateObject private var coordinator = AppCoordinator()
  @StateObject private var settingsViewModel = SettingsViewModel()
  @StateObject private var notificationViewModel = NotificationViewModel()
  @StateObject private var skyClock = SkyClock()
  @StateObject private var weatherViewModel = WeatherViewModel()
  /// ショートカットから預けられた依頼の受け渡し口です。
  @ObservedObject private var shortcutRequestCenter = ShortcutRequestCenter.shared
  @SceneStorage("selectedMainTab") private var selectedTab: MainTab = .home
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.colorScheme) private var systemColorScheme
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// 空の色が切り替わるときのアニメーション時間です。
  private let paletteAnimationDuration: Double = 0.9

  private var palette: SkyPalette {
    // 日付は背景の時計と同じものを使い、時刻・季節・日の出と日の入りを同じ瞬間に揃えます。
    SkyPalette.at(
      hour: skyClock.palette.hour,
      day: skyClock.palette.day,
      colorScheme: settingsViewModel.paletteColorScheme(systemColorScheme: systemColorScheme)
    )
  }

  private var scheduledBusIDs: Set<String> {
    Set(notificationViewModel.scheduledNotifications.map(\.busID))
  }

  private var horizontalPadding: CGFloat {
    dynamicTypeSize.isAccessibilitySize
      ? SkyMetrics.compactScreenPadding
      : SkyMetrics.screenPadding
  }

  var body: some View {
    NavigationStack {
      mainTabContent
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
          coordinator.send(.launch)
          viewModel.refreshRouteAvailability()
          viewModel.performSearch()
          viewModel.checkLocationAndSetOrigin()
          notificationViewModel.refresh()
          setAutomaticUpdatesActive(true)
          // アプリが起動していないところへ届いた依頼は、画面が出てから受け取ります。
          handlePendingShortcutRequest()
        }
        .task {
          await viewModel.refreshTimetables()
          await weatherViewModel.refreshIfNeeded()
        }
        .task { await viewModel.watchTimetableConnectivity() }
        .onOpenURL { url in
          // ウィジェットのタップで開かれたときは、その経路に合わせます。
          guard let route = SharedAppData.route(from: url) else { return }
          viewModel.selectRouteFromWidget(route)
          // 検索結果はホームタブにあるので、そちらへ寄せます。
          selectedTab = .home
        }
        .onChange(of: scenePhase) { _, newPhase in
          if newPhase == .active {
            setAutomaticUpdatesActive(true)
            viewModel.refreshForAppActivation()
            viewModel.checkLocationAndSetOrigin()
            settingsViewModel.refreshLiveActivityAvailability()
            Task {
              await viewModel.refreshTimetables()
              await weatherViewModel.refreshIfNeeded()
            }
            handlePendingShortcutRequest()
          } else {
            setAutomaticUpdatesActive(false)
          }
        }
        .onChange(of: shortcutRequestCenter.pendingRequest?.id) { _, _ in
          handlePendingShortcutRequest()
        }
        // 説明画面などを閉じて通常のホームへ戻ったら、預かっていた依頼を実行します。
        .onChange(of: coordinator.state) { _, _ in
          handlePendingShortcutRequest()
        }
        // 経路・検索方法・時刻のいずれを変えても、その場で結果へ反映します。
        // 実行ボタンを置かないぶん、変更が即座に画面へ出ることを保証します。
        .onChange(of: viewModel.selectedRoute) { _, _ in
          viewModel.performSearch()
        }
        .onChange(of: viewModel.serviceDay) { _, _ in
          viewModel.persistSearchPreferences()
          viewModel.performSearch()
        }
        .onChange(of: viewModel.searchType) { _, _ in
          viewModel.persistSearchPreferences()
          viewModel.performSearch()
        }
        .onChange(of: viewModel.searchTime) { _, _ in
          viewModel.persistSearchPreferences()
          viewModel.performSearch()
        }
        .sheet(isPresented: Binding(
          get: { coordinator.isTutorialPresented },
          set: { if !$0 { coordinator.send(.dismiss) } }
        )) {
          TutorialView {
            coordinator.send(.tutorialCompleted)
          }
            .environment(\.sky, palette)
            .environment(\.skyWeather, weatherViewModel.weather)
            .environment(\.skyCardOpacity, settingsViewModel.cardOpacity)
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: Binding(
          get: { coordinator.isSettingsPresented },
          set: { if !$0 { coordinator.send(.dismiss) } }
        )) {
          SettingsView(
            viewModel: settingsViewModel,
            weatherViewModel: weatherViewModel
          )
            .environment(\.sky, palette)
            .environment(\.skyWeather, weatherViewModel.weather)
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: Binding(
          get: { coordinator.isNotificationsPresented },
          set: { if !$0 { coordinator.send(.dismiss) } }
        )) {
          NotificationManagementView(
            viewModel: notificationViewModel,
            liveActivityBusID: viewModel.trackedBusId,
            onEndLiveActivity: viewModel.endLiveActivity
          )
          .environment(\.sky, palette)
          .environment(\.skyWeather, weatherViewModel.weather)
          .environment(\.skyCardOpacity, settingsViewModel.cardOpacity)
          .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: Binding(
          get: { coordinator.isNotificationOptionsPresented },
          set: { if !$0 { coordinator.send(.dismiss) } }
        )) {
          if let bus = coordinator.selectedBus {
            NotificationOptionsView(
              bus: bus,
              routeName: viewModel.selectedRoute.rawValue,
              tripReport: coordinator.selectedTripReport,
              scheduledNotification: notificationViewModel.notification(for: bus.id),
              permissionStatus: notificationViewModel.permissionStatus,
              liveActivityBusID: viewModel.trackedBusId,
              isLiveActivityEnabled: settingsViewModel.shouldUseLiveActivity,
              isLiveActivityAvailable: settingsViewModel.isLiveActivityAvailable,
              onOpenNotificationSettings: notificationViewModel.openNotificationSettings,
              onSchedule: { minutes in scheduleNotification(minutes: minutes) },
              onStartLiveActivity: {
                if notificationViewModel.notification(for: bus.id) == nil {
                  scheduleNotification(minutes: 5, startLiveActivity: true)
                } else {
                  viewModel.startLiveActivity(for: bus)
                  coordinator.send(.dismiss)
                }
              },
              onEndLiveActivity: {
                viewModel.endLiveActivity()
              }
            )
            .environment(\.sky, palette)
            .environment(\.skyWeather, weatherViewModel.weather)
            .environment(\.skyCardOpacity, settingsViewModel.cardOpacity)
            .presentationDragIndicator(.visible)
          }
        }
        .alert(L10n.Notify.resultTitle, isPresented: Binding(
          get: { coordinator.isNotificationResultPresented },
          set: { if !$0 { coordinator.send(.dismiss) } }
        )) {
          Button(L10n.Common.ok) { coordinator.send(.dismiss) }
        } message: {
          Text(coordinator.notificationMessage ?? "")
        }
        .alert(
          L10n.LiveActivity.errorTitle,
          isPresented: Binding(
            get: { coordinator.isLiveActivityErrorPresented },
            set: { if !$0 {
              viewModel.liveActivityError = nil
              coordinator.send(.clearError)
            } }
          )
        ) {
          Button(L10n.LiveActivity.openSettings) {
            viewModel.openAppSettings()
            viewModel.liveActivityError = nil
            coordinator.send(.clearError)
          }
          Button(L10n.Common.ok) {
            viewModel.liveActivityError = nil
            coordinator.send(.clearError)
          }
        } message: {
          Text(coordinator.liveActivityErrorMessage ?? L10n.LiveActivity.genericError)
        }
        .onChange(of: viewModel.liveActivityError) { _, errorMessage in
          if let errorMessage {
            SkyHaptics.failure()
            coordinator.send(.liveActivityFailed(errorMessage))
            viewModel.liveActivityError = nil
          }
        }
    }
    .environment(\.sky, palette)
    .environment(\.skyWeather, weatherViewModel.weather)
    .environment(\.skyCardOpacity, settingsViewModel.cardOpacity)
    // バスの運行時刻は海浜幕張の日本時間です。端末が海外にあっても
    // DatePickerと時刻表示が運行地域の時刻からずれないよう固定します。
    .environment(\.timeZone, AppCalendar.timeZone)
    .animation(
      reduceMotion ? nil : .easeInOut(duration: paletteAnimationDuration),
      value: palette
    )
    .preferredColorScheme(settingsViewModel.preferredColorScheme(for: palette))
  }

  // MARK: - タブの構成

  @ViewBuilder
  private var mainTabContent: some View {
#if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      liquidGlassTabContent
    } else {
      legacyTabContent
    }
#else
    legacyTabContent
#endif
  }

  private var legacyTabContent: some View {
    VStack(spacing: 0) {
      TabView(selection: $selectedTab) {
        homeTab
          .tag(MainTab.home)

        timetableTab
          .tag(MainTab.timetable)
      }
      .tabViewStyle(.page(indexDisplayMode: .never))
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: selectedTab)

      SkyTabBar(selection: $selectedTab)
    }
    .background(SkyBackground())
  }

#if compiler(>=6.2)
  @available(iOS 26.0, *)
  private var liquidGlassTabContent: some View {
    // iOS 26のタブは各タブを独自の面に載せるため、TabView全体ではなく
    // タブごとに背景を敷きます。
    TabView(selection: $selectedTab) {
      homeTab
        .background(SkyBackground())
        .tabItem {
          Label(MainTab.home.title, systemImage: MainTab.home.systemName)
            .accessibilityLabel(MainTab.home.accessibilityLabel)
        }
        .tag(MainTab.home)

      timetableTab
        .background(SkyBackground())
        .tabItem {
          Label(MainTab.timetable.title, systemImage: MainTab.timetable.systemName)
            .accessibilityLabel(MainTab.timetable.accessibilityLabel)
        }
        .tag(MainTab.timetable)
    }
    .tabViewStyle(.tabBarOnly)
    .tint(palette.accent)
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: selectedTab)
  }
#endif

  private var timetableTab: some View {
    TimetableTabView(
      viewModel: viewModel,
      scheduledBusIDs: scheduledBusIDs,
      onSelectBus: { selectBus($0, fallbackServiceDate: viewModel.timetableServiceDate) }
    )
  }

  // MARK: - ホーム

  private var homeTab: some View {
    ScrollView(showsIndicators: false) {
      VStack(alignment: .leading, spacing: SkyMetrics.sectionSpacing) {
        HomeHeaderBar(
          hasScheduledNotification: !scheduledBusIDs.isEmpty,
          notificationAction: { coordinator.send(.showNotifications) },
          settingsAction: { coordinator.send(.showSettings) },
          helpAction: { coordinator.send(.showTutorial) }
        )

        serviceDayNotice
        departuresSection
        TimetableSyncBanner(viewModel: viewModel)

        RouteHeaderCard(
          viewModel: viewModel,
          locationAction: viewModel.useCurrentLocationForRoute
        )

        ServiceDayTimeCard(viewModel: viewModel)

        followingDepartures
        serviceFooter
      }
      .padding(.horizontal, horizontalPadding)
      .padding(.top, 8)
      .padding(.bottom, SkyMetrics.scrollBottomInset)
      // 横に広い画面では、1行が長くなりすぎないところで幅を止めて中央に置きます。
      .frame(maxWidth: SkyMetrics.contentMaxWidth)
      .frame(maxWidth: .infinity)
    }
    .refreshable { await viewModel.refreshTimetables(force: true) }
  }

  /// 便の情報をまとめたカードです。
  ///
  /// 最も重要な発車時刻と通知操作を、条件入力より上に置きます。
  @ViewBuilder
  private var departuresSection: some View {
    if case let .failed(message) = viewModel.state {
      NoticeCard(
        title: L10n.Result.failedTitle,
        message: message,
        systemImage: "exclamationmark.triangle.fill",
        isWarning: true
      )
    } else if let nextBus = viewModel.searchResults.first {
      VStack(alignment: .leading, spacing: 16) {
        NextDepartureHero(
          bus: nextBus,
          remainingMinutes: viewModel.remainingMinutes[nextBus.id],
          isNotificationScheduled: scheduledBusIDs.contains(nextBus.id),
          sectionTitle: viewModel.resultSectionTitle,
          isRealtime: viewModel.isRealtimeContext,
          notificationUnavailableReason: viewModel.notificationUnavailableReason,
          notifyAction: { selectBus(nextBus) }
        )

      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .skyCard(padding: 20)
    } else if viewModel.hasTimetableData {
      NoticeCard(
        title: L10n.Result.emptyTitle,
        message: L10n.Result.emptyMessage,
        systemImage: "bus",
        isWarning: false
      )
    }
  }

  /// 次の便に続く候補です。検索結果が1件だけのときは表示しません。
  @ViewBuilder
  private var followingDepartures: some View {
    let followingBuses = Array(viewModel.searchResults.dropFirst())

    if !followingBuses.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        SkySectionLabel(text: viewModel.followingSectionTitle)

        ForEach(followingBuses) { bus in
          UpcomingDepartureRow(
            bus: bus,
            countdown: viewModel.countdownMessages[bus.id],
            isNotificationScheduled: scheduledBusIDs.contains(bus.id),
            canSchedule: viewModel.notificationUnavailableReason == nil,
            action: { selectBus(bus) }
          )
        }
      }
      .skyCard(padding: 20)
    }
  }

  /// 運休日でも時刻は調べられるようにしたうえで、運休であることは必ず伝えます。
  @ViewBuilder
  private var serviceDayNotice: some View {
    if let message = viewModel.serviceDayNotice {
      NoticeCard(
        title: L10n.Result.serviceNoticeTitle,
        message: message,
        systemImage: "calendar.badge.exclamationmark",
        isWarning: true
      )
    }
  }

  private var serviceFooter: some View {
    DynamicTypeStack(verticalAlignment: .center, spacing: 8) {
      Circle()
        .fill(palette.positive)
        .frame(width: 6, height: 6)
      Text(L10n.Result.footer)
        .dynamicFont(size: 12, relativeTo: .caption, weight: .regular)
        .foregroundStyle(palette.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(.top, 2)
  }

  private func setAutomaticUpdatesActive(_ isActive: Bool) {
    skyClock.setAutomaticUpdatesActive(isActive)
    viewModel.setAutomaticUpdatesActive(isActive)
    weatherViewModel.setAutomaticRefreshActive(isActive)
  }

  // MARK: - 通知の操作

  private func selectBus(_ bus: Bus, fallbackServiceDate: Date? = nil) {
    let report = (bus.scheduledServiceDate ?? fallbackServiceDate).map {
      TimetableTripReport(
        routeID: viewModel.selectedRoute.timetableID,
        routeName: viewModel.selectedRoute.rawValue,
        serviceDate: $0,
        bus: bus
      )
    }
    coordinator.send(.selectBus(bus, report: report))
  }

  private func scheduleNotification(
    minutes: Int,
    startLiveActivity: Bool? = nil
  ) {
    guard let bus = coordinator.selectedBus else { return }
    notificationViewModel.scheduleNotification(
      for: bus,
      routeName: viewModel.selectedRoute.rawValue,
      minutesBefore: minutes
    ) { result in
      switch result {
      case let .success(item):
        let shouldStartLiveActivity = startLiveActivity
          ?? settingsViewModel.shouldUseLiveActivity
        let liveActivityMessage = startLiveActivityIfNeeded(
          for: bus,
          routeName: viewModel.selectedRoute.rawValue,
          shouldStart: shouldStartLiveActivity
        )
        // 通知の登録は結果が文字でしか分からないので、成否を手応えでも返します。
        SkyHaptics.success()
        coordinator.send(.notificationScheduled(
          L10n.Notify.scheduledMessage(
            item.busDescription,
            item.notificationDescription,
            liveActivityMessage
          )
        ))
      case let .failure(error):
        SkyHaptics.failure()
        coordinator.send(.notificationScheduled(error.localizedDescription))
      }
    }
  }

  private func startLiveActivityIfNeeded(
    for bus: Bus,
    routeName: String,
    shouldStart: Bool
  ) -> String {
    guard shouldStart else { return "" }

    if viewModel.trackedBusId == bus.id {
      return L10n.Notify.alsoLiveActivity
    }

    guard viewModel.trackedBusId == nil else {
      return L10n.Notify.onlyNormalNotification
    }

    viewModel.startLiveActivity(for: bus, routeName: routeName)
    if viewModel.trackedBusId == bus.id {
      return L10n.Notify.liveActivityStarted
    }

    // 通常通知は登録済みなので、Live Activityの失敗も同じ完了画面で伝えます。
    viewModel.liveActivityError = nil
    return L10n.Notify.liveActivityFailed
  }

  // MARK: - ショートカットからの依頼

  /// ショートカットから預かった依頼を、画面が受けられる状態のときに実行します。
  ///
  /// Live Activityは前面でないと開始できず、説明画面やSheetの表示中に割り込むと
  /// 表示中の内容を閉じてしまいます。そのため、通常のホームを見せられるようになるまで
  /// 依頼は預かったままにします。
  private func handlePendingShortcutRequest() {
    guard scenePhase == .active,
          coordinator.state == .dashboard,
          let request = shortcutRequestCenter.takePendingRequest() else {
      return
    }

    switch request.action {
    case let .openRoute(route):
      // ウィジェットのタップと同じく、選んだ経路をそのまま画面へ反映します。
      viewModel.selectRouteFromWidget(route)
      selectedTab = .home
      shortcutRequestCenter.finish(request.id, with: .succeeded(route.rawValue))

    case let .startBusAlert(route, minutesBefore, startsLiveActivity):
      scheduleBusAlertFromShortcut(
        requestID: request.id,
        route: route,
        minutesBefore: minutesBefore,
        startsLiveActivity: startsLiveActivity
      )
    }
  }

  /// 指定した経路の次の便に通知を設定し、結果をショートカットへ返します。
  ///
  /// 登録やLive Activityの開始は、画面から操作したときと同じ処理を通します。
  /// 権限の拒否や過去になる通知などの扱いが、画面操作と食い違わないようにするためです。
  private func scheduleBusAlertFromShortcut(
    requestID: UUID,
    route: BusRoute,
    minutesBefore: Int,
    startsLiveActivity: Bool
  ) {
    let now = AppDate.now()

    let bus: Bus
    switch ShortcutBusSelector.select(
      on: route,
      minutesBefore: minutesBefore,
      now: now,
      snapshot: viewModel.timetableSnapshot(for: route)
    ) {
    case let .success(selectedBus):
      bus = selectedBus
    case let .failure(failure):
      SkyHaptics.failure()
      coordinator.send(.notificationScheduled(failure.message))
      shortcutRequestCenter.finish(requestID, with: .failed(failure.message))
      return
    }

    notificationViewModel.scheduleNotification(
      for: bus,
      routeName: route.rawValue,
      minutesBefore: minutesBefore,
      now: now
    ) { result in
      switch result {
      case let .success(item):
        // 画面の選択を変えずに済むよう、Live Activityには指定の経路名を渡します。
        let liveActivityMessage = startLiveActivityIfNeeded(
          for: bus,
          routeName: route.rawValue,
          shouldStart: startsLiveActivity
        )
        SkyHaptics.success()
        coordinator.send(.notificationScheduled(
          L10n.Notify.scheduledMessage(
            item.busDescription,
            item.notificationDescription,
            liveActivityMessage
          )
        ))
        shortcutRequestCenter.finish(
          requestID,
          with: .succeeded(shortcutSuccessMessage(
            route: route,
            bus: bus,
            minutesBefore: minutesBefore,
            liveActivityMessage: liveActivityMessage
          ))
        )
      case let .failure(error):
        SkyHaptics.failure()
        coordinator.send(.notificationScheduled(error.localizedDescription))
        shortcutRequestCenter.finish(requestID, with: .failed(error.localizedDescription))
      }
    }
  }

  /// ショートカットが返す文です。画面の完了表示より短くまとめます。
  private func shortcutSuccessMessage(
    route: BusRoute,
    bus: Bus,
    minutesBefore: Int,
    liveActivityMessage: String
  ) -> String {
    let scheduled = L10n.Shortcut.alertScheduled(route.rawValue, bus.departure, minutesBefore)
    let liveActivity = liveActivityMessage.trimmingCharacters(in: .whitespacesAndNewlines)
    return liveActivity.isEmpty ? scheduled : "\(scheduled)\n\(liveActivity)"
  }
}

struct ContentView_Previews: PreviewProvider {
  static var previews: some View {
    ContentView()
  }
}
