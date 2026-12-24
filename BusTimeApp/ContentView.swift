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
  @ObservedObject private var busPicker = BusPickerState.shared
  @StateObject private var viewModel = HomeViewModel()
  @StateObject private var coordinator = AppCoordinator()
  @StateObject private var settingsViewModel = SettingsViewModel()
  @StateObject private var notificationViewModel = NotificationViewModel.shared
  @State private var selectedTimetableDay: Date?
  @State private var tripFilter: TripFilter = .all
  @State private var isShortScreen = false
  @State private var homeSearch = HomeTripSearch.restored(at: AppDate.now())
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

  /// 表示を終了します。コントロールセンターが付けた通知は、表示と一緒に取り消します。
  private func endLiveActivity() {
    let reminder = notificationViewModel.scheduledNotifications.first {
      $0.belongsToControl(viewModel.trackedControlReminderID)
    }
    if let reminder { notificationViewModel.cancelNotification(for: reminder) }
    viewModel.endLiveActivity()
  }

  /// 通知を取り消します。同じ便のLive Activityだけが残らないよう、一緒に終了します。
  private func cancelNotifications(_ items: [ScheduledBusNotification]) {
    items.forEach(notificationViewModel.cancelNotification)
    viewModel.endLiveActivity { activity in
      items.contains { $0.busID == activity.busID && $0.departureDate == activity.departureDate }
    }
  }

  private func scheduledBusIDs(on date: Date) -> Set<String> {
    notificationViewModel.alertedBusIDs(on: date)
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
          viewModel.restoreLiveActivity()
          setAutomaticUpdatesActive(true)
          // アプリが起動していないところへ届いた依頼は、画面が出てから受け取ります。
          handlePendingShortcutRequest()
        }
        .task {
          await viewModel.refreshTimetables()
          await weatherViewModel.refreshIfNeeded()
        }
        .task { await viewModel.watchTimetableConnectivity() }
        .task { await viewModel.watchLiveActivities() }
        .onChange(of: homeSearch) { _, search in search.persist(at: AppDate.now()) }
        .onOpenURL { url in
          // ウィジェットのタップで開かれたときは、その経路に合わせます。
          guard let route = SharedAppData.route(from: url) else { return }
          homeSearch = HomeTripSearch()
          viewModel.selectRouteFromWidget(route)
          // 検索結果はホームタブにあるので、そちらへ寄せます。
          selectedTab = .home
        }
        .onChange(of: scenePhase) { _, newPhase in
          if newPhase == .active {
            setAutomaticUpdatesActive(true)
            notificationViewModel.refresh()
            viewModel.restoreLiveActivity()
            let now = AppDate.now()
            if homeSearch.time != nil && homeSearch.target(at: now) < now {
              homeSearch = HomeTripSearch()
            }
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
        .onChange(of: coordinator.state) { _, state in
          // アプリの外で始めた・止めた表示も、通知の管理画面に正しく出します。
          if state == .notifications { viewModel.restoreLiveActivity() }
          handlePendingShortcutRequest()
        }
        // 経路・検索方法・時刻のいずれを変えても、その場で結果へ反映します。
        // 実行ボタンを置かないぶん、変更が即座に画面へ出ることを保証します。
        .onChange(of: viewModel.selectedRoute) { _, _ in
          tripFilter = .all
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
          set: { if !$0 { coordinator.send(.dismissed(.tutorial)) } }
        )) {
          TutorialView {
            coordinator.send(.tutorialCompleted)
          }
            .environment(\.sky, palette)
            .environment(\.skyWeather, weatherViewModel.displayedWeather)
            .environment(\.skyCardOpacity, settingsViewModel.cardOpacity)
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: Binding(
          get: { coordinator.isWhatsNewPresented },
          set: { if !$0 { coordinator.send(.dismissed(.whatsNew)) } }
        )) {
          WhatsNewView()
            .environment(\.sky, palette)
            .environment(\.skyWeather, weatherViewModel.displayedWeather)
            .environment(\.skyCardOpacity, settingsViewModel.cardOpacity)
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: Binding(
          get: { coordinator.isSettingsPresented },
          set: { if !$0 { coordinator.send(.dismissed(.settings)) } }
        )) {
          SettingsView(
            viewModel: settingsViewModel,
            weatherViewModel: weatherViewModel,
            notificationViewModel: notificationViewModel,
            timetableSnapshots: viewModel.timetableSnapshots
          )
            .environment(\.sky, palette)
            .environment(\.skyWeather, weatherViewModel.displayedWeather)
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: Binding(
          get: { coordinator.isNotificationsPresented },
          set: { if !$0 { coordinator.send(.dismissed(.notifications)) } }
        )) {
          NotificationManagementView(
            viewModel: notificationViewModel,
            liveActivityTrip: viewModel.trackedTripDescription,
            onEndLiveActivity: endLiveActivity,
            onCancel: cancelNotifications
          )
          .environment(\.sky, palette)
          .environment(\.skyWeather, weatherViewModel.displayedWeather)
          .environment(\.skyCardOpacity, settingsViewModel.cardOpacity)
          .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: Binding(
          get: { coordinator.isNotificationOptionsPresented },
          set: { if !$0 { coordinator.send(.dismissed(.notificationOptions)) } }
        )) {
          if let bus = coordinator.selectedBus {
            let routine = notificationViewModel.routine(for: bus, routeName: viewModel.selectedRoute.rawValue)
            NotificationOptionsView(
              bus: bus,
              routeName: viewModel.selectedRoute.rawValue,
              tripReport: coordinator.selectedTripReport,
              scheduledNotification: notificationViewModel.notification(for: bus),
              routine: routine,
              routineUpdateFailed: routine.map { notificationViewModel.unconfirmedRoutineIDs.contains($0.id) } ?? false,
              nextRoutineDate: routine.flatMap { notificationViewModel.nextRoutineAlert(for: $0)?.notificationDate },
              canAddRoutine: notificationViewModel.canAddRoutine,
              permissionStatus: notificationViewModel.permissionStatus,
              isTrackingBus: viewModel.isTracking(bus),
              hasLiveActivity: viewModel.trackedBusId != nil,
              isLiveActivityEnabled: settingsViewModel.shouldUseLiveActivity,
              isLiveActivityAvailable: settingsViewModel.isLiveActivityAvailable,
              onOpenNotificationSettings: notificationViewModel.openNotificationSettings,
              onSchedule: { minutes in scheduleNotification(minutes: minutes) },
              onSetRoutine: { minutes in setRoutine(for: bus, minutes: minutes) },
              onRemoveRoutine: {
                guard let routine else { return }
                Task { await notificationViewModel.removeRoutine(routine) }
              },
              onStartLiveActivity: {
                if notificationViewModel.notification(for: bus) == nil {
                  guard let lead = bus.activityReminderLead(at: AppDate.now()) else {
                    coordinator.send(.notificationScheduled(L10n.ScheduleError.tooLate))
                    return
                  }
                  scheduleNotification(minutes: lead, startLiveActivity: true)
                } else {
                  viewModel.startLiveActivity(for: bus)
                  coordinator.send(.dismiss)
                }
              },
              onEndLiveActivity: endLiveActivity
            )
            .environment(\.sky, palette)
            .environment(\.skyWeather, weatherViewModel.displayedWeather)
            .environment(\.skyCardOpacity, settingsViewModel.cardOpacity)
            .presentationDragIndicator(.visible)
          }
        }
        .alert(L10n.Notify.resultTitle, isPresented: Binding(
          get: { coordinator.isNotificationResultPresented },
          set: { if !$0 { coordinator.send(.dismissed(.notificationResult)) } }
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
    // 入力中の問い合わせなどを閉じずに、既存シートを閉じた時点で表示する。
    .fullScreenCover(isPresented: Binding(
      get: { busPicker.isPresented && coordinator.state == .dashboard },
      set: { busPicker.isPresented = $0 }
    ), onDismiss: {
      viewModel.restoreLiveActivity()
      notificationViewModel.refresh()
    }) {
      BusPickerView()
        .id(busPicker.requestID)
        .presentationBackground(.clear)
    }
    .modifier(NotificationTimetableSync(
      viewModel: viewModel,
      notificationViewModel: notificationViewModel,
      coordinator: coordinator,
      isActive: scenePhase == .active,
      isPickerPresented: busPicker.isPresented
    ))
    .environment(\.sky, palette)
    .environment(\.skyWeather, weatherViewModel.displayedWeather)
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
    let base = AppCalendar.japan.startOfDay(for: viewModel.timetableServiceDate)
    let day = viewModel.displayedTimetableDay(from: base, selection: selectedTimetableDay)
    return TimetableTabView(
      filter: $tripFilter,
      viewModel: viewModel,
      scheduledBusIDs: scheduledBusIDs(on: day),
      onSelectBus: { selectBus($0, fallbackServiceDate: day) },
      selectedDay: $selectedTimetableDay,
      baseDay: base,
      displayDay: day
    )
  }

  // MARK: - ホーム

  private var homeTab: some View {
    ScrollView(showsIndicators: false) {
      VStack(alignment: .leading, spacing: isShortScreen ? SkyMetrics.shortScreenSpacing : 12) {
        HomeHeaderBar(
          hasScheduledNotification: !notificationViewModel.scheduledNotifications.isEmpty
            || !notificationViewModel.routineNotices.isEmpty,
          notificationAction: { coordinator.send(.showNotifications) },
          settingsAction: { coordinator.send(.showSettings) },
          helpAction: { coordinator.send(.showTutorial) }
        )

        RouteHeaderCard(
          viewModel: viewModel,
          locationAction: viewModel.useCurrentLocationForRoute
        )

        TimelineView(.everyMinute) { _ in
          let now = AppDate.now()
          ServiceDayTimeCard(
            search: $homeSearch,
            tripFilter: viewModel.selectedRoute.offersTripFilter ? $tripFilter : nil,
            now: now
          )
            .onChange(of: AppCalendar.japan.startOfDay(for: now)) { _, today in
              if let day = homeSearch.day, day < today { homeSearch = HomeTripSearch() }
            }
          if let closure = ClosurePeriodNotice.startingTomorrow(in: viewModel.timetableSnapshots, now: now) {
            SkyNoticeRow(message: closure.message, systemImage: "calendar.badge.exclamationmark", isWarning: true)
              .skyCaptionSurface(palette)
              .accessibilityElement(children: .combine)
              .accessibilityIdentifier("closure-notice")
          }
          if weatherViewModel.weather.expectsRain(at: now) {
            SkyNoticeRow(message: L10n.Weather.rainSoon, systemImage: "umbrella.fill")
              .skyCaptionSurface(palette)
              .accessibilityElement(children: .combine)
              .accessibilityIdentifier("rain-notice")
          }
          departuresSection(at: now)
        }
        TimetableSyncBanner(viewModel: viewModel)
        serviceFooter
      }
      .padding(.horizontal, horizontalPadding)
      .padding(.top, 8)
      .padding(.bottom, SkyMetrics.scrollBottomInset)
      // 横に広い画面では、1行が長くなりすぎないところで幅を止めて中央に置きます。
      .frame(maxWidth: SkyMetrics.contentMaxWidth)
      .frame(maxWidth: .infinity)
      .environment(\.isShortScreen, isShortScreen)
    }
    .onGeometryChange(for: Bool.self) { $0.size.height < SkyMetrics.shortScreenHeight } action: {
      isShortScreen = $0
    }
    .refreshable { await viewModel.refreshTimetables(force: true) }
  }

  /// 便の情報をまとめたカードです。
  ///
  /// 発車時刻と通知操作を、コンパクトな条件欄のすぐ下に表示します。
  @ViewBuilder
  private func departuresSection(at now: Date) -> some View {
    let trips = viewModel.homeTrips(homeSearch, at: now, filter: tripFilter)
    if case let .failed(message) = viewModel.state, trips.isEmpty, viewModel.hasTimetableData {
      NoticeCard(title: L10n.Result.failedTitle, message: message,
                 systemImage: "exclamationmark.triangle.fill", isWarning: true)
    } else if !trips.isEmpty {
      if homeSearch.day == nil && homeSearch.time == nil && viewModel.isClosed(on: now) {
        SkyNoticeRow(message: L10n.When.closed, systemImage: "calendar.badge.exclamationmark", isWarning: true)
          .skyCaptionSurface(palette)
      }
      RecommendedTrips(showsServiceKind: viewModel.selectedRoute.offersTripFilter,
                       trips: trips, search: homeSearch, now: now,
                       outlook: viewModel.nextTripOutlook(homeSearch, at: now, filter: tripFilter),
                       scheduled: { notificationViewModel.hasAlert(for: $0) },
                       select: { selectBus($0) })
    } else if viewModel.hasTimetableData {
      let closed = viewModel.isClosed(on: homeSearch.target(at: now))
      NoticeCard(title: closed ? L10n.Result.serviceNoticeTitle : L10n.Result.emptyTitle,
                 message: closed ? L10n.When.closed :
                  (tripFilter != .all ? L10n.TripKind.empty :
                    (homeSearch.type == .arrival ? L10n.When.noArrival : L10n.When.noDeparture)),
                 systemImage: closed ? "calendar.badge.exclamationmark" : "bus", isWarning: closed)
    } else {
      TimetableEmptyState(viewModel: viewModel)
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
    .skyCaptionSurface(palette)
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
    var selected = bus
    selected.scheduledServiceDate = bus.scheduledServiceDate ?? fallbackServiceDate
    coordinator.send(.selectBus(selected, report: report))
  }

  private func setRoutine(for bus: Bus, minutes: Int) {
    let routeName = viewModel.selectedRoute.rawValue
    Task {
      await notificationViewModel.setRoutine(for: bus, routeName: routeName, minutesBefore: minutes)
      // 登録の結果は同じ画面の「次回のお知らせ」で伝えます。
      let isScheduled = notificationViewModel.routine(for: bus, routeName: routeName)
        .map { !notificationViewModel.unconfirmedRoutineIDs.contains($0.id)
          && notificationViewModel.nextRoutineAlert(for: $0) != nil } ?? false
      isScheduled ? SkyHaptics.success() : SkyHaptics.failure()
    }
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
    guard bus.canStartActivity(at: AppDate.now()) else { return L10n.Notify.onlyNormalNotification }

    if viewModel.isTracking(bus) {
      return L10n.Notify.alsoLiveActivity
    }

    guard viewModel.trackedBusId == nil else {
      return L10n.Notify.onlyNormalNotification
    }

    viewModel.startLiveActivity(for: bus, routeName: routeName)
    if viewModel.isTracking(bus) {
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
      homeSearch = HomeTripSearch()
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

/// 起動・復帰・時刻表の更新のたびに、登録済みの通知を最新の時刻表へ合わせます。
private struct NotificationTimetableSync: ViewModifier {
  @ObservedObject var viewModel: HomeViewModel
  @ObservedObject var notificationViewModel: NotificationViewModel
  @ObservedObject var coordinator: AppCoordinator
  let isActive: Bool
  let isPickerPresented: Bool

  private struct Trigger: Equatable {
    let isActive: Bool
    let versions: [String: Int]
  }

  /// 入力中の画面を閉じないよう、通常のホームへ戻るまでお知らせを待ちます。
  private var canPresent: Bool {
    isActive && coordinator.state == .dashboard && !isPickerPresented
  }

  func body(content: Content) -> some View {
    content
      .task(id: Trigger(isActive: isActive, versions: viewModel.timetableSnapshots.mapValues(\.version))) {
        guard isActive else { return }
        // 画面に残った古い時刻表で、バックグラウンドで直した通知を元へ戻さないようにします。
        await viewModel.adoptRefreshedTimetables()
        await notificationViewModel.synchronize(with: viewModel.timetableSnapshots)
      }
      .onChange(of: notificationViewModel.timetableChangeMessage) { _, _ in presentChanges() }
      .onChange(of: canPresent) { _, _ in presentChanges() }
  }

  private func presentChanges() {
    guard canPresent, let message = notificationViewModel.timetableChangeMessage else { return }
    notificationViewModel.clearTimetableChangeMessage()
    coordinator.send(.notificationScheduled(message))
  }
}
