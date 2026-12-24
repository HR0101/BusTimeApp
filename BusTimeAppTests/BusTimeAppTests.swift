//
//  BusTimeAppTests.swift
//  BusTimeAppTests
//
//  Created by hara ryuto   on 2025/06/13.
//

import ActivityKit
import Foundation
import CoreLocation
import SwiftUI
import UIKit
@preconcurrency import UserNotifications
import Testing
@testable import BusTimeApp

struct BusTimeAppTests {

    @Test func example() async throws {
        // Write your test here and use APIs like `#expect(...)` to check expected conditions.
    }

    @Test func homeStateMachineTransitions() {
        var machine = HomeStateMachine()

        #expect(machine.state == .idle)
        machine.send(.searchStarted)
        #expect(machine.state == .searching)
        machine.send(.searchSucceeded(hasResults: true))
        #expect(machine.state == .ready)
        machine.send(.searchSucceeded(hasResults: false))
        #expect(machine.state == .empty)
        machine.send(.serviceUnavailable("運休"))
        #expect(machine.state == .serviceUnavailable("運休"))
    }

    @Test @MainActor
    func appCoordinatorTransitions() {
        let suiteName = "BusTimeAppTests.AppCoordinator"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let coordinator = AppCoordinator(defaults: defaults)
        coordinator.send(.showSettings)
        #expect(coordinator.state == .settings)
        coordinator.send(.dismiss)
        #expect(coordinator.state == .dashboard)
        coordinator.send(.showTutorial)
        #expect(coordinator.state == .tutorial)
        coordinator.send(.tutorialCompleted)
        #expect(coordinator.state == .dashboard)
        #expect(defaults.bool(forKey: "hasSeenTutorial"))
        coordinator.send(.showNotifications)
        #expect(coordinator.state == .notifications)
        coordinator.send(.dismiss)
        #expect(coordinator.state == .dashboard)
    }

    @Test @MainActor
    func aLateDismissalDoesNotCloseTheNextScreen() {
        let coordinator = AppCoordinator(defaults: makeIsolatedDefaults())
        coordinator.send(.selectBus(Bus(departure: "8:00", arrival: "8:08", originName: "A", destinationName: "B")))
        coordinator.send(.notificationScheduled("設定しました"))
        // シートが閉じた知らせが、完了のアラートを出したあとに届いた場合です。
        coordinator.send(.dismissed(.notificationOptions))
        #expect(coordinator.state == .notificationResult)
        #expect(coordinator.notificationMessage == "設定しました")
        coordinator.send(.dismissed(.notificationResult))
        #expect(coordinator.state == .dashboard)
        #expect(coordinator.selectedBus == nil)
    }

    @Test
    func invalidTimesAreRejectedInsteadOfBecomingMidnight() {
        #expect(BusNotificationTimeCalculator.timeComponents(from: "0:04")?.minute == 4)
        for value in ["", "8", "x:30", "8:xx", "24:00", "8:60", "-1:00"] {
            #expect(BusNotificationTimeCalculator.timeComponents(from: value) == nil, "\(value)")
        }
    }

    @Test
    func widgetTimelineIncludesEveryMinuteAfterNow() {
        let minute = Date(timeIntervalSince1970: 1_786_496_400)
        for seconds in [0.0, 0.5, 20, 59.9] {
            let now = minute.addingTimeInterval(seconds)
            let dates = BusSchedule.timelineDates(from: now, count: 4)
            #expect(dates == [now] + [60.0, 120, 180].map { minute.addingTimeInterval($0) })
        }
        #expect(BusSchedule.timelineDates(from: minute, count: 1) == [minute])
    }

    @Test @MainActor
    func whatsNewAppearsOnceAfterUpdating() {
        let defaults = makeIsolatedDefaults()
        func launch(_ version: String) -> AppCoordinator {
            let coordinator = AppCoordinator(defaults: defaults, appVersion: version)
            coordinator.send(.launch)
            return coordinator
        }
        // 1.2で使い方を見終えた人には、1.3へ更新したときに一度だけ出します。
        launch("1.2").send(.tutorialCompleted)
        #expect(launch("1.2").state == .dashboard)
        let updated = launch("1.3")
        #expect(updated.state == .whatsNew)
        updated.send(.dismissed(.whatsNew))
        #expect(updated.state == .dashboard)
        for version in ["1.3", "1.3.1", "1.10"] {
            #expect(launch(version).state == .dashboard, "\(version)")
        }
    }

    @Test @MainActor
    func whatsNewReachesPeopleWhoSkipAVersionButNotNewUsers() {
        let updating = makeIsolatedDefaults()
        updating.set(true, forKey: "hasSeenTutorial")
        let skipped = AppCoordinator(defaults: updating, appVersion: "1.4")
        skipped.send(.launch)
        #expect(skipped.state == .whatsNew)

        let new = makeIsolatedDefaults()
        let first = AppCoordinator(defaults: new, appVersion: "1.3")
        first.send(.launch)
        #expect(first.state == .tutorial)
        first.send(.tutorialCompleted)
        let second = AppCoordinator(defaults: new, appVersion: "1.3")
        second.send(.launch)
        #expect(second.state == .dashboard)
    }

    @Test @MainActor
    func tutorialIsOnlyMarkedSeenAfterCompletion() {
        let defaults = makeIsolatedDefaults()
        let first = AppCoordinator(defaults: defaults)
        first.send(.launch)
        #expect(first.state == .tutorial)
        first.send(.dismiss)

        let reopened = AppCoordinator(defaults: defaults)
        reopened.send(.launch)
        #expect(reopened.state == .tutorial)
        reopened.send(.tutorialCompleted)

        let completed = AppCoordinator(defaults: defaults)
        completed.send(.launch)
        #expect(completed.state == .dashboard)
    }

    @Test
    func notificationTimeUsesServiceDayBoundary() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!

        let beforeBoundary = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 13, hour: 3, minute: 0)
        )!
        let currentServiceDay = BusNotificationTimeCalculator.departureDateForCurrentServiceDay(
            for: "0:04",
            from: beforeBoundary,
            calendar: calendar
        )!
        #expect(calendar.component(.day, from: currentServiceDay) == 13)
        #expect(calendar.component(.hour, from: currentServiceDay) == 0)
        #expect(calendar.component(.minute, from: currentServiceDay) == 4)

        let nextDeparture = BusNotificationTimeCalculator.nextDepartureDate(
            for: "0:04",
            from: beforeBoundary,
            calendar: calendar
        )!
        #expect(calendar.component(.day, from: nextDeparture) == 14)

        let afterBoundary = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 13, hour: 5, minute: 0)
        )!
        let nextServiceDay = BusNotificationTimeCalculator.nextDepartureDate(
            for: "0:04",
            from: afterBoundary,
            calendar: calendar
        )!
        #expect(calendar.component(.day, from: nextServiceDay) == 14)
        #expect(calendar.component(.hour, from: nextServiceDay) == 0)
    }

    @Test
    func notificationTimeCannotBeScheduledInThePast() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let now = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 12, hour: 7, minute: 55)
        )!

        let schedule = BusNotificationTimeCalculator.notificationDate(
            for: "8:00",
            minutesBefore: 10,
            from: now,
            calendar: calendar
        )
        #expect(schedule == nil)
    }

    @Test func controlOnlyOwnsTheOriginalRegistration() throws {
        var item = makeFutureScheduledNotification()
        let original = UUID()
        #expect(!item.belongsToControl(nil))
        item.registrationID = original
        let restored = try JSONDecoder().decode(ScheduledBusNotification.self, from: JSONEncoder().encode(item))
        #expect(restored.belongsToControl(original))
        #expect(!restored.belongsToControl(nil))
        item.registrationID = UUID()
        #expect(!item.belongsToControl(original))
    }

    @Test func activityButtonUsesTheLastAvailableReminder() throws {
        let departure = try #require(AppCalendar.japan.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 8)))
        var bus = Bus(departure: "8:00", arrival: "8:08", originName: "A", destinationName: "B")
        bus.scheduledServiceDate = departure
        for (seconds, expected) in [(301, 5), (300, 1), (180, 1), (61, 1), (60, nil), (0, nil)] as [(Int, Int?)] {
            let now = departure.addingTimeInterval(-Double(seconds))
            #expect(bus.activityReminderLead(at: now) == expected)
        }
    }

    @Test @MainActor
    func legacyNotificationStorageMigratesToVersionedEnvelope() throws {
        let defaults = makeIsolatedDefaults()
        let item = makeFutureScheduledNotification()
        defaults.set(
            try JSONEncoder().encode([item]),
            forKey: "scheduledBusNotifications"
        )

        let viewModel = NotificationViewModel(defaults: defaults)
        #expect(viewModel.scheduledNotifications == [item])

        let migratedData = try #require(
            defaults.data(forKey: "scheduledBusNotifications")
        )
        let migrated = try JSONDecoder().decode(
            StoredNotificationsEnvelope.self,
            from: migratedData
        )
        #expect(migrated.version == 1)
        #expect(migrated.notifications == [item])
    }

    @Test @MainActor
    func corruptNotificationStorageIsNotOverwritten() {
        let defaults = makeIsolatedDefaults()
        let corruptData = Data("not-json".utf8)
        defaults.set(corruptData, forKey: "scheduledBusNotifications")

        let viewModel = NotificationViewModel(defaults: defaults)
        #expect(viewModel.scheduledNotifications.isEmpty)
        #expect(defaults.data(forKey: "scheduledBusNotifications") == corruptData)
    }

    @Test
    func currentServiceDayDepartureDoesNotRollToTomorrow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let now = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 11, hour: 8, minute: 5)
        )!

        let currentServiceDayDeparture = BusNotificationTimeCalculator.departureDateForCurrentServiceDay(
            for: "8:00",
            from: now,
            calendar: calendar
        )!
        let nextDeparture = BusNotificationTimeCalculator.nextDepartureDate(
            for: "8:00",
            from: now,
            calendar: calendar
        )!

        #expect(calendar.component(.day, from: currentServiceDayDeparture) == 11)
        #expect(currentServiceDayDeparture < now)
        #expect(calendar.component(.day, from: nextDeparture) == 12)
    }

    @Test
    func currentServiceDayKeepsAfterMidnightBusOnTheCorrectDate() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let beforeDeparture = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 11, hour: 0, minute: 10)
        )!

        let departure = BusNotificationTimeCalculator.departureDateForCurrentServiceDay(
            for: "0:13",
            from: beforeDeparture,
            calendar: calendar
        )!

        #expect(calendar.component(.day, from: departure) == 11)
        #expect(calendar.component(.hour, from: departure) == 0)
        #expect(calendar.component(.minute, from: departure) == 13)
        #expect(departure > beforeDeparture)
    }

    @Test
    func liveActivityRemainingTimeOmitsSeconds() {
        let now = Date(timeIntervalSince1970: 0)

        #expect(
            BusRemainingTimeFormatter.string(
                until: now.addingTimeInterval(27 * 60 + 15),
                now: now
            ) == "27分"
        )
        #expect(
            BusRemainingTimeFormatter.string(
                until: now.addingTimeInterval(60 * 60 + 27 * 60 + 15),
                now: now
            ) == "1時間27分"
        )
        #expect(
            BusRemainingTimeFormatter.string(
                until: now.addingTimeInterval(2 * 60 * 60),
                now: now
            ) == "2時間"
        )
        #expect(
            BusRemainingTimeFormatter.string(
                until: now.addingTimeInterval(59),
                now: now
            ) == "1分未満"
        )
        #expect(
            BusRemainingTimeFormatter.string(until: now, now: now) == "出発済み"
        )
    }

    @Test
    func liveActivityContentExpiresAtDepartureOnEveryUpdate() {
        let departure = Date(timeIntervalSince1970: 1_800_000_000)
        let attributes = makeBusActivityAttributes(departureDate: departure)

        // 開始時も更新時も出発時刻を期限にします。
        // 期限を外すと、アプリが止まったまま出発したときにシステムが描き直しません。
        #expect(attributes.content(remainingMinutes: 12, isDeparted: false).staleDate == departure)
        #expect(attributes.content(remainingMinutes: 0, isDeparted: true).staleDate == departure)
    }

    @Test
    func liveActivityShowsDepartedWithoutAnUpdateFromTheApp() {
        let departure = Date(timeIntervalSince1970: 1_800_000_000)
        let beforeDeparture = departure.addingTimeInterval(-60)
        let attributes = makeBusActivityAttributes(departureDate: departure)
        let waiting = BusActivityAttributes.ContentState(remainingMinutes: 1, isDeparted: false)

        // 出発前は残り時間を出します。
        #expect(!attributes.showsDeparted(state: waiting, isStale: false, now: beforeDeparture))
        // アプリが停止していて更新が届かなくても、期限切れや出発時刻の経過で切り替えます。
        #expect(attributes.showsDeparted(state: waiting, isStale: true, now: beforeDeparture))
        #expect(attributes.showsDeparted(state: waiting, isStale: false, now: departure))
        // アプリから出発済みが届いたときは、そのまま従います。
        let departed = BusActivityAttributes.ContentState(remainingMinutes: 0, isDeparted: true)
        #expect(attributes.showsDeparted(state: departed, isStale: false, now: beforeDeparture))
    }

    @Test
    func departedLiveActivityIsDismissedOneMinuteAfterDeparture() {
        let departure = Date(timeIntervalSince1970: 1_800_000_000)
        let attributes = makeBusActivityAttributes(departureDate: departure)
        let dismissal = ActivityUIDismissalPolicy.after(departure.addingTimeInterval(60))

        #expect(attributes.departedDismissalPolicy(at: departure.addingTimeInterval(-1)) == nil)
        // 処理が重なっても、消す時刻は先へ延びません。
        #expect(attributes.departedDismissalPolicy(at: departure) == dismissal)
        #expect(attributes.departedDismissalPolicy(at: departure.addingTimeInterval(30)) == dismissal)
        // 後からアプリへ戻ったときは、すぐに回収します。
        #expect(attributes.departedDismissalPolicy(at: departure.addingTimeInterval(60)) == .immediate)
        #expect(attributes.departedDismissalPolicy(at: departure.addingTimeInterval(3600)) == .immediate)
    }

    @Test
    func departedControlLiveActivityIsDismissedImmediately() {
        let departure = Date(timeIntervalSince1970: 1_800_000_000)
        var attributes = makeBusActivityAttributes(departureDate: departure)
        attributes.startedFromControl = true

        #expect(attributes.departedDismissalPolicy(at: departure.addingTimeInterval(-1)) == nil)
        #expect(attributes.departedDismissalPolicy(at: departure) == .immediate)
    }

    @Test @MainActor
    func cardOpacityDefaultsToStandardAndPersistsChanges() {
        let suiteName = "BusTimeAppTests.CardOpacity"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let viewModel = SettingsViewModel(
            defaults: defaults,
            liveActivityAvailability: { true }
        )
        #expect(viewModel.cardOpacity == SkyCardOpacity.standard)

        viewModel.setCardOpacity(0.8)
        #expect(viewModel.cardOpacity == 0.8)

        // 範囲の外を渡しても、上限と下限に収まります。
        viewModel.setCardOpacity(1.6)
        #expect(viewModel.cardOpacity == SkyCardOpacity.maximum)
        viewModel.setCardOpacity(-0.4)
        #expect(viewModel.cardOpacity == SkyCardOpacity.minimum)

        // 次に起動したときも選んだ濃さが復元されます。
        viewModel.setCardOpacity(0.5)
        let restored = SettingsViewModel(
            defaults: defaults,
            liveActivityAvailability: { true }
        )
        #expect(restored.cardOpacity == 0.5)
    }

    @Test
    func cardCoverageFollowsOpacityAndDensity() {
        // 濃さを上げるほど、背景を隠す地が強く効きます。
        #expect(SkyCardOpacity.coverage(for: 0, isDense: false) == 0)
        #expect(SkyCardOpacity.coverage(for: 0.5, isDense: false) == 0.5)
        #expect(SkyCardOpacity.coverage(for: 1, isDense: false) == 1)

        // 文字が詰まった面は一段濃くなります。
        #expect(SkyCardOpacity.coverage(for: 0.5, isDense: true) == 0.75)
        // 上限を超えては濃くなりません。
        #expect(SkyCardOpacity.coverage(for: 1, isDense: true) == 1)
    }

    @Test
    func showButtonShapesStrengthensTheOutline() {
        // 「ボタンの形」がオンのときは、押せる範囲がはっきり分かるよう輪郭を濃くします。
        let normal = SkyButtonOutline.opacity(showButtonShapes: false)
        let emphasized = SkyButtonOutline.opacity(showButtonShapes: true)

        #expect(emphasized > normal)
        // ふだんは風景を邪魔しない薄さに保ちます。
        #expect(normal < 0.3)
    }

    @Test
    func accentKeepsItsLabelReadable() {
        // 選んだチップや主要なボタンは、強調色の上に文字を置きます。
        // 昼と夜の中間で白と黒のどちらを置いても足りない明るさになりやすいので、
        // どの時刻・季節でも余裕を持って読めることを確かめます。
        var worst = (ratio: Double.infinity, season: Season.spring, hour: 0.0)

        for season in Season.allCases {
            for step in 0..<(24 * 4) {
                let hour = Double(step) / 4
                let palette = SkyPalette.at(hour: hour, season: season)
                let background = components(of: palette.accent)
                let label = blend(components(of: palette.accentInk), over: background)
                let ratio = contrastRatio(label, background)
                if ratio < worst.ratio {
                    worst = (ratio, season, hour)
                }
            }
        }

        // 4.5ちょうどでは、実際の描画のわずかな差で下回ります。余裕を持たせます。
        #expect(
            worst.ratio >= 5.0,
            "強調色の上の文字が最も読みにくいのは\(worst.season)の\(worst.hour)時で、比は\(worst.ratio)でした"
        )
    }

    @Test
    func reduceTransparencyHidesTheSceneBehindCards() {
        // 「透明度を下げる」がオンのときは、濃さの設定にかかわらず地を敷き切ります。
        // 背景の風景が透けること自体が、この設定で避けたいことだからです。
        #expect(SkyCardOpacity.coverage(for: 0, isDense: false, reduceTransparency: true) == 1)
        #expect(SkyCardOpacity.coverage(for: 0.5, isDense: false, reduceTransparency: true) == 1)

        // オフのときは、これまでどおり設定の濃さに従います。
        #expect(SkyCardOpacity.coverage(for: 0, isDense: false, reduceTransparency: false) == 0)
    }

    @Test @MainActor
    func liveActivityDefaultsOnWhenAvailableAndPersistsChanges() {
        let suiteName = "BusTimeAppTests.LiveActivityPreference"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let defaultViewModel = SettingsViewModel(
            defaults: defaults,
            liveActivityAvailability: { true }
        )
        #expect(defaultViewModel.prefersLiveActivity)
        #expect(defaultViewModel.shouldUseLiveActivity)

        defaultViewModel.setLiveActivityEnabled(false)
        let restoredViewModel = SettingsViewModel(
            defaults: defaults,
            liveActivityAvailability: { true }
        )
        #expect(!restoredViewModel.prefersLiveActivity)
        #expect(!restoredViewModel.shouldUseLiveActivity)
    }

    @Test @MainActor
    func liveActivityDefaultsOffWhenUnavailable() {
        let suiteName = "BusTimeAppTests.LiveActivityUnavailable"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let viewModel = SettingsViewModel(
            defaults: defaults,
            liveActivityAvailability: { false }
        )
        #expect(!viewModel.prefersLiveActivity)
        #expect(!viewModel.shouldUseLiveActivity)
    }

    @Test
    func notificationIdentifiersAreUniqueForEachBus() {
        let first = BusNotificationIdentifier.value(for: "8:00-station")
        let second = BusNotificationIdentifier.value(for: "8:10-station")

        #expect(first == "bus_notification_8:00-station")
        #expect(first != second)
    }

    @Test
    func localizedTimeSeparatesEnglishPeriodAndKeeps24HourLocales() {
        let evening = makeTestDate(hour: 18, minute: 48)
        let morning = makeTestDate(hour: 6, minute: 48)
        #expect(TimeDisplayFormatter.string(from: evening, locale: Locale(identifier: "en_US")) == "6:48 PM")
        #expect(TimeDisplayFormatter.string(from: morning, locale: Locale(identifier: "en_US")) == "6:48 AM")
        #expect(TimeDisplayFormatter.string(from: evening, locale: Locale(identifier: "ja_JP")) == "18:48")
        #expect(TimeDisplayFormatter.string(from: evening, locale: Locale(identifier: "en_GB")) == "18:48")
    }

    @Test
    func skyPaletteSwitchesBetweenDayAndNight() {
        // 昼は明るい空なので暗い文字、夜は暗い空なので明るい文字になります。
        // 昼の長さは季節で変わるので、季節を決めてから確かめます。
        #expect(SkyPalette.at(hour: 12, season: .spring).isNight == false)
        #expect(SkyPalette.at(hour: 23, season: .spring).isNight == true)
        #expect(SkyPalette.at(hour: 3, season: .spring).isNight == true)
        #expect(SkyPalette.at(hour: 8, season: .spring).isNight == false)
    }

    @Test
    func skyPaletteIsContinuousAcrossMidnight() {
        // 0時と24時は同じキーフレームなので、日付をまたいでも色が飛びません。
        #expect(SkyPalette.at(hour: 0, season: .spring) == SkyPalette.at(hour: 24, season: .spring))
        // 範囲外の時刻は24時間周期に丸められます。
        #expect(SkyPalette.at(hour: 25, season: .spring) == SkyPalette.at(hour: 1, season: .spring))
        #expect(SkyPalette.at(hour: -1, season: .spring) == SkyPalette.at(hour: 23, season: .spring))
    }

    @Test
    func celestialPositionStaysWithinScreen() {
        // 太陽・月の位置は画面内に収まる0〜1の範囲で表されます。
        for tick in 0...96 {
            let hour = Double(tick) / 4
            let palette = SkyPalette.at(hour: hour)
            #expect(palette.celestialProgress >= 0)
            #expect(palette.celestialProgress <= 1)
            #expect(palette.celestialAltitude >= 0)
            #expect(palette.celestialAltitude <= 1)
        }
    }

    @Test @MainActor
    func appearanceOverridesKeepControlsAndSurfacesConsistent() {
        let settings = SettingsViewModel(defaults: makeIsolatedDefaults())
        settings.setAppearancePreference(.automatic)
        #expect(settings.paletteColorScheme(systemColorScheme: .dark) == nil)
        settings.setAppearancePreference(.system)
        #expect(settings.paletteColorScheme(systemColorScheme: .dark) == .dark)
        #expect(settings.paletteColorScheme(systemColorScheme: .light) == .light)
        settings.setAppearancePreference(.dark)
        #expect(settings.paletteColorScheme(systemColorScheme: .light) == .dark)
        settings.setAppearancePreference(.light)
        #expect(settings.paletteColorScheme(systemColorScheme: .dark) == .light)

        for scheme in [ColorScheme.light, .dark] {
            for season in Season.allCases {
                for step in 0..<96 {
                    let hour = Double(step) / 4
                    let natural = SkyPalette.at(hour: hour, season: season)
                    let palette = SkyPalette.at(hour: hour, season: season, colorScheme: scheme)
                    #expect(palette.skyTop == natural.skyTop)
                    #expect(palette.skyBottom == natural.skyBottom)
                    #expect(palette.nightness == natural.nightness)
                    let card = blend(components(of: palette.surface), over: components(of: palette.skyTop))
                    #expect(contrastRatio(components(of: palette.ink), card) >= 4.5)
                    #expect(contrastRatio(components(of: palette.ink), components(of: palette.surfaceOpaque)) >= 4.5)
                }
            }
        }
    }

    @Test
    func weatherCodeIdentifiesRainOnly() {
        // 晴れや曇りは雨として扱いません。
        #expect(WeatherCodeInterpreter.isRaining(code: 0) == false)
        #expect(WeatherCodeInterpreter.isRaining(code: 3) == false)
        #expect(WeatherCodeInterpreter.isRaining(code: 45) == false)
        // 雪とあられも対象外です。
        #expect(WeatherCodeInterpreter.isRaining(code: 71) == false)
        #expect(WeatherCodeInterpreter.isRaining(code: 85) == false)
        // 霧雨・雨・にわか雨・雷雨は雨として扱います。
        #expect(WeatherCodeInterpreter.isRaining(code: 51) == true)
        #expect(WeatherCodeInterpreter.isRaining(code: 63) == true)
        #expect(WeatherCodeInterpreter.isRaining(code: 80) == true)
        #expect(WeatherCodeInterpreter.isRaining(code: 95) == true)
    }

    @Test
    func rainAndCloudsDimTheSkyAndHideTheSun() {
        let palette = SkyPalette.at(hour: 12 + 22.0 / 60, season: .summer)
        let clear = components(of: palette.skyColor(at: 0, weather: .clear))
        let rainy = components(of: palette.skyColor(at: 0, weather: .rain(.heavy)))
        #expect(relativeLuminance(rainy) < relativeLuminance(clear))
        #expect(rainy.b - rainy.r < clear.b - clear.r)
        #expect(SkyWeather.clear.celestialVisibility == 1)
        #expect(SkyWeather.rain(.heavy).celestialVisibility == 0)
        #expect(SkyWeather.rain(.heavy).rainStrokeOpacity > SkyWeather.rain(.light).rainStrokeOpacity)
        #expect(SkyWeather(cloudCover: 1).celestialVisibility == 0)
        #expect(SkyWeather(cloudCover: 0.5).celestialVisibility > SkyWeather(cloudCover: 0.9).celestialVisibility)
        #expect(SkyWeather(precipitation: .rain(.heavy)).skyObscuration == 1)
        #expect(palette.quantizedSkyColors(steps: 8) == palette.quantizedSkyColors(steps: 8, weather: .clear))
        #expect(palette.quantizedWaterColors(steps: 8, weather: .rain(.heavy)) != palette.quantizedWaterColors(steps: 8))
    }

    @Test
    func rainIntensityFollowsPrecipitation() {
        #expect(WeatherCodeInterpreter.weather(code: 61, precipitation: 0.2).precipitation == .rain(.light))
        #expect(WeatherCodeInterpreter.weather(code: 63, precipitation: 2.0).precipitation == .rain(.moderate))
        #expect(WeatherCodeInterpreter.weather(code: 65, precipitation: 8.0).precipitation == .rain(.heavy))
        // 雷雨は降水量が少なくても強い雨として扱います。
        #expect(WeatherCodeInterpreter.weather(code: 95, precipitation: 0.1).precipitation == .rain(.heavy))
        #expect(WeatherCodeInterpreter.weather(code: 0, precipitation: 0.0) == .clear)
    }

    @Test
    func weatherCarriesCloudFogThunderAndWind() {
        // 雲量は百分率で届くので、0〜1に直します。
        let cloudy = WeatherCodeInterpreter.weather(
            code: 3, precipitation: 0, cloudCover: 90, windSpeed: 7
        )
        #expect(cloudy.precipitation == .none)
        #expect(abs(cloudy.cloudCover - 0.9) < 0.001)
        #expect(cloudy.windSpeed == 7)

        // 霧は45と48です。
        #expect(WeatherCodeInterpreter.weather(code: 45, precipitation: 0).isFoggy)
        #expect(!WeatherCodeInterpreter.weather(code: 3, precipitation: 0).isFoggy)

        // 雷雨は雷ありとして扱います。
        #expect(WeatherCodeInterpreter.weather(code: 95, precipitation: 0.1).hasThunder)

        // 雪は雨と区別します。
        let snow = WeatherCodeInterpreter.weather(code: 73, precipitation: 1.5)
        #expect(snow.isSnowing)
        #expect(!snow.isRaining)
    }

    @Test @MainActor
    func weatherRefreshesOnlyAfterTheInterval() async {
        var now = Date(timeIntervalSince1970: 0)
        let stub = StubWeatherService()
        let viewModel = WeatherViewModel(
            service: stub,
            nowProvider: { now },
            defaults: makeIsolatedDefaults(),
            startsAutomaticRefresh: false
        )

        stub.result = .success(.rain(.light))
        await viewModel.refreshIfNeeded()
        #expect(viewModel.weather == .rain(.light))

        // 取得間隔の内側では問い合わせません。
        stub.result = .success(.rain(.heavy))
        now = now.addingTimeInterval(60)
        await viewModel.refreshIfNeeded()
        #expect(viewModel.weather == .rain(.light))

        // 間隔を過ぎたら取り直します。画面を開いたままでもここに到達します。
        now = now.addingTimeInterval(15 * 60)
        await viewModel.refreshIfNeeded()
        #expect(viewModel.weather == .rain(.heavy))
    }

    @Test @MainActor
    func weatherKeepsLastValueWhenFetchFails() async {
        let stub = StubWeatherService()
        let viewModel = WeatherViewModel(
            service: stub,
            defaults: makeIsolatedDefaults(),
            startsAutomaticRefresh: false
        )

        stub.result = .success(.rain(.moderate))
        await viewModel.refresh()
        #expect(viewModel.weather == .rain(.moderate))
        #expect(viewModel.hasFailedRecently == false)

        // 取得に失敗しても、直前に取れていた空模様を保ちます。
        stub.result = .failure(WeatherServiceError.requestFailed)
        await viewModel.refresh()
        #expect(viewModel.weather == .rain(.moderate))
        #expect(viewModel.hasFailedRecently == true)
    }

    /// 10:00に観測し、15分ごとの予報を添えたOpen-Meteoの応答です。
    private func weatherResponse(code: Int = 1, forecast: String) -> Data {
        Data("""
        {"current":{"time":36000,"weather_code":\(code),"precipitation":0.0,"cloud_cover":20,"wind_speed_10m":3.0},
         "minutely_15":\(forecast)}
        """.utf8)
    }

    @Test
    func rainForecastUsesTheFirstNoticeableSlotAfterTheObservation() throws {
        // 予報の値は、その時刻までの15分間の降水量です。0.05 mmは1時間あたり0.2 mmで、傘を勧めません。
        let weather = try OpenMeteoWeatherService.weather(from: weatherResponse(forecast: """
        {"time":[36000,36900,37800,38700,39600],
         "precipitation":[2.0,0.05,null,0.3,1.0],"weather_code":[63,51,61,61,63]}
        """))
        #expect(weather.rainExpectedAt == Date(timeIntervalSince1970: 37800))
        #expect(weather.cloudCover == 0.2)

        // 雪や曇りの予報は、雨として知らせません。
        let snow = try OpenMeteoWeatherService.weather(from: weatherResponse(forecast: """
        {"time":[36000,36900],"precipitation":[0,1.0],"weather_code":[3,73]}
        """))
        #expect(snow.rainExpectedAt == nil)
    }

    @Test
    func brokenForecastDoesNotDiscardTheCurrentWeather() throws {
        for forecast in ["null", "{}", #"{"time":"broken"}"#] {
            let weather = try OpenMeteoWeatherService.weather(from: weatherResponse(code: 61, forecast: forecast))
            #expect(weather.isRaining)
            #expect(weather.rainExpectedAt == nil)
        }
    }

    @Test
    func rainNoticeAppearsOnlyWithinTheHourBeforeItStarts() {
        let onset = Date(timeIntervalSince1970: 100_000)
        var weather = SkyWeather(cloudCover: 0.1, rainExpectedAt: onset)
        #expect(!weather.expectsRain(at: onset.addingTimeInterval(-61 * 60)))
        #expect(weather.expectsRain(at: onset.addingTimeInterval(-60 * 60)))
        #expect(weather.expectsRain(at: onset))
        // 通信できないまま時間が過ぎたら、古い予報を残しません。
        #expect(!weather.expectsRain(at: onset.addingTimeInterval(15 * 60)))

        // 背景は雲だけを増やし、雨は描きません。
        let sky = weather.anticipatingRain(at: onset)
        #expect(sky.cloudCover > weather.cloudCover)
        #expect(!sky.isRaining)
        #expect(weather.anticipatingRain(at: onset.addingTimeInterval(-2 * 60 * 60)) == weather)

        weather.precipitation = .rain(.light)
        #expect(!weather.expectsRain(at: onset))
    }

    @Test
    func weatherSavedBeforeTheForecastWasAddedStillLoads() throws {
        let encoded = try JSONEncoder().encode(SkyWeather.rain(.light))
        #expect(!String(decoding: encoded, as: UTF8.self).contains("rainExpectedAt"))
        #expect(try JSONDecoder().decode(SkyWeather.self, from: encoded) == .rain(.light))
    }

    @Test @MainActor
    func weatherRestoresTheLastSuccessfulValueFromCache() async {
        let defaults = makeIsolatedDefaults()
        let firstService = StubWeatherService()
        firstService.result = .success(.snow(.moderate))
        let first = WeatherViewModel(
            service: firstService,
            defaults: defaults,
            startsAutomaticRefresh: false
        )
        await first.refresh()

        let restored = WeatherViewModel(
            service: StubWeatherService(),
            defaults: defaults,
            startsAutomaticRefresh: false
        )
        #expect(restored.weather == .snow(.moderate))
        #expect(restored.lastSuccessfulUpdate != nil)
    }

    @Test @MainActor
    func weatherRejectsCacheWithAFutureTimestamp() async {
        let defaults = makeIsolatedDefaults()
        let service = StubWeatherService()
        service.result = .success(.rain(.heavy))
        let future = Date(timeIntervalSince1970: 20_000)
        let first = WeatherViewModel(
            service: service,
            nowProvider: { future },
            defaults: defaults,
            startsAutomaticRefresh: false
        )
        await first.refresh()

        let restored = WeatherViewModel(
            service: StubWeatherService(),
            nowProvider: { Date(timeIntervalSince1970: 10_000) },
            defaults: defaults,
            startsAutomaticRefresh: false
        )
        #expect(restored.weather == .clear)
        #expect(restored.lastSuccessfulUpdate == nil)
    }

    @Test @MainActor
    func weatherFailureUsesExponentialBackoff() async {
        var now = Date(timeIntervalSince1970: 10_000)
        let stub = StubWeatherService()
        stub.result = .failure(WeatherServiceError.requestFailed)
        let viewModel = WeatherViewModel(
            service: stub,
            nowProvider: { now },
            defaults: makeIsolatedDefaults(),
            startsAutomaticRefresh: false
        )

        await viewModel.refreshIfNeeded()
        #expect(stub.callCount == 1)
        now = now.addingTimeInterval(30)
        await viewModel.refreshIfNeeded()
        #expect(stub.callCount == 1)
        now = now.addingTimeInterval(30)
        await viewModel.refreshIfNeeded()
        #expect(stub.callCount == 2)
        now = now.addingTimeInterval(60)
        await viewModel.refreshIfNeeded()
        #expect(stub.callCount == 2)
        now = now.addingTimeInterval(60)
        await viewModel.refreshIfNeeded()
        #expect(stub.callCount == 3)
    }

    @Test @MainActor
    func appearancePreferencePersists() {
        let defaults = makeIsolatedDefaults()
        let first = SettingsViewModel(
            defaults: defaults,
            liveActivityAvailability: { false }
        )
        first.setAppearancePreference(.dark)

        let restored = SettingsViewModel(
            defaults: defaults,
            liveActivityAvailability: { false }
        )
        #expect(restored.appearancePreference == .dark)
        #expect(restored.preferredColorScheme(for: SkyPalette.at(hour: 12)) == .dark)
    }

    @Test @MainActor
    func homeSearchPreferencesRestoreAcrossLaunches() {
        let defaults = makeIsolatedDefaults()
        let now = makeTestDate(hour: 8)
        let futureSearchTime = makeTestDate(hour: 12)
        let first = HomeViewModel(nowProvider: { now }, defaults: defaults)
        first.serviceDay = .otherWeekday
        first.searchType = .arrival
        first.searchTime = futureSearchTime
        first.persistSearchPreferences()

        let restored = HomeViewModel(nowProvider: { now }, defaults: defaults)
        #expect(restored.serviceDay == .otherWeekday)
        #expect(restored.searchType == .arrival)
        #expect(restored.searchTime == futureSearchTime)
    }

    @Test
    func celestialBodyRisesAtDawnAndPeaksAtNoon() {
        // 日の出直後は地平線近く、正午前後で最も高くなります。
        // 日の出の時刻は季節で変わるので、季節ごとの日の出で確かめます。
        for season in Season.allCases {
            let daylight = SkyPalette.daylight(for: season)
            let dawn = SkyPalette.at(hour: daylight.sunrise, season: season)
            let noon = SkyPalette.at(hour: daylight.solarNoon, season: season)
            #expect(dawn.celestialAltitude < 0.1)
            #expect(noon.celestialAltitude > 0.9)
        }
    }

    @Test
    func celestialOrbitSharesTheSeasonalDaylightWithTheSky() {
        // 空の色と太陽の軌道は同じ日の出・日の入りを使います。
        // どの季節でも、日の入りの瞬間の空は同じ暗さで、太陽はちょうど地平線にあります。
        let sunsetNightness = SkyPalette.at(
            hour: SkyPalette.daylight(for: .spring).sunset,
            season: .spring
        ).nightness
        for season in Season.allCases {
            let daylight = SkyPalette.daylight(for: season)
            let sunset = SkyPalette.at(hour: daylight.sunset, season: season)
            #expect(abs(sunset.nightness - sunsetNightness) < 0.000_001)
            #expect(sunset.celestialAltitude < 0.000_001)
            #expect(sunset.daylight == daylight)
        }

        // 冬は日が短く、夏は長くなります。
        #expect(SkyPalette.daylight(for: .winter).sunset < SkyPalette.daylight(for: .spring).sunset)
        #expect(SkyPalette.daylight(for: .summer).sunset > SkyPalette.daylight(for: .spring).sunset)
        #expect(SkyPalette.daylight(for: .summer).sunrise < SkyPalette.daylight(for: .winter).sunrise)

        // 冬の17時45分は日が沈んで暮れており、太陽は描かれません。
        let winterEvening = SkyPalette.at(hour: 17.75, season: .winter)
        #expect(!winterEvening.isSunUp)
        #expect(winterEvening.nightness > 0.5)
        // 夏の18時45分は空がまだ明るく、太陽も沈みきっていません。
        let summerEvening = SkyPalette.at(hour: 18.75, season: .summer)
        #expect(summerEvening.isSunUp)
        #expect(summerEvening.isNight == false)
    }

    @Test
    func daylightFollowsTheDateAtMakuhari() {
        // 国立天文台の暦（千葉）の日の出・日の入りと、4分以内で一致することを確かめます。
        let references: [(dayOfYear: Int, sunrise: Double, sunset: Double)] = [
            // 夏至（6月21日）: 4時25分、19時0分
            (172, 4 + 25.0 / 60, 19),
            // 冬至（12月22日）: 6時45分、16時30分
            (356, 6 + 45.0 / 60, 16 + 30.0 / 60),
            // 春分（3月20日）: 5時43分、17時52分
            (79, 5 + 43.0 / 60, 17 + 52.0 / 60)
        ]
        for reference in references {
            let daylight = SeasonalDay(dayOfYear: reference.dayOfYear).daylight
            #expect(abs(daylight.sunrise - reference.sunrise) * 60 <= 4, "\(reference.dayOfYear)日目の日の出")
            #expect(abs(daylight.sunset - reference.sunset) * 60 <= 4, "\(reference.dayOfYear)日目の日の入り")
        }

        // 海浜幕張は日本標準時の基準より東にあるため、南中は一年を通して正午より前です。
        for dayOfYear in stride(from: 1, through: 365, by: 7) {
            let solarNoon = SeasonalDay(dayOfYear: dayOfYear).daylight.solarNoon
            #expect(solarNoon > 11 + 20.0 / 60)
            #expect(solarNoon < 12)
        }
    }

    @Test
    func skyFollowsTheSunriseAndSunsetOfTheDay() {
        let summer = SeasonalDay(dayOfYear: 172)
        let winter = SeasonalDay(dayOfYear: 356)

        // 日の出の空は、季節にかかわらず同じ明るさです。
        let summerSunrise = SkyPalette.at(hour: summer.daylight.sunrise, day: summer)
        let winterSunrise = SkyPalette.at(hour: winter.daylight.sunrise, day: winter)
        #expect(abs(summerSunrise.nightness - winterSunrise.nightness) < 0.000_001)

        // 冬至の16時45分は日が沈み、空は暮れています（日の入りは16時30分ごろ）。
        let winterDusk = SkyPalette.at(hour: 16.75, day: winter)
        #expect(!winterDusk.isSunUp)
        #expect(winterDusk.nightness > SkyPalette.at(hour: 16.75, day: summer).nightness + 0.4)
        // 夏至の4時30分はもう日が出ており、空も明るくなっています（日の出は4時25分ごろ）。
        let summerDawn = SkyPalette.at(hour: 4.5, day: summer)
        #expect(summerDawn.isSunUp)
        #expect(summerDawn.nightness < SkyPalette.at(hour: 4.5, day: winter).nightness - 0.4)

        // 南中のころは、どの日も完全な昼の空です。
        for day in [summer, winter] {
            #expect(SkyPalette.at(hour: day.daylight.solarNoon, day: day).nightness == 0)
        }
    }

    @Test
    func seasonalDayKnowsItsMonthInLeapYears() {
        #expect(SeasonalDay(dayOfYear: 59).month == 2)
        // 平年の60日目は3月1日、うるう年の60日目は2月29日です。
        #expect(SeasonalDay(dayOfYear: 60).month == 3)
        #expect(SeasonalDay(dayOfYear: 60, daysInYear: 366).month == 2)
        #expect(SeasonalDay(dayOfYear: 61, daysInYear: 366).month == 3)
        #expect(SeasonalDay(dayOfYear: 365).month == 12)
        #expect(SeasonalDay(dayOfYear: 366, daysInYear: 366).month == 12)

        // 日付からは、日本時間の暦で年内の何日目かを数えます。2026年8月12日は224日目です。
        let date = makeTestDate(hour: 12)
        #expect(SeasonalDay(date: date, calendar: AppCalendar.japan).dayOfYear == 224)

        // 季節を代表する日は、その季節に含まれます。
        for season in Season.allCases {
            #expect(SeasonalDay(season: season).season == season)
        }
    }

    @Test
    func routeIsResolvedFromOriginAndDestination() {
        #expect(
            HomeViewModel.Route.route(from: .station, to: .mansion)
                == .stationToMansion
        )
        #expect(
            HomeViewModel.Route.route(from: .mansion, to: .yokado)
                == .mansionToYokado
        )
        #expect(
            HomeViewModel.Route.route(from: .yokado, to: .station)
                == nil
        )
    }

    @Test
    func routeAndSearchLabelsExplainTheirMeaning() {
        #expect(HomeViewModel.Route.stationToMansion.guidance.contains("ヨーカドー前"))
        #expect(HomeViewModel.SearchType.departure.timeTitle.contains("以降"))
        #expect(HomeViewModel.SearchType.arrival.timeTitle.contains("まで"))
    }

    @Test @MainActor
    func yokadoIsRemovedAfterItsLastBusForTheCurrentOrigin() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        var currentDate = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 12, hour: 16, minute: 29)
        )!
        let viewModel = HomeViewModel(
            nowProvider: { currentDate },
            defaults: makeIsolatedDefaults()
        )

        // 初期経路は時間帯によって変わるため、確かめたい出発地を明示します。
        viewModel.selectOrigin(.mansion)
        #expect(viewModel.availableDestinations.contains(.yokado))
        viewModel.selectDestination(.yokado)
        #expect(viewModel.selectedRoute == .mansionToYokado)

        currentDate = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 12, hour: 16, minute: 30)
        )!
        viewModel.refreshRouteAvailability(at: currentDate)

        #expect(!viewModel.availableDestinations.contains(.yokado))
        #expect(viewModel.selectedRoute == .mansionToStation)
        #expect(viewModel.routeAvailabilityMessage?.contains("候補から外しました") == true)
    }

    @Test @MainActor
    func currentLocationDoesNotSelectYokadoAfterTheLastDeparture() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let beforeLastBus = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 12, hour: 16, minute: 45)
        )!
        let afterLastBus = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 12, hour: 16, minute: 47)
        )!
        let yokadoLocation = CLLocation(latitude: 35.6569440, longitude: 140.0510100)

        let beforeViewModel = HomeViewModel(nowProvider: { beforeLastBus })
        beforeViewModel.updateOriginForCurrentLocation(yokadoLocation, at: beforeLastBus)
        #expect(beforeViewModel.selectedOrigin == .yokado)
        #expect(beforeViewModel.selectedRoute == .yokadoToMansion)

        let afterViewModel = HomeViewModel(nowProvider: { afterLastBus })
        afterViewModel.updateOriginForCurrentLocation(yokadoLocation, at: afterLastBus)
        #expect(afterViewModel.selectedOrigin != .yokado)
        #expect(!afterViewModel.availableOrigins.contains(.yokado))
        #expect(afterViewModel.routeAvailabilityMessage?.contains("終了") == true)

        let nextServiceDay = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 13, hour: 4, minute: 0)
        )!
        afterViewModel.refreshRouteAvailability(at: nextServiceDay)
        #expect(afterViewModel.availableOrigins.contains(.yokado))
        #expect(afterViewModel.routeAvailabilityMessage == nil)
    }

    @Test @MainActor
    func currentLocationSelectsTheNextAvailableRouteAfterYokadoServiceEnds() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let afterYokadoService = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 12, hour: 16, minute: 47)
        )!
        let stationLocation = CLLocation(latitude: 35.6485608, longitude: 140.0416924)
        let viewModel = HomeViewModel(nowProvider: { afterYokadoService })

        viewModel.updateOriginForCurrentLocation(stationLocation, at: afterYokadoService)

        #expect(viewModel.selectedOrigin == .station)
        #expect(viewModel.selectedDestination == .mansion)
        #expect(viewModel.selectedRoute == .stationToMansion)
        #expect(!viewModel.availableDestinations.contains(.yokado))
    }

    @Test @MainActor
    func appActivationRefreshesPastSearchTimeAndResults() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        var currentDate = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 12, hour: 8)
        )!
        let viewModel = HomeViewModel(nowProvider: { currentDate })
        viewModel.searchTime = currentDate
        viewModel.performSearch()
        let morningDepartures = viewModel.searchResults.map(\.departure)

        currentDate = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 12, hour: 18)
        )!
        viewModel.refreshForAppActivation()

        #expect(viewModel.searchTime == currentDate)
        #expect(viewModel.searchCriteriaDescription.contains("18:00以降に出発"))
        #expect(viewModel.searchResults.map(\.departure) != morningDepartures)

        let futureSearchTime = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 12, hour: 20)
        )!
        viewModel.searchTime = futureSearchTime
        viewModel.refreshForAppActivation()

        #expect(viewModel.searchTime == futureSearchTime)
    }

    @Test @MainActor
    func timerAdvancesDeparturesWithoutAppActivation() {
        var currentDate = makeTestDate(hour: 8)
        let viewModel = HomeViewModel(
            nowProvider: { currentDate }, defaults: makeIsolatedDefaults()
        )
        viewModel.setAutomaticUpdatesActive(false)
        let first = viewModel.searchResults.first!
        let departure = BusNotificationTimeCalculator.departureDateForCurrentServiceDay(
            for: first.departure, from: currentDate, calendar: AppCalendar.japan
        )!
        currentDate = departure.addingTimeInterval(61)
        viewModel.refreshForTimerTick()

        #expect(viewModel.searchResults.first?.id != first.id)
        #expect(viewModel.searchResults.count == 4)
        #expect(viewModel.searchResults.allSatisfy {
            (BusNotificationTimeCalculator.departureDateForCurrentServiceDay(
                for: $0.departure, from: currentDate, calendar: AppCalendar.japan
            ) ?? .distantPast) > currentDate
        })
        #expect(viewModel.remainingMinutes[first.id] == nil)
    }

    @Test @MainActor
    func timerPreservesFutureAndOtherWeekdaySearches() {
        var currentDate = makeTestDate(hour: 8)
        let viewModel = HomeViewModel(
            nowProvider: { currentDate }, defaults: makeIsolatedDefaults()
        )
        viewModel.setAutomaticUpdatesActive(false)
        viewModel.searchTime = makeTestDate(hour: 18)
        viewModel.performSearch()
        let futureResults = viewModel.searchResults.map(\.id)
        currentDate = currentDate.addingTimeInterval(120)
        viewModel.refreshForTimerTick()
        #expect(viewModel.searchResults.map(\.id) == futureResults)
        #expect(viewModel.searchTime == makeTestDate(hour: 18))

        viewModel.serviceDay = .otherWeekday
        viewModel.searchTime = makeTestDate(hour: 7)
        viewModel.performSearch()
        let weekdayResults = viewModel.searchResults.map(\.id)
        currentDate = makeTestDate(hour: 10)
        viewModel.refreshForTimerTick()
        #expect(viewModel.searchResults.map(\.id) == weekdayResults)
        #expect(viewModel.remainingMinutes.isEmpty)
    }

    @Test @MainActor
    func departureSearchExcludesTheBusAtItsDepartureInstant() {
        var currentDate = makeTestDate(hour: 7, minute: 59)
        let viewModel = HomeViewModel(
            nowProvider: { currentDate }, defaults: makeIsolatedDefaults()
        )
        viewModel.setAutomaticUpdatesActive(false)
        let bus = viewModel.searchResults.first!
        let departure = BusNotificationTimeCalculator.departureDateForCurrentServiceDay(
            for: bus.departure, from: currentDate, calendar: AppCalendar.japan
        )!
        currentDate = departure.addingTimeInterval(-1)
        viewModel.searchTime = currentDate
        viewModel.performSearch()
        #expect(viewModel.searchResults.first?.id == bus.id)

        for seconds in [0.0, 30.0] {
            currentDate = departure.addingTimeInterval(seconds)
            viewModel.searchTime = currentDate
            viewModel.performSearch()
            #expect(!viewModel.searchResults.contains { $0.id == bus.id })
            #expect(viewModel.searchResults.allSatisfy {
                (BusNotificationTimeCalculator.departureDateForCurrentServiceDay(
                    for: $0.departure, from: currentDate, calendar: AppCalendar.japan
                ) ?? .distantPast) > currentDate
            })
        }
    }

    @Test @MainActor
    func otherWeekdaySearchKeepsTheBusAtTheSpecifiedMinute() {
        let currentDate = makeTestDate(hour: 8)
        let viewModel = HomeViewModel(
            nowProvider: { currentDate }, defaults: makeIsolatedDefaults()
        )
        viewModel.setAutomaticUpdatesActive(false)
        viewModel.serviceDay = .otherWeekday
        viewModel.searchTime = currentDate
        viewModel.performSearch()
        #expect(viewModel.searchResults.first?.departure == "8:00")
    }


    @Test @MainActor
    func departureBannerUsesTheEffectiveReferenceAndExplainsAdjustment() {
        let current = makeTestDate(hour: 9)
        let viewModel = HomeViewModel(nowProvider: { current }, defaults: makeIsolatedDefaults())
        viewModel.setAutomaticUpdatesActive(false)
        viewModel.selectOrigin(.mansion)
        viewModel.searchTime = makeTestDate(hour: 7)
        viewModel.performSearch()
        #expect(viewModel.searchTime == makeTestDate(hour: 7))
        #expect(viewModel.searchCriteriaDescription.contains("9:00以降に出発"))
        #expect(viewModel.searchCriteriaDescription.contains(L10n.Search.adjustedToCurrentTime))
        #expect(viewModel.searchResults.allSatisfy {
            (BusNotificationTimeCalculator.departureDateForCurrentServiceDay(
                for: $0.departure, from: current, calendar: AppCalendar.japan
            ) ?? .distantPast) >= current
        })

        viewModel.searchTime = makeTestDate(hour: 18)
        viewModel.performSearch()
        #expect(viewModel.searchCriteriaDescription.contains("18:00以降に出発"))
        #expect(!viewModel.searchCriteriaDescription.contains(L10n.Search.adjustedToCurrentTime))

        viewModel.serviceDay = .otherWeekday
        viewModel.searchTime = makeTestDate(hour: 7)
        viewModel.performSearch()
        #expect(viewModel.searchCriteriaDescription.contains("7:00以降に出発"))
        #expect(!viewModel.searchCriteriaDescription.contains(L10n.Search.adjustedToCurrentTime))
    }

    @Test @MainActor
    func arrivalBannerRetainsTheRequestedDeadline() {
        let viewModel = HomeViewModel(
            nowProvider: { makeTestDate(hour: 9) }, defaults: makeIsolatedDefaults()
        )
        viewModel.setAutomaticUpdatesActive(false)
        viewModel.searchType = .arrival
        viewModel.searchTime = makeTestDate(hour: 7)
        viewModel.performSearch()
        #expect(viewModel.searchCriteriaDescription.contains("7:00までに到着"))
        #expect(!viewModel.searchCriteriaDescription.contains(L10n.Search.adjustedToCurrentTime))
    }


    @Test @MainActor
    func switchingToArrivalStartsWithAFutureDeadlineAndBoardableBuses() {
        let current = makeTestDate(hour: 9)
        let viewModel = HomeViewModel(nowProvider: { current }, defaults: makeIsolatedDefaults())
        viewModel.setAutomaticUpdatesActive(false)
        viewModel.selectOrigin(.mansion)
        viewModel.searchType = .arrival
        viewModel.performSearch()
        #expect(viewModel.searchTime >= current.addingTimeInterval(30 * 60))
        #expect(!viewModel.searchResults.isEmpty)
        #expect(viewModel.searchResults.allSatisfy {
            (BusNotificationTimeCalculator.departureDateForCurrentServiceDay(
                for: $0.departure, from: current, calendar: AppCalendar.japan
            ) ?? .distantPast) > current
        })

        viewModel.searchTime = makeTestDate(hour: 7)
        viewModel.performSearch()
        #expect(viewModel.searchResults.isEmpty)
        #expect(viewModel.searchCriteriaDescription.contains("7:00までに到着"))

        viewModel.serviceDay = .otherWeekday
        viewModel.performSearch()
        #expect(!viewModel.searchResults.isEmpty)
    }

    @Test @MainActor
    func restoredArrivalModeUsesAFutureDefaultAndKeepsExplicitFutureDeadline() {
        let current = makeTestDate(hour: 9)
        let defaults = makeIsolatedDefaults()
        defaults.set(HomeViewModel.SearchType.arrival.rawValue, forKey: "home.searchType")
        defaults.set(makeTestDate(hour: 7), forKey: "home.searchTime")
        let viewModel = HomeViewModel(nowProvider: { current }, defaults: defaults)
        viewModel.setAutomaticUpdatesActive(false)
        #expect(viewModel.searchTime >= current.addingTimeInterval(30 * 60))
        #expect(!viewModel.searchResults.isEmpty)

        defaults.set(makeTestDate(hour: 18), forKey: "home.searchTime")
        let future = HomeViewModel(nowProvider: { current }, defaults: defaults)
        future.setAutomaticUpdatesActive(false)
        #expect(future.searchTime == makeTestDate(hour: 18))
    }


    @Test @MainActor
    func locationRouteChangesExplainWhyTheResultsChanged() {
        let current = makeTestDate(hour: 8)
        let viewModel = HomeViewModel(nowProvider: { current }, defaults: makeIsolatedDefaults())
        viewModel.setAutomaticUpdatesActive(false)
        #expect(viewModel.locationAdjustmentMessage == nil)
        let station = CLLocation(latitude: 35.6485608, longitude: 140.0416924)
        viewModel.updateOriginForCurrentLocation(station, at: current)
        #expect(viewModel.selectedOrigin == .station)
        #expect(viewModel.routeDecision == .automatic)
        #expect(viewModel.locationAdjustmentMessage == L10n.Route.adjustedForLocation(
            viewModel.selectedOrigin.rawValue, viewModel.selectedDestination.rawValue
        ))
        #expect(viewModel.routeDecisionDescription.contains("現在地に合わせました"))

        viewModel.selectRouteFromWidget(.mansionToStation)
        #expect(viewModel.locationAdjustmentMessage == nil)
        viewModel.updateOriginForCurrentLocation(station, at: current)
        #expect(viewModel.selectedRoute == .mansionToStation)
        #expect(viewModel.locationAdjustmentMessage == nil)
    }

    @Test @MainActor
    func anUnchangedLocationRouteDoesNotClaimAChange() {
        let current = makeTestDate(hour: 8)
        let viewModel = HomeViewModel(nowProvider: { current }, defaults: makeIsolatedDefaults())
        viewModel.setAutomaticUpdatesActive(false)
        let mansion = CLLocation(latitude: 35.6589411, longitude: 140.0357708)
        viewModel.updateOriginForCurrentLocation(mansion, at: current)
        #expect(viewModel.selectedRoute == .mansionToStation)
        #expect(viewModel.locationAdjustmentMessage == nil)
        #expect(viewModel.routeDecisionDescription == L10n.Route.decisionAutomatic)
    }


    @Test @MainActor
    func departureSearchKeepsFourCandidates() {
        let viewModel = HomeViewModel(
            nowProvider: { makeTestDate(hour: 8) }, defaults: makeIsolatedDefaults()
        )
        viewModel.setAutomaticUpdatesActive(false)
        #expect(viewModel.searchResults.count == 4)
        #expect(Set(viewModel.searchResults.map(\.id)).count == 4)
    }

    // MARK: - 時間帯からの初期経路

    @Test @MainActor
    func morningStartsWithARouteLeavingHome() {
        let viewModel = HomeViewModel(
            nowProvider: { makeTestDate(hour: 8) },
            defaults: makeIsolatedDefaults()
        )

        #expect(viewModel.selectedOrigin == .mansion)
        #expect(viewModel.routeDecision == .timeOfDay)
    }

    @Test @MainActor
    func afternoonStartsWithARouteHeadingHome() {
        let viewModel = HomeViewModel(
            nowProvider: { makeTestDate(hour: 16) },
            defaults: makeIsolatedDefaults()
        )

        #expect(viewModel.selectedDestination == .mansion)
        #expect(viewModel.routeDecision == .timeOfDay)
    }

    @Test @MainActor
    func theChosenDestinationIsRememberedButTheDirectionFollowsTheClock() {
        let defaults = makeIsolatedDefaults()

        let morning = HomeViewModel(
            nowProvider: { makeTestDate(hour: 8) },
            defaults: defaults
        )
        morning.selectDestination(.yokado)
        #expect(morning.selectedRoute == .mansionToYokado)

        // 同じ保存領域で開き直すと、行き先の好みだけが引き継がれ、
        // 向きは時間帯に合わせて逆になります。
        let afternoon = HomeViewModel(
            nowProvider: { makeTestDate(hour: 16) },
            defaults: defaults
        )
        #expect(afternoon.selectedOrigin == .yokado)
        #expect(afternoon.selectedDestination == .mansion)
    }

    @Test @MainActor
    func aManuallyChosenRouteIsNotOverwrittenByLocation() {
        let referenceDate = makeTestDate(hour: 8)
        let viewModel = HomeViewModel(
            nowProvider: { referenceDate },
            defaults: makeIsolatedDefaults()
        )

        viewModel.selectDestination(.yokado)
        let chosenRoute = viewModel.selectedRoute
        #expect(viewModel.routeDecision == .manual)

        // 自分で選んだあとは、現在地が届いても書き換えません。
        let stationLocation = CLLocation(latitude: 35.6485608, longitude: 140.0416924)
        viewModel.updateOriginForCurrentLocation(stationLocation, at: referenceDate)

        #expect(viewModel.selectedRoute == chosenRoute)
        #expect(viewModel.routeDecision == .manual)
    }

    @Test @MainActor
    func askingForTheCurrentLocationClearsTheManualChoice() {
        let referenceDate = makeTestDate(hour: 8)
        // 本物に頼むと許可画面が開いたまま残り、続けて動くUIテストの妨げになります。
        let locationService = MockHomeLocationService(authorizationStatus: .notDetermined)
        let viewModel = HomeViewModel(
            nowProvider: { referenceDate },
            defaults: makeIsolatedDefaults(),
            locationService: locationService
        )

        viewModel.selectDestination(.yokado)
        viewModel.useCurrentLocationForRoute()
        #expect(locationService.authorizationRequestCount == 1)

        // 手動指定が解除され、現在地の反映を受け付ける状態に戻ることを確かめます。
        let stationLocation = CLLocation(latitude: 35.6485608, longitude: 140.0416924)
        viewModel.updateOriginForCurrentLocation(stationLocation, at: referenceDate)

        #expect(viewModel.selectedOrigin == .station)
        #expect(viewModel.routeDecision == .automatic)
    }

    @Test @MainActor
    func arrivalSearchListsTheEarlierServiceSecond() {
        let viewModel = HomeViewModel(
            nowProvider: { makeTestDate(hour: 8) },
            defaults: makeIsolatedDefaults()
        )
        viewModel.selectOrigin(.mansion)
        viewModel.searchType = .arrival
        viewModel.searchTime = makeTestDate(hour: 9)
        viewModel.performSearch()

        // 到着時間で探すと「間に合う中で最も遅い便」から並ぶため、
        // 2件目は1件目より前に出る便になります。
        #expect(viewModel.searchResults.count == 4)
        #expect(viewModel.searchResults[0].departure == "8:40")
        #expect(viewModel.searchResults[1].departure == "8:30")
        // 見出しもそれに合わせて変わります。
        #expect(viewModel.followingSectionTitle == "ひとつ前の便")

        viewModel.searchType = .departure
        #expect(viewModel.followingSectionTitle == "このあとの便")
    }

    @Test @MainActor
    func searchCalculatesRemainingMinutesWithoutWaitingForTimer() {
        let viewModel = HomeViewModel(
            nowProvider: { makeTestDate(hour: 8) },
            defaults: makeIsolatedDefaults()
        )
        viewModel.performSearch()

        // 経路や検索方法を変えると別の便が並びます。
        // 定期更新を待たずに、新しい便の残り時間が入っていることを確かめます。
        viewModel.selectOrigin(.mansion)
        viewModel.performSearch()
        #expect(!viewModel.searchResults.isEmpty)
        for bus in viewModel.searchResults {
            #expect(viewModel.remainingMinutes[bus.id] != nil, "\(bus.departure)発の残り時間がありません")
        }

        viewModel.searchType = .arrival
        viewModel.searchTime = makeTestDate(hour: 9)
        viewModel.performSearch()
        #expect(!viewModel.searchResults.isEmpty)
        for bus in viewModel.searchResults {
            #expect(viewModel.remainingMinutes[bus.id] != nil, "\(bus.departure)発の残り時間がありません")
        }
    }

    // MARK: - 深夜の検索

    @Test @MainActor
    func lateNightShowsTheMorningServiceInsteadOfNothing() {
        // 運行日は午前4時区切りのため、深夜2時は前日の運行日に属します。
        // その運行日の便は終わっていますが、同じ朝の始発を案内します。
        let lateNight = makeTestDate(hour: 2)
        let viewModel = HomeViewModel(
            nowProvider: { lateNight },
            defaults: makeIsolatedDefaults()
        )
        viewModel.searchTime = lateNight
        viewModel.performSearch()

        #expect(!viewModel.searchResults.isEmpty)
        #expect(viewModel.showsNextServiceDay)
        #expect(viewModel.searchResults.first?.departure == "6:03")
    }

    @Test @MainActor
    func daytimeSearchDoesNotWrapToTheNextServiceDay() {
        let morning = makeTestDate(hour: 8)
        let viewModel = HomeViewModel(
            nowProvider: { morning },
            defaults: makeIsolatedDefaults()
        )
        viewModel.searchTime = morning
        viewModel.performSearch()

        #expect(!viewModel.showsNextServiceDay)
        #expect(!viewModel.searchResults.isEmpty)
    }

    @Test @MainActor
    func earlyMorningAfterASuspendedDayShowsTodaysFirstService() {
        // 2026年8月17日は月曜です。その0時台は日曜の運行日に属し、日曜は運休なので
        // 0時台の便は走りません。月曜の始発を案内する必要があります。
        let mondayMidnight = makeTestDate(day: 17, hour: 0, minute: 3)
        let viewModel = HomeViewModel(
            nowProvider: { mondayMidnight },
            defaults: makeIsolatedDefaults()
        )
        viewModel.searchTime = mondayMidnight
        viewModel.performSearch()

        #expect(!viewModel.isServiceSuspended)
        #expect(viewModel.showsNextServiceDay)
        #expect(viewModel.searchResults.first?.departure == "6:03")
        let mondayMorning = AppCalendar.japan.date(from: DateComponents(year: 2026, month: 8, day: 17, hour: 6, minute: 3))
        #expect(viewModel.resolvedDepartureDate(for: viewModel.searchResults[0]) == mondayMorning)
        #expect(viewModel.departureDateForCountdown(of: viewModel.searchResults[0], from: mondayMidnight) == mondayMorning)
        #expect(viewModel.remainingMinutes[viewModel.searchResults[0].id] == 6 * 60)
    }

    @Test @MainActor
    func lateNightAndBoundaryServiceDayUnifiesListAndCountdownDepartureDates() async throws {
        let calendar = AppCalendar.japan

        // 1) 0:00-3:59 with shouldSkipToTodaysService == true and a late-night trip only on Monday's service day:
        //    Monday 00:02 (Sunday service day is suspended; Monday service day starts at 04:00, so Monday's 00:10 trip is Tuesday 00:10).
        let mondayMidnight = calendar.date(from: DateComponents(year: 2026, month: 8, day: 17, hour: 0, minute: 2))!
        final class LateNightAPIProtocol: URLProtocol, @unchecked Sendable {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func stopLoading() {}
            override func startLoading() {
                let path = request.url!.path
                let payload: [String: Any]
                if path.hasSuffix("/routes") {
                    payload = [
                        "schema_version": 1,
                        "routes": BusRoute.allCases.map { ["id": $0.timetableID, "version": 1] }
                    ]
                } else {
                    let routeId = path.components(separatedBy: "/").last!
                    let endpoints = routeId.split(separator: "-").map(String.init)
                    let originStop = BusStop.allCases.first { $0.identifier == endpoints[0] }!
                    let destStop = BusStop.allCases.first { $0.identifier == endpoints[1] }!
                    payload = [
                        "schema_version": 1,
                        "route_id": routeId,
                        "version": 1,
                        "updated_at": "2026-08-17T00:00:00Z",
                        "schedules": [
                            ["id": "\(routeId)-weekday", "route_id": routeId, "kind": "weekday", "is_suspended": false, "priority": 0],
                            ["id": "\(routeId)-weekend", "route_id": routeId, "kind": "weekend", "is_suspended": true, "priority": 0],
                            ["id": "\(routeId)-holiday", "route_id": routeId, "kind": "holiday", "is_suspended": true, "priority": 0]
                        ],
                        "buses": [
                            [
                                "id": "\(routeId)-late",
                                "route_id": routeId,
                                "schedule_id": "\(routeId)-weekday",
                                "stops": [
                                    ["stop_id": originStop.identifier, "name": originStop.rawValue, "time": "0:10"],
                                    ["stop_id": destStop.identifier, "name": destStop.rawValue, "time": "0:18"]
                                ]
                            ]
                        ]
                    ]
                }
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["ETag": "\"v1\""])!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: payload))
                client?.urlProtocolDidFinishLoading(self)
            }
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LateNightAPIProtocol.self]
        let repo = TimetableRepository(
            baseURL: URL(string: "https://latenight.test/api/v1")!,
            session: URLSession(configuration: config),
            nowProvider: { mondayMidnight }
        )
        let remoteVM = HomeViewModel(
            nowProvider: { mondayMidnight },
            defaults: makeIsolatedDefaults(),
            timetableRepository: repo
        )
        remoteVM.setAutomaticUpdatesActive(false)
        await remoteVM.refreshTimetables(force: true)

        let mondayServiceStart = calendar.date(from: DateComponents(year: 2026, month: 8, day: 17, hour: 4, minute: 0))!
        let tuesdayLateDeparture = calendar.date(from: DateComponents(year: 2026, month: 8, day: 18, hour: 0, minute: 10))!
        #expect(remoteVM.timetableServiceDate == mondayServiceStart)
        let remoteLateBus = try #require(remoteVM.searchResults.first)
        #expect(remoteLateBus.scheduledServiceDate == mondayServiceStart)
        #expect(remoteVM.resolvedDepartureDate(for: remoteLateBus) == tuesdayLateDeparture)
        #expect(remoteVM.departureDateForCountdown(of: remoteLateBus, from: mondayMidnight) == tuesdayLateDeparture)
        #expect(remoteVM.remainingMinutes[remoteLateBus.id] == 24 * 60 + 8)

        // 2) 00:01 on Saturday (still Friday service day): 0:04 bus is today's calendar day (Saturday 00:04), 3 minutes away.
        let saturdayJustAfterMidnight = calendar.date(from: DateComponents(year: 2026, month: 8, day: 15, hour: 0, minute: 1))!
        let activeLateVM = HomeViewModel(
            nowProvider: { saturdayJustAfterMidnight },
            defaults: makeIsolatedDefaults()
        )
        activeLateVM.setAutomaticUpdatesActive(false)
        activeLateVM.selectOrigin(.mansion)
        activeLateVM.searchTime = saturdayJustAfterMidnight
        activeLateVM.performSearch()
        let fridayServiceStart = calendar.date(from: DateComponents(year: 2026, month: 8, day: 14, hour: 4, minute: 0))!
        let saturday004 = calendar.date(from: DateComponents(year: 2026, month: 8, day: 15, hour: 0, minute: 4))!
        let activeBus = try #require(activeLateVM.searchResults.first)
        #expect(activeBus.departure == "0:04")
        #expect(activeBus.scheduledServiceDate == fridayServiceStart)
        #expect(activeLateVM.resolvedDepartureDate(for: activeBus) == saturday004)
        #expect(activeLateVM.departureDateForCountdown(of: activeBus, from: saturdayJustAfterMidnight) == saturday004)
        #expect(activeLateVM.remainingMinutes[activeBus.id] == 3)

        // 3) 03:59 vs 04:00 boundary on a weekday: both resolve to today's 6:03 first bus with identical departureDate in list & countdown.
        let beforeBoundary = calendar.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 3, minute: 59))!
        let atBoundary = calendar.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 4, minute: 0))!
        let wednesdayFirstBus = calendar.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 6, minute: 3))!

        let beforeVM = HomeViewModel(nowProvider: { beforeBoundary }, defaults: makeIsolatedDefaults())
        beforeVM.setAutomaticUpdatesActive(false)
        beforeVM.selectOrigin(.mansion)
        beforeVM.searchTime = beforeBoundary
        beforeVM.performSearch()
        let wrappedBus = try #require(beforeVM.searchResults.first)
        #expect(beforeVM.showsNextServiceDay)
        #expect(beforeVM.resolvedDepartureDate(for: wrappedBus) == wednesdayFirstBus)
        #expect(beforeVM.departureDateForCountdown(of: wrappedBus, from: beforeBoundary) == wednesdayFirstBus)
        #expect(beforeVM.remainingMinutes[wrappedBus.id] == 124)

        let boundaryVM = HomeViewModel(nowProvider: { atBoundary }, defaults: makeIsolatedDefaults())
        boundaryVM.setAutomaticUpdatesActive(false)
        boundaryVM.selectOrigin(.mansion)
        boundaryVM.searchTime = atBoundary
        boundaryVM.performSearch()
        let sameDayBus = try #require(boundaryVM.searchResults.first)
        #expect(!boundaryVM.showsNextServiceDay)
        #expect(boundaryVM.resolvedDepartureDate(for: sameDayBus) == wednesdayFirstBus)
        #expect(boundaryVM.departureDateForCountdown(of: sameDayBus, from: atBoundary) == wednesdayFirstBus)
        #expect(boundaryVM.remainingMinutes[sameDayBus.id] == 123)
    }

    @Test @MainActor
    func earlyMorningOfAServiceDayKeepsTheLateNightBuses() {
        // 2026年8月15日は土曜です。その0時台はまだ金曜の運行日なので、
        // コロンブスシティ0時04分発の深夜便は走ります。運休扱いにしてはいけません。
        let justBeforeTheLastBus = makeTestDate(day: 15, hour: 0, minute: 1)
        let viewModel = HomeViewModel(
            nowProvider: { justBeforeTheLastBus },
            defaults: makeIsolatedDefaults()
        )
        viewModel.selectOrigin(.mansion)
        viewModel.searchTime = justBeforeTheLastBus
        viewModel.performSearch()

        #expect(!viewModel.isServiceSuspended)
        // まだこの運行日に便が残っているので、次の運行日へは送りません。
        #expect(!viewModel.showsNextServiceDay)
        #expect(viewModel.searchResults.first?.departure == "0:04")
    }

    @Test @MainActor
    func afterTheLastLateNightBusPointsAtTheNextServiceDay() {
        // 深夜便も終わった土曜0時30分では、次に乗れるのは月曜の始発です。
        let afterTheLastBus = makeTestDate(day: 15, hour: 0, minute: 30)
        let viewModel = HomeViewModel(
            nowProvider: { afterTheLastBus },
            defaults: makeIsolatedDefaults()
        )
        viewModel.searchTime = afterTheLastBus
        viewModel.performSearch()

        #expect(viewModel.showsNextServiceDay)
    }

    @Test @MainActor
    func saturdayDaytimeIsStillSuspended() {
        let saturdayMorning = makeTestDate(day: 15, hour: 8)
        let viewModel = HomeViewModel(
            nowProvider: { saturdayMorning },
            defaults: makeIsolatedDefaults()
        )

        #expect(viewModel.isServiceSuspended)
    }

    // MARK: - 運行日をまたぐ通知

    @Test
    func nextDepartureSkipsTheWeekend() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!

        // 2026年8月14日は金曜日です。夕方の時点で朝8時の便は出発済みなので、
        // 単純に翌日へ送ると土曜になってしまいます。次の運行日は17日の月曜です。
        let fridayEvening = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 14, hour: 18)
        )!
        let next = BusNotificationTimeCalculator.nextDepartureDate(
            for: "8:00",
            from: fridayEvening,
            calendar: calendar
        )!

        #expect(calendar.component(.day, from: next) == 17)
        #expect(calendar.component(.hour, from: next) == 8)
    }

    @Test
    func nextDepartureSkipsAPublicHoliday() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!

        // 2025年11月3日は月曜の祝日です。前日の日曜から見ると、
        // 次に走るのは4日の火曜になります。
        let sundayEvening = calendar.date(
            from: DateComponents(year: 2025, month: 11, day: 2, hour: 20)
        )!
        let next = BusNotificationTimeCalculator.nextDepartureDate(
            for: "8:00",
            from: sundayEvening,
            calendar: calendar
        )!

        #expect(calendar.component(.day, from: next) == 4)
    }

    @Test
    func lateNightBusBelongsToThePreviousServiceDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!

        // 金曜の運行日に属する0時13分の便は、暦の上では土曜ですが運行します。
        let fridayNight = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 14, hour: 23)
        )!
        let next = BusNotificationTimeCalculator.nextDepartureDate(
            for: "0:13",
            from: fridayNight,
            calendar: calendar
        )!

        #expect(calendar.component(.day, from: next) == 15)
        #expect(calendar.component(.hour, from: next) == 0)
    }

    @Test
    func serviceCalendarKnowsWeekendsAndHolidays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let weekday = calendar.date(from: DateComponents(year: 2026, month: 8, day: 12))!
        let saturday = calendar.date(from: DateComponents(year: 2026, month: 8, day: 15))!
        let holiday = calendar.date(from: DateComponents(year: 2026, month: 9, day: 22))!
        let substituteHoliday = calendar.date(from: DateComponents(year: 2027, month: 3, day: 22))!

        #expect(BusServiceCalendar.isServiceDay(weekday, calendar: calendar))
        #expect(!BusServiceCalendar.isServiceDay(saturday, calendar: calendar))
        #expect(!BusServiceCalendar.isServiceDay(holiday, calendar: calendar))
        #expect(!BusServiceCalendar.isServiceDay(substituteHoliday, calendar: calendar))
    }

    @Test
    func holidayDataHasAForwardLookingValidityWindow() {
        #expect(BusServiceCalendar.daysUntilHolidayDataExpires(from: Date()) > 90)
    }

    @Test
    func defaultServiceCalendarUsesJapanTime() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        // UTCでは8月10日ですが、日本では山の日の8月11日です。
        let date = utc.date(from: DateComponents(year: 2026, month: 8, day: 10, hour: 16))!
        #expect(!BusServiceCalendar.isServiceDay(date))
    }

    @Test
    func paletteCarriesTheHourForTimeBasedEffects() {
        // 街灯の点灯や潮位は時刻そのものを見ます。
        // celestialProgressは太陽の軌道上の進み具合なので、時刻の代わりには使えません。
        #expect(SkyPalette.at(hour: 6).hour == 6)
        #expect(SkyPalette.at(hour: 18.5).hour == 18.5)
        // 範囲外の時刻は24時間周期に丸めます。
        #expect(SkyPalette.at(hour: 26).hour == 2)
    }

    @Test
    func streetLightsFollowSunsetAndSunrise() {
        for season in Season.allCases {
            let daylight = SkyPalette.daylight(for: season)
            func isOn(_ hour: Double) -> Bool {
                SkyPalette.at(hour: hour, season: season).isStreetLightOn
            }

            // 昼と、日の入りの1時間前はまだ消えています。
            #expect(!isOn(daylight.solarNoon), "\(season)の南中")
            #expect(!isOn(daylight.sunset - 1), "\(season)の日の入り1時間前")
            // 日が沈んで暗くなってから、夜のあいだは点いています。
            #expect(isOn(daylight.sunset + 0.5), "\(season)の日の入り30分後")
            #expect(isOn(22), "\(season)の22時")
            #expect(isOn(2), "\(season)の2時")
            // 夜明けの30分前に消え、朝は消えたままです。
            #expect(!isOn(daylight.sunrise - 0.25), "\(season)の日の出15分前")
            #expect(!isOn(daylight.sunrise + 1), "\(season)の日の出1時間後")
        }

        // 冬は日の出が遅いので、5時45分でも点いています。
        // 4時30分で一律に消していたころは、冬の夜明け前が暗いままでした。
        #expect(SkyPalette.at(hour: 5.75, season: .winter).isStreetLightOn)
    }

    // MARK: - 文字の読みやすさ

    @Test
    func captionSurfaceBlocksSceneryAndKeepsTextReadable() {
        for season in Season.allCases {
            for step in 0..<(24 * 4) {
                for scheme in [nil, ColorScheme.light, .dark] {
                    let sky = SkyPalette.at(hour: Double(step) / 4, season: season, colorScheme: scheme)
                    let background = components(of: sky.surfaceOpaque)
                    #expect(background.a == 1)
                    for ink in [sky.ink, sky.inkSecondary, sky.accentReadable] {
                        #expect(contrastRatio(blend(components(of: ink), over: background), background) >= 4.5)
                    }
                }
            }
        }
    }

    @Test
    func cardTextStaysReadableAtEveryHourAndSeason() {
        // カードは「空 → 半透明の白 → 不透明の地」を重ねた上に文字を置きます。
        // 季節で空の色を変えたことで、どこかの時刻で文字とカードが近づいていないかを確かめます。
        // 判定は初期値の濃さで行います。設定で地をいちばん薄くすると
        // カードはほぼ背景そのものになり、読みやすさより風景を優先した状態になります。
        let coverage = SkyCardOpacity.coverage(for: SkyCardOpacity.standard, isDense: false)
        var worst = (ratio: Double.infinity, season: Season.spring, hour: 0.0)
        var worstSecondary = (ratio: Double.infinity, season: Season.spring, hour: 0.0)

        for season in Season.allCases {
            for step in 0..<(24 * 4) {
                let hour = Double(step) / 4
                let palette = SkyPalette.at(hour: hour, season: season)

                let background = components(of: palette.skyBottom)
                let onSurface = blend(components(of: palette.surface), over: background)
                let card = blend(
                    components(of: palette.surfaceOpaque, alpha: coverage),
                    over: onSurface
                )
                let text = blend(components(of: palette.ink), over: card)

                let ratio = contrastRatio(text, card)
                if ratio < worst.ratio {
                    worst = (ratio, season, hour)
                }

                // 補足の文字も同じ地の上に置きます。チップの見出しや経路の控えめな
                // 表示に使うので、本文と同じ基準で読めることを求めます。
                let secondary = blend(components(of: palette.inkSecondary), over: card)
                let secondaryRatio = contrastRatio(secondary, card)
                if secondaryRatio < worstSecondary.ratio {
                    worstSecondary = (secondaryRatio, season, hour)
                }
            }
        }

        #expect(
            worst.ratio >= 4.5,
            "主な文字が最も読みにくいのは\(worst.season)の\(worst.hour)時で、比は\(worst.ratio)でした"
        )
        #expect(
            worstSecondary.ratio >= 4.5,
            "補足の文字が最も読みにくいのは\(worstSecondary.season)の\(worstSecondary.hour)時で、比は\(worstSecondary.ratio)でした"
        )
    }

    @Test
    func cardTextStaysReadableOnEveryDayOfTheYear() {
        // 季節の色は日ごとに隣の季節へ移るので、四季の代表日のあいだの日も確かめます。
        let coverage = SkyCardOpacity.coverage(for: SkyCardOpacity.standard, isDense: false)
        var worst = (ratio: Double.infinity, dayOfYear: 0, hour: 0.0)

        for dayOfYear in stride(from: 1, through: 365, by: 5) {
            let day = SeasonalDay(dayOfYear: dayOfYear)
            for step in 0..<(24 * 4) {
                let hour = Double(step) / 4
                let palette = SkyPalette.at(hour: hour, day: day)
                let background = components(of: palette.skyBottom)
                let onSurface = blend(components(of: palette.surface), over: background)
                let card = blend(
                    components(of: palette.surfaceOpaque, alpha: coverage),
                    over: onSurface
                )
                let ratio = contrastRatio(blend(components(of: palette.ink), over: card), card)
                if ratio < worst.ratio {
                    worst = (ratio, dayOfYear, hour)
                }
            }
        }

        #expect(
            worst.ratio >= 4.5,
            "主な文字が最も読みにくいのは\(worst.dayOfYear)日目の\(worst.hour)時で、比は\(worst.ratio)でした"
        )
    }

    @Test
    func cardTextStaysReadableOverTheSeaAndGround() {
        // カードは画面の下半分では、空ではなく海・砂浜・道路の上に重なります。
        // 季節で海と砂浜の色を変えたので、それらの上でも文字が読めることを確かめます。
        let coverage = SkyCardOpacity.coverage(for: SkyCardOpacity.standard, isDense: false)
        var worst = (ratio: Double.infinity, season: Season.spring, hour: 0.0)

        for season in Season.allCases {
            for step in 0..<(24 * 4) {
                let hour = Double(step) / 4
                let palette = SkyPalette.at(hour: hour, season: season)
                let grounds = palette.quantizedWaterColors(steps: 6) + [palette.shore, palette.road]
                for ground in grounds {
                    let onSurface = blend(components(of: palette.surface), over: components(of: ground))
                    let card = blend(components(of: palette.surfaceOpaque, alpha: coverage), over: onSurface)
                    let ratio = contrastRatio(blend(components(of: palette.ink), over: card), card)
                    if ratio < worst.ratio {
                        worst = (ratio, season, hour)
                    }
                }
            }
        }

        #expect(
            worst.ratio >= 4.5,
            "海・砂浜・道路の上の文字が最も読みにくいのは\(worst.season)の\(worst.hour)時で、比は\(worst.ratio)でした"
        )
    }

    @Test
    func accentTextStaysReadableAtEveryHourAndSeason() {
        var worstRatio = Double.infinity
        var worstReadableRatio = Double.infinity
        let coverage = SkyCardOpacity.coverage(for: SkyCardOpacity.standard, isDense: false)
        for season in Season.allCases {
            for step in 0..<(24 * 4) {
                let palette = SkyPalette.at(hour: Double(step) / 4, season: season)
                let ratio = contrastRatio(
                    components(of: palette.accentInk),
                    components(of: palette.accent)
                )
                worstRatio = min(worstRatio, ratio)

                let background = components(of: palette.skyBottom)
                let onSurface = blend(components(of: palette.surface), over: background)
                let card = blend(
                    components(of: palette.surfaceOpaque, alpha: coverage),
                    over: onSurface
                )
                worstReadableRatio = min(
                    worstReadableRatio,
                    contrastRatio(components(of: palette.accentReadable), card)
                )
            }
        }
        #expect(worstRatio >= 4.5, "強調色上の文字コントラスト比が\(worstRatio)でした")
        #expect(
            worstReadableRatio >= 4.5,
            "カード上の強調文字コントラスト比が\(worstReadableRatio)でした"
        )
    }

    @Test
    func semanticStatusColorsStayDistinguishableOnCards() {
        var worstWarningRatio = Double.infinity
        var worstPositiveRatio = Double.infinity
        let coverage = SkyCardOpacity.coverage(for: SkyCardOpacity.standard, isDense: false)

        for season in Season.allCases {
            for step in 0..<(24 * 4) {
                let palette = SkyPalette.at(hour: Double(step) / 4, season: season)
                let background = components(of: palette.skyBottom)
                let onSurface = blend(components(of: palette.surface), over: background)
                let card = blend(
                    components(of: palette.surfaceOpaque, alpha: coverage),
                    over: onSurface
                )
                worstWarningRatio = min(
                    worstWarningRatio,
                    contrastRatio(components(of: palette.warning), card)
                )
                worstPositiveRatio = min(
                    worstPositiveRatio,
                    contrastRatio(components(of: palette.positive), card)
                )
            }
        }

        // 状態色は必ず形や文言と併用します。非テキスト要素に必要な3:1を全配色で守ります。
        #expect(worstWarningRatio >= 3, "注意色のコントラスト比が\(worstWarningRatio)でした")
        #expect(worstPositiveRatio >= 3, "状態色のコントラスト比が\(worstPositiveRatio)でした")
    }

    // MARK: - 季節

    @Test
    func seasonFollowsTheMonth() {
        // 3〜5月が春、6〜8月が夏、9〜11月が秋、12〜2月が冬です。
        #expect(Season.from(month: 3) == .spring)
        #expect(Season.from(month: 5) == .spring)
        #expect(Season.from(month: 6) == .summer)
        #expect(Season.from(month: 8) == .summer)
        #expect(Season.from(month: 9) == .autumn)
        #expect(Season.from(month: 11) == .autumn)
        #expect(Season.from(month: 12) == .winter)
        #expect(Season.from(month: 1) == .winter)
        #expect(Season.from(month: 2) == .winter)
    }

    @Test
    func daylightLengthChangesWithTheSeason() {
        // 同じ17時でも、冬は暗く夏は明るく見えるようにします。
        let winter = SkyPalette.at(hour: 17, season: .winter).nightness
        let spring = SkyPalette.at(hour: 17, season: .spring).nightness
        let summer = SkyPalette.at(hour: 17, season: .summer).nightness

        #expect(winter > spring)
        #expect(spring > summer)
    }

    @Test
    func noonStaysBrightInEverySeason() {
        // 昼の長さを伸び縮みさせても、正午は必ず昼のままにします。
        for season in Season.allCases {
            #expect(SkyPalette.at(hour: 12, season: season).isNight == false)
            #expect(SkyPalette.at(hour: 0, season: season).isNight == true)
        }
    }

    @Test @MainActor
    func seasonFollowsJapanTimeAtTheEndOfTheMonth() {
        // 2026年2月28日16時（協定世界時）は、日本時間では3月1日1時です。
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = utc.date(from: DateComponents(year: 2026, month: 2, day: 28, hour: 16))!

        // 端末のタイムゾーンにかかわらず、運行判定と同じ日本時間の暦で春とします。
        #expect(Season.current(date: date) == .spring)
        #expect(Season.current(date: date, calendar: utc) == .winter)

        // 背景の時計も、日本時間の時刻と季節で配色を作ります。
        let clock = SkyClock(nowProvider: { date })
        clock.setAutomaticUpdatesActive(false)
        #expect(clock.palette.season == .spring)
        #expect(clock.palette.hour == 1)
    }

    @Test
    func previewPalettesKeepTheSeasonOfTheBackground() {
        // 設定画面のプレビューは、背景本体の季節を引き継いで別の時刻を描きます。
        // 今日の季節を改めて求めると、-UITestNowで固定した日付とずれることがあるためです。
        let background = SkyPalette.at(hour: 12, season: .winter)
        let morning = SkyPalette.at(hour: 7, season: background.season)

        #expect(morning.season == .winter)
        #expect(morning == SkyPalette.at(hour: 7, season: .winter))
    }

    @Test
    func forcedSeasonChangesOnlyTheDateUsedForSeasons() {
        let defaults = makeIsolatedDefaults()
        let calendar = AppCalendar.japan
        let summerEvening = makeTestDate(hour: 17, minute: 45)

        // 指定がなければ、渡した日付をそのまま使います。
        #expect(SeasonalDate.forcedDate(for: summerEvening, calendar: calendar, defaults: defaults) == nil)

        // 季節を指定すると、時刻は残したまま月日だけをその季節の代表日へ移します。
        defaults.set("winter", forKey: SeasonalDate.forceSeasonKey)
        let forced = SeasonalDate.forcedDate(for: summerEvening, calendar: calendar, defaults: defaults)
        let components = forced.map { calendar.dateComponents([.year, .month, .day, .hour, .minute], from: $0) }
        #expect(components?.year == 2026)
        #expect(components?.month == 1)
        #expect(components?.day == 15)
        #expect(components?.hour == 17)
        #expect(components?.minute == 45)
        #expect(forced.map { Season.current(date: $0, calendar: calendar) } == .winter)

        // どの季節も、代表日がその季節に含まれます。
        for season in Season.allCases {
            #expect(Season.from(month: season.representativeMonthDay.month) == season)
        }
    }

    @Test
    func forcedDayOfYearPicksThatDayAndOutranksTheSeason() {
        let defaults = makeIsolatedDefaults()
        let calendar = AppCalendar.japan
        let date = makeTestDate(hour: 9, minute: 30)
        defaults.set("summer", forKey: SeasonalDate.forceSeasonKey)

        // 起動引数は文字列で届きます。2026年はうるう年ではないので、60日目は3月1日です。
        defaults.set("60", forKey: SeasonalDate.forceDayOfYearKey)
        let forced = SeasonalDate.forcedDate(for: date, calendar: calendar, defaults: defaults)
        let components = forced.map { calendar.dateComponents([.month, .day, .hour, .minute], from: $0) }
        #expect(components?.month == 3)
        #expect(components?.day == 1)
        #expect(components?.hour == 9)
        #expect(components?.minute == 30)

        // 年の日数を超える値は大晦日に丸めます。
        defaults.set(400, forKey: SeasonalDate.forceDayOfYearKey)
        let lastDay = SeasonalDate.forcedDate(for: date, calendar: calendar, defaults: defaults)
            .map { calendar.dateComponents([.month, .day], from: $0) }
        #expect(lastDay?.month == 12)
        #expect(lastDay?.day == 31)
    }

    @Test
    func seasonOverrideIgnoresUnknownValues() {
        let defaults = makeIsolatedDefaults()
        let calendar = AppCalendar.japan
        let date = makeTestDate(hour: 12)

        // 綴りを誤った指定や範囲外の日数では、日付を差し替えません。
        defaults.set("rainy", forKey: SeasonalDate.forceSeasonKey)
        #expect(SeasonalDate.forcedDate(for: date, calendar: calendar, defaults: defaults) == nil)
        defaults.set("0", forKey: SeasonalDate.forceDayOfYearKey)
        #expect(SeasonalDate.forcedDate(for: date, calendar: calendar, defaults: defaults) == nil)
        #expect(Season(launchArgument: "Autumn") == .autumn)
        #expect(Season(launchArgument: "fall") == .autumn)
    }

    @Test
    func springAndAutumnLookDifferentFromDawnToDusk() {
        // 春はかすみ、秋は澄んだ空と早い夕暮れです。
        // 昼の長さも季節の色も同じだったころは、同じ時刻の空がほぼ同じ色でした。
        let threshold = 10.0
        let spring = SeasonalDay(season: .spring)
        let autumn = SeasonalDay(season: .autumn)

        // 同じ時計の時刻で比べます。どちらも夜になる20時以降は、空の色ではなく星の見え方で比べます。
        for hour in stride(from: 5.0, through: 19.0, by: 1.0) {
            let difference = skyColorDifference(
                SkyPalette.at(hour: hour, day: spring),
                SkyPalette.at(hour: hour, day: autumn)
            )
            #expect(difference >= threshold, "\(hour)時の春と秋の空の色差が\(difference)でした")
        }

        // 日の出・日の入りから同じだけ離れた時刻でも比べます。
        // 夜明けや夕焼けの色そのものが違わないと、時刻がずれているだけになるためです。
        let moments: [(name: String, hour: (DaylightSchedule) -> Double)] = [
            ("日の出", { $0.sunrise }),
            ("日の出の45分後", { $0.sunrise + 0.75 }),
            ("日の入りの45分前", { $0.sunset - 0.75 }),
            ("日の入り", { $0.sunset }),
            ("日の入りの30分後", { $0.sunset + 0.5 })
        ]
        for moment in moments {
            let difference = skyColorDifference(
                SkyPalette.at(hour: moment.hour(spring.daylight), day: spring),
                SkyPalette.at(hour: moment.hour(autumn.daylight), day: autumn)
            )
            #expect(difference >= threshold, "\(moment.name)の春と秋の空の色差が\(difference)でした")
        }

        // 秋は春より1時間ほど早く暮れます。
        #expect(autumn.daylight.sunset < spring.daylight.sunset - 0.75)
        // 春の夕焼けはかすんで淡く、秋の夕焼けは澄んで鮮やかです。
        let springGlow = SkyPalette.at(hour: spring.daylight.sunset - 0.75, day: spring)
        let autumnGlow = SkyPalette.at(hour: autumn.daylight.sunset - 0.75, day: autumn)
        #expect(saturation(components(of: springGlow.skyColor(at: 0))) < saturation(components(of: autumnGlow.skyColor(at: 0))))
        // 夜は、かすむ春より澄んだ秋のほうが多くの星が見えます。
        #expect(SkyPalette.at(hour: 22, day: autumn).starClarity > SkyPalette.at(hour: 22, day: spring).starClarity + 0.2)
    }

    @Test
    func seaAndShoreChangeWithTheSeason() {
        typealias RGBA = (r: Double, g: Double, b: Double, a: Double)
        func water(_ season: Season) -> RGBA {
            components(of: SkyPalette.at(hour: 12, season: season).quantizedWaterColors(steps: 6)[3])
        }
        func shore(_ season: Season) -> RGBA {
            components(of: SkyPalette.at(hour: 12, season: season).shore)
        }

        // 夏の海は明るい青緑、冬の海は深く暗い青です。
        #expect(colorDifference(water(.summer), water(.winter)) >= 10)
        #expect(relativeLuminance(water(.summer)) > relativeLuminance(water(.winter)))
        #expect(water(.summer).g / water(.summer).b > water(.winter).g / water(.winter).b)
        // 冬の海がいちばん暗く沈みます。
        for season in [Season.spring, .summer, .autumn] {
            #expect(relativeLuminance(water(.winter)) < relativeLuminance(water(season)))
        }
        // 砂浜は、夏は白く乾いて明るく、冬は冷たく灰色がかります。
        #expect(relativeLuminance(shore(.summer)) > relativeLuminance(shore(.winter)))
        #expect(saturation(shore(.summer)) > saturation(shore(.winter)))
    }

    @Test
    func cloudsChangeShapeWithTheSeason() {
        func pieces(_ season: Season) -> [SeasonalCloudStyle.Piece] {
            let style = SeasonalCloudStyle(season: season)
            return (0..<3).flatMap { style.pieces(forSlot: $0, baseScale: 4) }
        }

        // 夏は、地平線の上から高く湧き上がる入道雲が出ます。
        #expect(pieces(.summer).contains { $0.rows.count >= 6 && $0.bottomRatio != nil })
        #expect(!pieces(.spring).contains { $0.rows.count >= 6 })
        // 秋は、高い空に細かな雲が鱗のように並び、細く伸びるすじ雲が出ます。
        #expect(pieces(.autumn).filter { $0.rows.count == 1 }.count >= 10)
        #expect(pieces(.autumn).contains { $0.rows.first.map { $0.width >= 12 } == true })
        // 冬は雲が少なく、薄くなります。
        #expect(pieces(.winter).count < pieces(.spring).count)
        #expect(pieces(.winter).allSatisfy { $0.isFaint })
    }

    @Test
    func cloudShapesMoveToTheNextSeasonOneByOne() {
        // 季節の代表日は、すべての雲がその季節の形です。
        for season in Season.allCases {
            let blend = SeasonalDay(season: season).seasonBlend
            for slot in 0..<3 {
                #expect(SeasonalCloudStyle(slot: slot, slotCount: 3, blend: blend) == SeasonalCloudStyle(season: season))
            }
        }
        // 隣の季節へ移るあいだは、雲ごとに切り替わる日がずれます。一度にすべては入れ替わりません。
        let halfway = SeasonBlend(earlier: .spring, later: .summer, ratio: 0.5)
        let styles = (0..<3).map { SeasonalCloudStyle(slot: $0, slotCount: 3, blend: halfway) }
        #expect(styles.contains(.soft))
        #expect(styles.contains(.towering))
    }

    @Test
    func seasonalMotifsAppearInTheirSeason() {
        func motifs(_ season: Season, _ hour: Double) -> SeasonalMotifs {
            SeasonalMotifs(palette: SkyPalette.at(hour: hour, season: season))
        }

        // 春の昼は桜の花びらが舞い、水平線がかすみます。
        #expect(motifs(.spring, 12).petalCount > 0)
        #expect(motifs(.spring, 12).haze > 0)
        #expect(motifs(.summer, 12).petalCount == 0)
        // 夏の昼は、強い日差しが道路に照り返します。
        #expect(motifs(.summer, 12).roadGlare > 0)
        #expect(motifs(.spring, 12).roadGlare == 0)
        // 秋の昼は赤とんぼが飛び、夜は月明かりが強まります。
        #expect(motifs(.autumn, 12).dragonflyCount > 0)
        #expect(motifs(.winter, 12).dragonflyCount == 0)
        #expect(motifs(.autumn, 23).moonlightBoost > 0)
        #expect(motifs(.spring, 23).moonlightBoost == 0)
        // 冬は、夜に葉のない街路樹のイルミネーションが灯り、朝は霜が降ります。
        #expect(motifs(.winter, 22).illumination > 0)
        #expect(motifs(.winter, 12).illumination == 0)
        #expect(motifs(.autumn, 22).illumination == 0)
        let winterSunrise = SkyPalette.daylight(for: .winter).sunrise
        #expect(motifs(.winter, winterSunrise + 0.5).frost > 0)
        #expect(motifs(.winter, 14).frost == 0)
        #expect(motifs(.summer, SkyPalette.daylight(for: .summer).sunrise + 0.5).frost == 0)
        // 冬の澄んだ空気では、対岸の街がくっきり見えます。
        #expect(motifs(.winter, 12).distantClarity > motifs(.summer, 12).distantClarity)
        // 夜は、花びらや赤とんぼを出しません。
        #expect(motifs(.spring, 23).petalCount == 0)
        #expect(motifs(.autumn, 23).dragonflyCount == 0)
    }

    @Test
    func summerFireworksRiseOnlyOnSomeNights() {
        func showsFireworks(dayOfYear: Int, hour: (DaylightSchedule) -> Double) -> Bool {
            let day = SeasonalDay(dayOfYear: dayOfYear)
            return SeasonalMotifs(palette: SkyPalette.at(hour: hour(day.daylight), day: day)).showsFireworks
        }

        // 夏の夜でも、花火は5日に1度だけです。7月14日（195日目）は上がり、翌日は上がりません。
        #expect(showsFireworks(dayOfYear: 195) { $0.sunset + 1.5 })
        #expect(!showsFireworks(dayOfYear: 196) { $0.sunset + 1.5 })
        // 昼や、21時30分を過ぎた夜には上がりません。
        #expect(!showsFireworks(dayOfYear: 195) { $0.solarNoon })
        #expect(!showsFireworks(dayOfYear: 195) { _ in 22 })
        // 冬は、間隔の日に当たっても上がりません。
        #expect(!showsFireworks(dayOfYear: 15) { $0.sunset + 1.5 })
    }

    @Test
    func streetTreeChangesThroughTheYear() {
        // 春は桜、夏は青葉、秋は紅葉が茂り、冬は葉を落とします。
        for season in [Season.spring, .summer, .autumn] {
            #expect(SkyPalette.at(hour: 12, season: season).foliageDensity == 1)
        }
        #expect(SkyPalette.at(hour: 12, season: .winter).foliageDensity == 0)

        let blossom = components(of: SkyPalette.at(hour: 12, season: .spring).foliage)
        let leaves = components(of: SkyPalette.at(hour: 12, season: .summer).foliage)
        let autumnLeaves = components(of: SkyPalette.at(hour: 12, season: .autumn).foliage)
        #expect(blossom.r > blossom.g)
        #expect(leaves.g > leaves.r)
        #expect(autumnLeaves.r > autumnLeaves.g * 1.5)

        // 11月末は紅葉から冬への途中です。葉は紅葉の色のまま、半分ほど散っています。
        let lateNovember = SkyPalette.at(hour: 12, day: SeasonalDay(dayOfYear: 334))
        let fallingLeaves = components(of: lateNovember.foliage)
        #expect(lateNovember.foliageDensity > 0.3)
        #expect(lateNovember.foliageDensity < 0.7)
        #expect(fallingLeaves.r > fallingLeaves.g * 1.5)
    }

    @Test
    func nightSkyStaysDeepNavyInEverySeason() {
        // 夜空に季節の色を混ぜると、黒に近い紺が灰色や茶色っぽく濁ります。
        // 以前の秋の23時の空の上端は(30, 27, 39)でした。
        for season in Season.allCases {
            for hour in [23.0, 0, 2] {
                let top = components(of: SkyPalette.at(hour: hour, season: season).skyColor(at: 0))
                #expect(top.r < 0.06, "\(season)の\(hour)時の空が明るく濁っています")
                #expect(top.g < 0.08, "\(season)の\(hour)時の空が明るく濁っています")
                #expect(top.b > max(top.r, top.g) + 0.05, "\(season)の\(hour)時の空が紺ではありません")
            }
        }
    }

    @Test
    func summerSunsetGlowsDeepOrange() {
        // 夏の夕焼けに夏の青を混ぜると、空の上端が(150, 141, 164)の灰紫になっていました。
        // 夏は青を混ぜず、ほかの季節より濃い橙に焼けます。
        func sunsetGlow(_ season: Season) -> (r: Double, g: Double, b: Double, a: Double) {
            let day = SeasonalDay(season: season)
            let palette = SkyPalette.at(hour: day.daylight.sunset - 0.75, day: day)
            return components(of: palette.skyColor(at: 0))
        }

        let summer = sunsetGlow(.summer)
        #expect(summer.r > 0.85)
        #expect(summer.b < 0.3)
        for season in [Season.spring, .autumn, .winter] {
            #expect(saturation(summer) > saturation(sunsetGlow(season)))
        }
    }

    @Test
    func starsShowHowClearTheNightAirIs() {
        // 夜空の色は変えず、星の見え方で季節を表します。
        // 乾いた冬が最も澄み、秋、湿った夏、かすみの出る春の順に暗い星が隠れます。
        let order: [Season] = [.winter, .autumn, .summer, .spring]
        for (clearer, hazier) in zip(order, order.dropFirst()) {
            #expect(
                SkyPalette.at(hour: 23, season: clearer).starClarity
                    > SkyPalette.at(hour: 23, season: hazier).starClarity
            )
        }
        // 季節のあいだの日は、2つの季節の澄み具合のあいだになります。
        let lateMay = SkyPalette.at(hour: 23, day: SeasonalDay(dayOfYear: 151)).starClarity
        #expect(lateMay > Season.spring.starClarity)
        #expect(lateMay < Season.summer.starClarity)
    }

    @Test
    func skyChangesGraduallyFromDayToDay() {
        // 隣り合う日の同じ時刻で、空の色がほとんど変わらないことを確かめます。
        // 季節を月で切り替えていたころは、8月31日から9月1日のような境目で
        // 一晩のうちにΔEが8〜11も変わっていました。
        // 2.0は、並べて見比べても違いに気づきにくい大きさです。
        let threshold = 2.0
        var worst = (difference: 0.0, dayOfYear: 0, hour: 0.0)

        for dayOfYear in 1...365 {
            // 12月31日の次は、翌年の1月1日と比べます。
            let nextDayOfYear = dayOfYear == 365 ? 1 : dayOfYear + 1
            for hour in [7, 12, 17.75, 22] {
                let today = SkyPalette.at(hour: hour, day: SeasonalDay(dayOfYear: dayOfYear))
                let tomorrow = SkyPalette.at(hour: hour, day: SeasonalDay(dayOfYear: nextDayOfYear))
                let difference = skyColorDifference(today, tomorrow)
                if difference > worst.difference {
                    worst = (difference, dayOfYear, hour)
                }
            }
        }

        #expect(
            worst.difference <= threshold,
            "\(worst.dayOfYear)日目から翌日への\(worst.hour)時の空の色差が\(worst.difference)でした"
        )
    }

    @Test
    func seasonsBlendBetweenTheirRepresentativeDays() {
        // 季節の代表日は、その季節の色だけになります。
        for season in Season.allCases {
            #expect(SeasonalDay(season: season).seasonBlend.weight(of: season) == 1)
        }

        // 5月31日は春と夏のちょうど中間です。4月15日の春の色から、夏の色へ半分近づきます。
        let lateMay = SeasonalDay(dayOfYear: 151).seasonBlend
        #expect(lateMay.earlier == .spring)
        #expect(lateMay.later == .summer)
        #expect(abs(lateMay.ratio - 0.5) < 0.05)

        // 秋から冬へは年をまたいで移ります。1月1日はほぼ冬の色です。
        let newYear = SeasonalDay(dayOfYear: 1).seasonBlend
        #expect(newYear.earlier == .autumn)
        #expect(newYear.later == .winter)
        #expect(newYear.weight(of: .winter) > 0.9)
        // 1年を通して、2つの季節の割合の合計は1です。
        for dayOfYear in stride(from: 1, through: 365, by: 3) {
            let blend = SeasonalDay(dayOfYear: dayOfYear).seasonBlend
            let total = Season.allCases.map(blend.weight(of:)).reduce(0, +)
            #expect(abs(total - 1) < 0.000_001)
        }
    }

    @Test
    func seasonsLookDifferentAtNoon() {
        // 同じ正午の空を季節どうしで比べ、どの組み合わせも見分けられる色差があることを確かめます。
        // 色差はCIELABのΔE（CIE76）です。2.3前後が見分けられる最小の差で、10を超えると別の色に見えます。
        // 季節の色を一律に混ぜていたころは0.8〜8.4しかなく、春と冬はほぼ同じ色でした。
        let threshold = 10.0

        for (index, first) in Season.allCases.enumerated() {
            for second in Season.allCases.dropFirst(index + 1) {
                let difference = skyColorDifference(
                    SkyPalette.at(hour: 12, season: first),
                    SkyPalette.at(hour: 12, season: second)
                )
                #expect(
                    difference >= threshold,
                    "正午の\(first)と\(second)の空の色差が\(difference)でした"
                )
            }
        }
    }

    @Test
    func daytimeSkyShowsEachSeasonsCharacter() {
        typealias RGBA = (r: Double, g: Double, b: Double, a: Double)
        func noonSky(_ season: Season) -> (top: RGBA, bottom: RGBA) {
            let palette = SkyPalette.at(hour: 12, season: season)
            return (components(of: palette.skyColor(at: 0)), components(of: palette.skyColor(at: 1)))
        }
        // 夏は濃く高い青、秋は澄んだ青、春はかすんだ淡い空、冬は低く白っぽい空です。
        // 空の上端の鮮やかさが、この順に下がります。
        let order: [Season] = [.summer, .autumn, .spring, .winter]
        for (vivid, pale) in zip(order, order.dropFirst()) {
            #expect(
                saturation(noonSky(vivid).top) > saturation(noonSky(pale).top),
                "\(vivid)の空は\(pale)より鮮やかにします"
            )
        }
        // 冬の空がいちばん明るく白っぽくなります。
        for season in [Season.spring, .summer, .autumn] {
            #expect(relativeLuminance(noonSky(.winter).top) > relativeLuminance(noonSky(season).top))
        }
        // 春の地平線は桃色を帯びたかすみ、冬の地平線は冷たい白です。
        #expect(noonSky(.spring).bottom.r > noonSky(.spring).bottom.b)
        #expect(noonSky(.winter).bottom.b > noonSky(.winter).bottom.r)
    }

    @Test
    func shortcutAnswerNamesTheRouteAndTheNextDeparture() {
        // 声で聞く人には画面がないので、経路と時刻が1文に入っている必要があります。
        let answer = NextBusAnswer.text(at: makeTestDate(hour: 10))

        #expect(!answer.isEmpty)
        // 経路名（出発地と目的地）が入っています。
        #expect(answer.contains("コロンブスシティ") || answer.contains("海浜幕張駅"))
        // 時刻が入っています。
        #expect(answer.contains(":"))
        // 便が見つからないときの文ではありません。
        #expect(answer != L10n.Shortcut.noService)
    }

    // MARK: - ショートカット（経路を指定するアクション）

    @Test
    func shortcutAnswerForAnExplicitRouteUsesThatRoute() {
        // 経路を指定したときは、アプリの自動判断ではなくその経路の次の便を答えます。
        let answer = NextBusAnswer.answer(for: .stationToYokado, at: makeTestDate(hour: 10))

        #expect(answer?.text.contains("海浜幕張駅 → ヨーカドー前") == true)
        // 買い物便は海浜幕張駅を毎時38分に出るので、10時の次は10:38です。
        #expect(answer?.departureDate == makeTestDate(hour: 10, minute: 38))
    }

    @Test
    func shortcutRouteOptionsCoverEveryRouteOfTheApp() {
        // 経路が増えたときにショートカットの選択肢へ入れ忘れると、ここで気づけます。
        #expect(BusRouteOption.allCases.count == BusRoute.allCases.count)
        for route in BusRoute.allCases {
            #expect(BusRouteOption(route: route).route == route)
        }
    }

    @Test
    func shortcutOptionsKeepTheirStoredIdentifiers() {
        // 利用者のショートカットに保存される値です。変えると作成済みのショートカットが壊れます。
        #expect(BusRouteOption.allCases.map(\.rawValue) == [
            "mansionToStation",
            "stationToMansion",
            "mansionToYokado",
            "stationToYokado",
            "yokadoToMansion"
        ])
        #expect(BusAlertLeadTime.allCases.map(\.rawValue) == [
            "fiveMinutes",
            "tenMinutes",
            "fifteenMinutes"
        ])
    }

    @Test
    func shortcutLeadTimesAreTheSameChoicesAsTheAppsAlerts() {
        #expect(BusAlertLeadTime.allCases.map(\.minutes) == [5, 10, 15])
    }

    @Test
    func busAlertSelectionPicksTheNextBusOnTheRoute() {
        let result = ShortcutBusSelector.select(
            on: .stationToYokado,
            minutesBefore: 5,
            now: makeTestDate(hour: 10)
        )

        guard case let .success(bus) = result else {
            Issue.record("次の便が選ばれませんでした")
            return
        }
        #expect(bus.departure == "10:38")
    }

    @Test
    func busAlertSelectionSkipsABusWhoseAlertTimeHasPassed() {
        // 10:25の時点で15分前の通知は、10:38発なら10:23で過ぎています。
        // 通知が間に合う次の便（11:38発）を選びます。
        let result = ShortcutBusSelector.select(
            on: .stationToYokado,
            minutesBefore: 15,
            now: makeTestDate(hour: 10, minute: 25)
        )

        guard case let .success(bus) = result else {
            Issue.record("通知が間に合う便が選ばれませんでした")
            return
        }
        #expect(bus.departure == "11:38")
    }

    @Test
    func busAlertSelectionKeepsMinutePrecisionAtTheAlertBoundary() throws {
        let alertTime = makeTestDate(hour: 10, minute: 23)
        let withinAlertMinute = try ShortcutBusSelector.select(
            on: .stationToYokado,
            minutesBefore: 15,
            now: alertTime.addingTimeInterval(59)
        ).get()
        let afterAlertMinute = try ShortcutBusSelector.select(
            on: .stationToYokado,
            minutesBefore: 15,
            now: alertTime.addingTimeInterval(60)
        ).get()

        #expect(withinAlertMinute.departure == "10:38")
        #expect(afterAlertMinute.departure == "11:38")
    }

    @Test
    func busAlertSelectionUsesThePreviousServiceDayForLateNightBuses() throws {
        // 土曜0時台でも、金曜の運行日に属する最終便は通知の対象です。
        let bus = try ShortcutBusSelector.select(
            on: .stationToMansion,
            minutesBefore: 5,
            now: makeTestDate(day: 15, hour: 0)
        ).get()

        #expect(bus.departure == "0:13")
    }

    @Test
    func busAlertSelectionDoesNotCarryOverAfterTheLastLateNightBus() {
        let result = ShortcutBusSelector.select(
            on: .stationToMansion,
            minutesBefore: 5,
            now: makeTestDate(day: 15, hour: 0, minute: 14)
        )

        guard case let .failure(failure) = result else {
            Issue.record("最終便の後に、別の運行日の便が選ばれました")
            return
        }
        #expect(failure == .noBusAvailable)
    }

    @Test
    func busAlertSelectionRefusesANonServiceDay() {
        // 2026年8月15日は土曜日で、運休日です。
        let result = ShortcutBusSelector.select(
            on: .mansionToStation,
            minutesBefore: 5,
            now: makeTestDate(day: 15, hour: 10)
        )

        guard case let .failure(failure) = result else {
            Issue.record("運休日なのに便が選ばれました")
            return
        }
        #expect(failure == .noService)
    }

    @Test
    func busAlertSelectionDoesNotCarryOverToTheNextServiceDay() {
        // ヨーカドー前行きは16:30発が最終です。17時には翌運行日の便へ繰り越さず断ります。
        // 画面でも、他の運行日の便には通知を設定できないためです。
        let result = ShortcutBusSelector.select(
            on: .mansionToYokado,
            minutesBefore: 5,
            now: makeTestDate(hour: 17)
        )

        guard case let .failure(failure) = result else {
            Issue.record("今日の便がないのに、別の運行日の便が選ばれました")
            return
        }
        #expect(failure == .noBusAvailable)
    }

    @Test
    func shortcutOutcomeThrowsInsteadOfPretendingToSucceed() throws {
        // 自動化の途中で失敗に気づけるよう、失敗は成功の文ではなくエラーにします。
        #expect(try ShortcutOutcome.succeeded("設定しました").requireSuccessMessage() == "設定しました")
        #expect(throws: ShortcutActionError.self) {
            try ShortcutOutcome.failed("理由").requireSuccessMessage()
        }
        #expect(throws: ShortcutActionError.self) {
            try ShortcutOutcome.noResponse.requireSuccessMessage()
        }
    }

    @Test @MainActor
    func shortcutRequestIsHandedToTheAppAndTheResultReturnsToTheShortcut() async {
        let center = ShortcutRequestCenter()
        let waiting = Task { @MainActor in
            await center.submit(.openRoute(.mansionToStation))
        }
        await waitUntilPending(center)

        let request = center.takePendingRequest()
        #expect(request?.action == .openRoute(.mansionToStation))
        // 受け取った依頼は、預かり中ではなくなります。
        #expect(center.pendingRequest == nil)
        #expect(center.takePendingRequest() == nil)

        if let request {
            center.finish(request.id, with: .succeeded("開きました"))
            // 同じ依頼に再度結果を返しても、再開は一度だけです。
            center.finish(request.id, with: .failed("二度目"))
        }
        #expect(await waiting.value == .succeeded("開きました"))
    }

    @Test @MainActor
    func shortcutRequestTimesOutWhenTheAppNeverAnswers() async {
        let center = ShortcutRequestCenter(responseTimeout: .milliseconds(50))

        let outcome = await center.submit(.openRoute(.mansionToStation))

        #expect(outcome == .noResponse)
        #expect(center.pendingRequest == nil)
    }

    /// 通知の許可を選ぶあいだなど、受け取ったあとの処理が長引いても「応答なし」にしません。
    @Test @MainActor
    func aTakenShortcutRequestIsNotTimedOut() async throws {
        let center = ShortcutRequestCenter(responseTimeout: .milliseconds(200))
        let waiting = Task { @MainActor in
            await center.submit(.openRoute(.mansionToStation))
        }
        await waitUntilPending(center)
        let request = try #require(center.takePendingRequest())
        try await Task.sleep(for: .milliseconds(400))
        center.finish(request.id, with: .succeeded("開きました"))
        #expect(await waiting.value == .succeeded("開きました"))
    }

    @Test @MainActor
    func aNewShortcutRequestReplacesOneTheAppHasNotTakenYet() async {
        let center = ShortcutRequestCenter()
        let first = Task { @MainActor in
            await center.submit(.openRoute(.mansionToStation))
        }
        await waitUntilPending(center)

        let second = Task { @MainActor in
            await center.submit(.openRoute(.stationToMansion))
        }
        // 受け取られないまま置き換えられた依頼は、待たせ続けずに返します。
        #expect(await first.value == .noResponse)

        await waitUntilPending(center)
        let request = center.takePendingRequest()
        #expect(request?.action == .openRoute(.stationToMansion))

        if let request {
            center.finish(request.id, with: .succeeded("開きました"))
        }
        #expect(await second.value == .succeeded("開きました"))
    }

    /// 依頼が預けられるまで、他の処理へ実行を譲って待ちます。
    @MainActor
    private func waitUntilPending(_ center: ShortcutRequestCenter) async {
        let maximumYields = 1_000
        var yields = 0
        while center.pendingRequest == nil && yields < maximumYields {
            await Task.yield()
            yields += 1
        }
    }

    // MARK: - ウィジェットのタップ先

    @Test
    func widgetLinkCarriesTheRouteBothWays() {
        // ウィジェットのタップでアプリを開いたとき、見ていた経路が伝わる必要があります。
        for route in BusRoute.allCases {
            let link = SharedAppData.routeLink(for: route)
            #expect(link != nil)
            #expect(SharedAppData.route(from: link!) == route)
        }
    }

    @Test
    func widgetLinkIgnoresOtherURLs() {
        // 別のアプリ宛のURLや、経路の名前が違うURLは受け取りません。
        #expect(SharedAppData.route(from: URL(string: "https://example.com/route/mansion-station")!) == nil)
        #expect(SharedAppData.route(from: URL(string: "bustimeapp://settings/mansion-station")!) == nil)
        #expect(SharedAppData.route(from: URL(string: "bustimeapp://route/unknown-stop")!) == nil)
    }

    @Test @MainActor
    func openingFromTheWidgetSwitchesTheRoute() {
        let viewModel = HomeViewModel(
            nowProvider: { makeTestDate(hour: 10) },
            defaults: makeIsolatedDefaults()
        )

        viewModel.selectRouteFromWidget(.yokadoToMansion)

        #expect(viewModel.selectedRoute == .yokadoToMansion)
        #expect(viewModel.selectedOrigin == .yokado)
        #expect(viewModel.selectedDestination == .mansion)
        // 自分で選んだのと同じ扱いなので、決め方は手動になります。
        #expect(viewModel.routeDecision == .manual)
    }

    // MARK: - 日時の表し方

    @Test
    func notificationDateFollowsTheDeviceLanguage() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let date = calendar.date(
            from: DateComponents(year: 2026, month: 8, day: 17, hour: 18, minute: 30)
        )!

        let japanese = BusNotificationTimeCalculator.displayString(
            date,
            locale: Locale(identifier: "ja_JP")
        )
        let english = BusNotificationTimeCalculator.displayString(
            date,
            locale: Locale(identifier: "en_US")
        )

        // 言語ごとに書式が変わることを確かめます。
        // 日本語に固定していたころは、どの言語でも同じ文字列になっていました。
        #expect(japanese != english)
        // 日本語は「8月17日」のように月日を漢字で区切ります。
        #expect(japanese.contains("月"))
        // アメリカ英語は12時間制なので、午後を表す語が付きます。
        #expect(english.contains("PM"))
        // 日本語は24時間制なので、午後を表す語は付きません。
        #expect(!japanese.contains("PM"))
    }

    // MARK: - 月の満ち欠け

    @Test
    func moonPhaseMatchesRealNewAndFullMoons() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!

        func date(_ y: Int, _ m: Int, _ d: Int, _ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour, minute: minute))!
        }

        /// 新月からのずれです。0と1はどちらも新月なので、近いほうを見ます。
        func distanceFromNewMoon(_ phase: Double) -> Double {
            min(phase, 1 - phase)
        }

        // 実際の新月の日時です。位相が0に近いことを確かめます。
        #expect(distanceFromNewMoon(MoonPhase.phase(at: date(2024, 1, 11, 11, 57))) < 0.02)
        #expect(distanceFromNewMoon(MoonPhase.phase(at: date(2025, 3, 29, 10, 58))) < 0.02)

        // 実際の満月の日時です。位相が0.5に近いことを確かめます。
        #expect(abs(MoonPhase.phase(at: date(2024, 1, 25, 17, 54)) - 0.5) < 0.02)

        // 月齢は0以上、朔望月未満に収まります。
        let age = MoonPhase.age(at: date(2026, 8, 17, 0, 0))
        #expect(age >= 0)
        #expect(age < MoonPhase.synodicMonth)
    }

    // MARK: - 配色

    @Test
    func inkSwitchesAtOnceInsteadOfFadingThroughGrey() {
        // 文字色に中間の値を持たせると、夕方にカードの地と同じ明るさに近づき、
        // どちらも灰色になって読めなくなります。昼と夜の2色だけを使います。
        #expect(SkyPalette.at(hour: 18, season: .spring).ink == SkyPalette.at(hour: 12, season: .spring).ink)
        #expect(SkyPalette.at(hour: 21, season: .spring).ink == SkyPalette.at(hour: 2, season: .spring).ink)
        #expect(SkyPalette.at(hour: 12, season: .spring).ink != SkyPalette.at(hour: 2, season: .spring).ink)
    }

    @Test
    func cardSurfaceSwitchesTogetherWithTheInk() {
        // 地と文字は同じ境界で入れ替わる必要があります。
        // 片方だけ先に変わると、その間だけ読みにくくなります。
        #expect(SkyPalette.at(hour: 18, season: .spring).isNight == false)
        #expect(SkyPalette.at(hour: 21, season: .spring).isNight == true)
        #expect(SkyPalette.at(hour: 18, season: .spring).surface == SkyPalette.at(hour: 12, season: .spring).surface)
        #expect(SkyPalette.at(hour: 21, season: .spring).surface == SkyPalette.at(hour: 2, season: .spring).surface)
    }

    // MARK: - 運行日の選択

    @Test @MainActor
    func otherWeekdaySkipsTheWeekend() {
        // 2026年8月15日は土曜日です。次の運行日は17日の月曜になります。
        let saturday = makeTestDate(day: 15, hour: 10)
        let viewModel = HomeViewModel(
            nowProvider: { saturday },
            defaults: makeIsolatedDefaults()
        )

        viewModel.serviceDay = .otherWeekday

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        #expect(calendar.component(.day, from: viewModel.selectedServiceDate) == 17)
        #expect(viewModel.selectedDayHasService)
        #expect(viewModel.serviceDayNotice == nil)
        // 先の日なので、残り時間や通知は出しません。
        #expect(!viewModel.isRealtimeContext)
    }

    @Test @MainActor
    func otherWeekdayIsAlwaysAServiceDay() {
        // 2026年8月14日は金曜日です。翌日は土曜ですが、
        // 「他の平日」は運行日だけを指すため運休にはなりません。
        let friday = makeTestDate(day: 14, hour: 18)
        let viewModel = HomeViewModel(
            nowProvider: { friday },
            defaults: makeIsolatedDefaults()
        )

        viewModel.serviceDay = .otherWeekday

        #expect(viewModel.selectedDayHasService)
        #expect(viewModel.serviceDayNotice == nil)
    }

    @Test @MainActor
    func lookingAtAnotherWeekdayHidesRealtimeInformation() {
        let wednesday = makeTestDate(hour: 8)
        let viewModel = HomeViewModel(
            nowProvider: { wednesday },
            defaults: makeIsolatedDefaults()
        )

        #expect(viewModel.isRealtimeContext)
        #expect(viewModel.resultSectionTitle == "つぎのバス")
        #expect(viewModel.notificationUnavailableReason == nil)

        viewModel.serviceDay = .otherWeekday

        #expect(!viewModel.isRealtimeContext)
        #expect(viewModel.resultSectionTitle == "平日ダイヤの便")
        #expect(viewModel.notificationUnavailableReason?.contains("運行当日") == true)
    }

    // MARK: - 運休日の扱い

    @Test @MainActor
    func weekendKeepsTheNoticeAndStillShowsWeekdayTimes() {
        let saturday = makeTestDate(day: 15, hour: 8)
        // 同梱ダイヤの運休判定を確かめるため、端末に保存されたAPIの時刻表は使いません。
        // 保存済みの時刻表があると、運休の理由が「運行ダイヤの設定」に変わってしまいます。
        let viewModel = HomeViewModel(
            nowProvider: { saturday },
            defaults: makeIsolatedDefaults(),
            timetableRepository: nil
        )
        viewModel.searchTime = saturday
        viewModel.performSearch()

        // 運休の案内は残したまま、平日ダイヤの検索結果は返します。
        #expect(viewModel.isServiceSuspended)
        #expect(viewModel.holidayMessage?.contains("土日") == true)
        #expect(!viewModel.searchResults.isEmpty)
        #expect(viewModel.searchResultDescription.contains("平日ダイヤ"))
    }

    @Test @MainActor
    func allStopsStaySelectableOnAWeekend() {
        let saturdayEvening = makeTestDate(day: 15, hour: 16, minute: 52)
        let viewModel = HomeViewModel(
            nowProvider: { saturdayEvening },
            defaults: makeIsolatedDefaults()
        )

        // 運休日は「本日の残り便」で候補を絞らないため、
        // 平日ダイヤを調べたい行き先をいつでも選べます。
        viewModel.selectOrigin(.mansion)
        #expect(viewModel.availableDestinations.contains(.yokado))

        viewModel.selectDestination(.yokado)
        #expect(viewModel.selectedRoute == .mansionToYokado)
        #expect(viewModel.routeAvailabilityMessage == nil)
    }

    @Test @MainActor
    func stopsStaySelectableAfterTheLastBusOfTheDay() {
        // 平日でも本日の運行がすべて終わったあとは、候補を絞りません。
        // 運行日は午前4時区切りのため、深夜便も終わった午前2時を使います。
        let afterLastBus = makeTestDate(hour: 2)
        let viewModel = HomeViewModel(
            nowProvider: { afterLastBus },
            defaults: makeIsolatedDefaults()
        )

        #expect(!viewModel.availableOrigins.isEmpty)
        viewModel.selectOrigin(.mansion)
        #expect(viewModel.availableDestinations.contains(.yokado))
    }

    @Test @MainActor
    func weekdaySearchIsNotMarkedAsSuspended() {
        let wednesday = makeTestDate(hour: 8)
        let viewModel = HomeViewModel(
            nowProvider: { wednesday },
            defaults: makeIsolatedDefaults()
        )
        viewModel.searchTime = wednesday
        viewModel.performSearch()

        #expect(!viewModel.isServiceSuspended)
        #expect(viewModel.holidayMessage == nil)
        #expect(!viewModel.searchResults.isEmpty)
    }

}

private struct StoredNotificationsEnvelope: Codable {
    let version: Int
    let notifications: [ScheduledBusNotification]
}

private func makeFutureScheduledNotification() -> ScheduledBusNotification {
    let departureDate = Date().addingTimeInterval(24 * 60 * 60)
    return ScheduledBusNotification(
        id: "bus_notification_test",
        busID: "test",
        originName: "海浜幕張駅",
        destinationName: "コロンブスシティ",
        stopSummary: nil,
        departure: "12:00",
        routeName: "test-route",
        departureDate: departureDate,
        notificationDate: departureDate.addingTimeInterval(-5 * 60),
        minutesBefore: 5
    )
}

/// テストごとに独立した保存領域を用意します。
/// 経路の好みを保存する処理があるため、テスト同士が干渉しないようにします。
private func makeIsolatedDefaults() -> UserDefaults {
    let suiteName = "BusTimeAppTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return defaults
}

/// テストで使う日時を作ります。既定の2026年8月12日は水曜日、15日は土曜日です。
private func makeTestDate(day: Int = 12, hour: Int, minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    return calendar.date(
        from: DateComponents(year: 2026, month: 8, day: day, hour: hour, minute: minute)
    )!
}

/// Live Activityの表示を確かめるための対象便です。
private func makeBusActivityAttributes(departureDate: Date) -> BusActivityAttributes {
    BusActivityAttributes(
        busID: "8:00-station",
        busDepartureTime: "8:00",
        busArrivalTime: "8:10",
        originName: "海浜幕張駅",
        destinationName: "コロンブスシティ",
        departureDate: departureDate,
        routeName: "海浜幕張駅 → コロンブスシティ"
    )
}

/// 天気の取得結果を差し替えるためのテスト用スタブです。
private final class StubWeatherService: WeatherFetching, @unchecked Sendable {
    var result: Result<SkyWeather, Error> = .success(.clear)
    private(set) var callCount = 0

    func fetchCurrentWeather() async throws -> SkyWeather {
        callCount += 1
        return try result.get()
    }
}


// MARK: - 色の測り方

/// 色を赤・緑・青と不透明度に分解します。
private func components(of color: Color, alpha: Double? = nil) -> (r: Double, g: Double, b: Double, a: Double) {
    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var opacity: CGFloat = 0
    UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &opacity)
    return (Double(red), Double(green), Double(blue), alpha ?? Double(opacity))
}

/// 半透明の色を下地に重ねた結果の色です。
private func blend(
    _ top: (r: Double, g: Double, b: Double, a: Double),
    over bottom: (r: Double, g: Double, b: Double, a: Double)
) -> (r: Double, g: Double, b: Double, a: Double) {
    (
        r: bottom.r + (top.r - bottom.r) * top.a,
        g: bottom.g + (top.g - bottom.g) * top.a,
        b: bottom.b + (top.b - bottom.b) * top.a,
        a: 1
    )
}

/// 2つの配色の空の色差です。
///
/// 上端と下端のそれぞれで色差を測り、平均を返します。
/// 背景の空はこの2色のあいだを段階的に塗り分けるため、両端を比べれば空全体の違いが分かります。
private func skyColorDifference(_ first: SkyPalette, _ second: SkyPalette) -> Double {
    let top = colorDifference(components(of: first.skyColor(at: 0)), components(of: second.skyColor(at: 0)))
    let bottom = colorDifference(components(of: first.skyColor(at: 1)), components(of: second.skyColor(at: 1)))
    return (top + bottom) / 2
}

/// CIELAB色空間での色差（ΔE*ab、CIE76）です。人の目に見える違いの大きさに近い値になります。
private func colorDifference(
    _ first: (r: Double, g: Double, b: Double, a: Double),
    _ second: (r: Double, g: Double, b: Double, a: Double)
) -> Double {
    let a = cieLab(first)
    let b = cieLab(second)
    return ((a.l - b.l) * (a.l - b.l) + (a.a - b.a) * (a.a - b.a) + (a.b - b.b) * (a.b - b.b)).squareRoot()
}

/// sRGBの色をCIELAB（D65白色点）へ変換します。
private func cieLab(_ color: (r: Double, g: Double, b: Double, a: Double)) -> (l: Double, a: Double, b: Double) {
    func linear(_ value: Double) -> Double {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    func f(_ value: Double) -> Double {
        let epsilon = pow(6.0 / 29.0, 3)
        return value > epsilon ? cbrt(value) : value / (3 * pow(6.0 / 29.0, 2)) + 4.0 / 29.0
    }
    let red = linear(color.r)
    let green = linear(color.g)
    let blue = linear(color.b)
    let x = (0.4124 * red + 0.3576 * green + 0.1805 * blue) / 0.95047
    let y = 0.2126 * red + 0.7152 * green + 0.0722 * blue
    let z = (0.0193 * red + 0.1192 * green + 0.9505 * blue) / 1.08883
    return (116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z)))
}

/// 色の鮮やかさ（HSVの彩度）です。0が灰色、1が最も鮮やかです。
private func saturation(_ color: (r: Double, g: Double, b: Double, a: Double)) -> Double {
    let highest = max(color.r, color.g, color.b)
    return highest > 0 ? (highest - min(color.r, color.g, color.b)) / highest : 0
}

/// WCAGの相対輝度です。
private func relativeLuminance(_ color: (r: Double, g: Double, b: Double, a: Double)) -> Double {
    func channel(_ value: Double) -> Double {
        value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel(color.r) + 0.7152 * channel(color.g) + 0.0722 * channel(color.b)
}

/// WCAGのコントラスト比です。1が同じ色、21が黒と白です。
private func contrastRatio(
    _ first: (r: Double, g: Double, b: Double, a: Double),
    _ second: (r: Double, g: Double, b: Double, a: Double)
) -> Double {
    let a = relativeLuminance(first)
    let b = relativeLuminance(second)
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
}

struct HomeTripSearchTests {
    private let calendar = AppCalendar.japan

    @Test func filtersByExactDayAndDeadline() throws {
        let day = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 8)))
        let now = day.addingTimeInterval(-86400)
        let buses = ["7:50", "8:00"].map {
            Bus(departure: $0, arrival: $0 == "7:50" ? "7:58" : "8:08", originName: "A", destinationName: "B")
        }
        var search = HomeTripSearch(day: day, time: day)
        let departure = try #require(search.results(at: now) { _ in buses }.first)
        #expect(departure.departure == day)
        #expect(BusNotificationTimeCalculator.notificationDate(
            for: departure.bus.departure, minutesBefore: 5, from: now,
            serviceDate: departure.bus.scheduledServiceDate
        )?.notificationDate == day.addingTimeInterval(-300))
        search.type = .arrival
        #expect(search.results(at: now) { _ in buses }.map(\.bus.departure) == ["7:50"])
        #expect(search.results(at: day) { _ in buses }.isEmpty)
    }

    @Test func nextMidnightBusRemainsVisibleBeforeMidnight() throws {
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 23, minute: 50)))
        let trips = HomeTripSearch().results(at: now) { day in
            calendar.isDate(day, inSameDayAs: now)
                ? [Bus(departure: "0:04", arrival: "0:11", originName: "A", destinationName: "B")] : []
        }
        let trip = try #require(trips.first)
        #expect(trip.departure == now.addingTimeInterval(840))
        #expect(trip.bus.canStartActivity(at: now))
        #expect(!trip.bus.canStartActivity(at: now.addingTimeInterval(-86400)))
    }

    @Test func midnightTripUsesPreviousServiceDay() throws {
        let date = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1)))
        #expect(BusServiceCalendar.isPublicHoliday(date))
        let search = HomeTripSearch(day: date, time: date)
        let trips = search.results(at: date) { service in
            service < date ? [Bus(departure: "0:04", arrival: "0:11", originName: "A", destinationName: "B")] : []
        }
        let trip = try #require(trips.first)
        #expect(trip.departure == date.addingTimeInterval(240))
        let service = try #require(trip.bus.scheduledServiceDate)
        #expect(service < date)
    }

    /// 平日だけ、指定した時刻に出る便がある時刻表です。
    private func outlook(at hour: Int, _ minute: Int, day: Int = 14, filter: TripFilter = .all,
                         search: HomeTripSearch = HomeTripSearch()) throws -> NextTripOutlook? {
        let now = try #require(calendar.date(from: DateComponents(
            year: 2026, month: 12, day: day, hour: hour, minute: minute)))
        return search.outlook(at: now, filter: filter) { date in
            guard BusServiceCalendar.isServiceDay(date, calendar: calendar) else { return [] }
            return [("6:03", "6:11"), ("10:00", "10:08"), ("10:15", "10:23"), ("12:00", "12:08"), ("0:13", "0:21")].map {
                Bus(departure: $0.0, arrival: $0.1, originName: "A", destinationName: "B")
            }
        }
    }

    @Test func outlookShowsTheWaitAndRemainingServices() throws {
        let soon = try #require(try outlook(at: 9, 50))
        #expect(soon.status == .followed(waitMinutes: 15, remaining: 4))
        #expect(soon.warning == nil)
        #expect(soon.details == [L10n.Outlook.wait(15), L10n.Outlook.remaining(4)])
        let longWait = try #require(try outlook(at: 10, 15))
        #expect(longWait.status == .followed(waitMinutes: 733, remaining: 2))
        #expect(longWait.details.first == L10n.Outlook.waitHours(12, 13))
    }

    @Test func outlookTreatsTheLateNightBusAsTheLastOne() throws {
        // 0:13発は前日の運行日の最終便です。同じ朝の始発を「次の便」に数えません。
        let last = try #require(try outlook(at: 0, 5, day: 15))
        #expect(last.status == .last)
        #expect(last.warning == L10n.Outlook.last)
        let ended = try #require(try outlook(at: 0, 30, day: 15))
        #expect(ended.status == .ended)
        #expect(ended.warning == L10n.Outlook.ended)
        #expect(ended.details.isEmpty)
        // 4時を過ぎると、その日の始発から数え直します。
        #expect(try outlook(at: 4, 0, day: 15)?.status == .followed(waitMinutes: 237, remaining: 5))
    }

    @Test func outlookIsQuietOnClosedDaysAndForChosenTimes() throws {
        let saturday = try #require(try outlook(at: 10, 0, day: 19))
        #expect(saturday.status == .noService)
        #expect(saturday.warning == nil)
        #expect(saturday.details.isEmpty)
        #expect(try outlook(at: 9, 50, search: HomeTripSearch(day: Date())) == nil)
        #expect(try outlook(at: 9, 50, search: HomeTripSearch(type: .arrival)) == nil)
        // 絞り込み中は、ほかの種類の便が残っていても「最終便」と言い切りません。
        let filtered = try #require(try outlook(at: 0, 5, day: 15, filter: .direct))
        #expect(filtered.status == .last)
        #expect(filtered.warning == nil)
        #expect(filtered.details.isEmpty)
    }
}

struct TripFilterTests {
    @Test func filtersBeforeRankingAndUsesSameDayDirectDuration() throws {
        let now = try #require(AppCalendar.japan.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 10)))
        let direct = ["10:01", "10:11", "10:21", "10:31"].map {
            Bus(departure: $0, arrival: String($0.dropLast()) + "8", originName: "A", destinationName: "B")
        }
        let shopping = Bus(stops: [
            BusStopTime(name: "A", time: "10:38"),
            BusStopTime(name: BusStop.yokado.rawValue, time: "10:46"),
            BusStopTime(name: "B", time: "10:53")
        ])
        let services = direct + [shopping]
        let trips = HomeTripSearch(day: now).results(at: now, filter: .shopping) { _ in services }
        #expect(trips.count == 1)
        let trip = try #require(trips.first)
        #expect(trip.bus.serviceTitle == L10n.TripKind.via)
        #expect(trip.fastestDirect == 7)
        #expect(trip.bus.durationMinutes == 15)
        #expect(trip.bus.serviceDescription(fastestDirect: trip.fastestDirect).contains(L10n.TripKind.extra(8)))
        let deadline = now.addingTimeInterval(3600)
        let earlier = HomeTripSearch(day: now, time: deadline, type: .arrival)
            .results(at: now, filter: .direct) { _ in services }
        #expect(earlier.map(\.bus.departure) == direct.reversed().map(\.departure))
    }

    @Test func shoppingServiceCanReachStationBeforeYokado() {
        let bus = RemoteTrip(id: "trip", routeId: "mansion-station", scheduleId: "weekday", stops: [
            RemoteStopTime(stopId: "mansion", name: "A", time: "10:30"),
            RemoteStopTime(stopId: "station", name: "B", time: "10:38")
        ], note: "お買い物便 ").bus
        #expect(bus.serviceTitle == L10n.TripKind.shopping)
        #expect(TripFilter.shopping.includes(bus))
        #expect(!TripFilter.direct.includes(bus))
        #expect(TripFilter.all.includes(bus))
        #expect(!BusRoute.yokadoToMansion.offersTripFilter)
        #expect(Bus(departure: "23:55", arrival: "0:03", originName: "A", destinationName: "B").durationMinutes == 8)
    }
}

// MARK: - 通知と時刻表・OSの登録状態の照合

/// iOSの通知センターの代わりです。登録された通知を覚えておきます。
@MainActor
private final class FakeNotificationCenter: BusNotificationCenter {
    var requests: [String: UNNotificationRequest] = [:]
    var status: UNAuthorizationStatus = .authorized
    var failsToAdd = false

    func authorizationStatus() async -> UNAuthorizationStatus { status }
    func requestAuthorization() async throws -> Bool { status == .authorized }
    func pendingIdentifiers() async -> Set<String> { Set(requests.keys) }
    func pendingCalendarDates() async -> [String: Date] {
        requests.compactMapValues { request in
            guard let trigger = request.trigger as? UNCalendarNotificationTrigger else { return nil }
            return AppCalendar.japan.date(from: trigger.dateComponents)
        }
    }
    func add(_ request: UNNotificationRequest) async throws {
        if failsToAdd { throw URLError(.unknown) }
        requests[request.identifier] = request
    }
    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        identifiers.forEach { requests[$0] = nil }
    }

    func fill(_ count: Int) {
        for index in 0..<count {
            let id = "other-\(index)"
            requests[id] = UNNotificationRequest(identifier: id, content: UNNotificationContent(), trigger: nil)
        }
    }
}

/// Live Activityの「1本あとの便へ」で選ぶ便と通知を確かめます。
@MainActor
struct LaterBusTests {
    private func date(_ hour: Int, _ minute: Int, day: Int = 16) -> Date {
        AppCalendar.japan.date(from: DateComponents(year: 2027, month: 6, day: day, hour: hour, minute: minute))!
    }

    /// 7時、8時、9時、23時と、翌0時10分に走る平日の時刻表です。
    private var snapshot: TimetableSnapshot {
        let trips = [("7:00", "7:08"), ("8:00", "8:08"), ("9:00", "9:08"), ("23:00", "23:08"), ("0:10", "0:18")]
        return TimetableSnapshot(
            schemaVersion: 1, routeId: "mansion-station", version: 1, updatedAt: "2027-06-01T00:00:00Z",
            schedules: [RemoteSchedule(id: "weekday", routeId: "mansion-station", kind: "weekday", serviceDate: nil,
                                       validFrom: nil, validUntil: nil, isSuspended: false, priority: 0)],
            buses: trips.map { departure, arrival in
                RemoteTrip(id: departure, routeId: "mansion-station", scheduleId: "weekday", stops: [
                    RemoteStopTime(stopId: "mansion", name: "コロンブスシティ", time: departure),
                    RemoteStopTime(stopId: "station", name: "海浜幕張駅", time: arrival)
                ], note: nil)
            }
        )
    }

    private func laterTrip(than departure: Date, at now: Date) -> BusSchedule.UpcomingBus? {
        BusControl.laterTrip(than: departure, on: .mansionToStation, at: now, snapshot: snapshot)
    }

    @Test func choosesTheBusAfterTheOneShowing() {
        #expect(laterTrip(than: date(7, 0), at: date(6, 50))?.departureDate == date(8, 0))
        // 乗り遅れたあとは、すでに出た便を飛ばします。
        #expect(laterTrip(than: date(7, 0), at: date(8, 5))?.departureDate == date(9, 0))
        // 深夜の便は、日付をまたいでも続きとして扱います。
        #expect(laterTrip(than: date(23, 0), at: date(22, 50))?.departureDate == date(0, 10, day: 17))
        // 8時間以内に次の便がなければ切り替えません。
        #expect(laterTrip(than: date(9, 0), at: date(8, 50)) == nil)
    }

    @Test func keepsTheReminderLeadWhenThereIsTime() {
        let now = date(7, 0)
        #expect(BusControl.reminderMinutes(previous: 15, departureDate: date(7, 30), now: now) == 15)
        #expect(BusControl.reminderMinutes(previous: 15, departureDate: date(7, 10), now: now) == 5)
        #expect(BusControl.reminderMinutes(previous: 5, departureDate: date(7, 4), now: now) == 1)
        #expect(BusControl.reminderMinutes(previous: nil, departureDate: date(7, 30), now: now) == 5)
        #expect(BusControl.reminderMinutes(previous: 5, departureDate: date(7, 1), now: now) == nil)
    }
}

@MainActor
struct NotificationSynchronizationTests {
    private let center = FakeNotificationCenter()
    private let defaults = makeIsolatedDefaults()
    private let calendar = AppCalendar.japan
    /// 必ず未来になる平日です。祝日データの範囲内の水曜日を使います。
    private let serviceDay = AppCalendar.japan.date(from: DateComponents(year: 2027, month: 6, day: 16, hour: 4))!

    private func trip(_ id: String, _ departure: String, _ arrival: String) -> RemoteTrip {
        RemoteTrip(id: id, routeId: "mansion-station", scheduleId: "weekday", stops: [
            RemoteStopTime(stopId: "mansion", name: "コロンブスシティ", time: departure),
            RemoteStopTime(stopId: "station", name: "海浜幕張駅", time: arrival)
        ], note: nil)
    }

    private func snapshots(_ trips: [RemoteTrip], suspended: Bool = false) -> [String: TimetableSnapshot] {
        var schedules = [RemoteSchedule(id: "weekday", routeId: "mansion-station", kind: "weekday", serviceDate: nil,
                                        validFrom: nil, validUntil: nil, isSuspended: false, priority: 0)]
        if suspended {
            schedules.append(RemoteSchedule(id: "closed", routeId: "mansion-station", kind: "special",
                                            serviceDate: "2027-06-16", validFrom: nil, validUntil: nil,
                                            isSuspended: true, priority: 10))
        }
        return ["mansion-station": TimetableSnapshot(schemaVersion: 1, routeId: "mansion-station", version: 1,
                                                      updatedAt: "2027-06-01T00:00:00Z", schedules: schedules, buses: trips)]
    }

    private func schedule(
        _ viewModel: NotificationViewModel, from snapshots: [String: TimetableSnapshot]
    ) async -> Result<ScheduledBusNotification, BusNotificationSchedulingError> {
        let bus = snapshots["mansion-station"]!.timetable(on: serviceDay)[0]
        return await withCheckedContinuation { continuation in
            viewModel.scheduleNotification(
                for: bus, routeName: BusRoute.mansionToStation.rawValue, minutesBefore: 10
            ) { continuation.resume(returning: $0) }
        }
    }

    private func date(_ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 6, day: 16, hour: hour, minute: minute))!
    }

    @Test func movedTripKeepsItsAlertAtTheNewTime() async throws {
        let viewModel = NotificationViewModel(center: center, defaults: defaults)
        let old = try await schedule(viewModel, from: snapshots([trip("a", "8:00", "8:08")])).get()

        // すぐ近くに別の便があっても、同じ便IDの便へ移します。
        await viewModel.synchronize(with: snapshots([trip("b", "8:02", "8:10"), trip("a", "8:05", "8:13")]))

        let moved = try #require(viewModel.scheduledNotifications.first)
        #expect(viewModel.scheduledNotifications.count == 1)
        #expect(moved.departureDate == date(8, 5))
        #expect(moved.notificationDate == date(7, 55))
        #expect(moved.minutesBefore == 10)
        #expect(moved.registrationID == old.registrationID)
        #expect(Set(center.requests.keys) == [moved.id])
        #expect(viewModel.timetableChangeMessage?.contains("8:05") == true)
        // 保存内容も新しい時刻になっています。
        #expect(NotificationViewModel(center: center, defaults: defaults).scheduledNotifications == [moved])
    }

    @Test func suspendedOrRemovedTripsLoseTheirAlerts() async throws {
        let original = snapshots([trip("a", "8:00", "8:08")])
        for updated in [snapshots([trip("a", "8:00", "8:08")], suspended: true), snapshots([trip("b", "8:02", "8:10")])] {
            let viewModel = NotificationViewModel(center: center, defaults: makeIsolatedDefaults())
            _ = try await schedule(viewModel, from: original).get()
            await viewModel.synchronize(with: updated)
            #expect(viewModel.scheduledNotifications.isEmpty)
            #expect(center.requests.isEmpty)
            #expect(viewModel.timetableChangeMessage?.contains("8:00") == true)
        }
    }

    @Test func unchangedOrUnknownTimetablesLeaveAlertsAlone() async throws {
        let original = snapshots([trip("a", "8:00", "8:08")])
        let viewModel = NotificationViewModel(center: center, defaults: defaults)
        let item = try await schedule(viewModel, from: original).get()

        await viewModel.synchronize(with: original)
        await viewModel.synchronize(with: [:])
        #expect(viewModel.scheduledNotifications == [item])
        #expect(viewModel.timetableChangeMessage == nil)

        // 到着時刻だけの変更は、鳴る時刻が変わらないためお知らせしません。
        await viewModel.synchronize(with: snapshots([trip("renamed", "8:00", "8:09")]))
        #expect(viewModel.scheduledNotifications.map(\.notificationDate) == [item.notificationDate])
        #expect(Set(center.requests.keys) == Set(viewModel.scheduledNotifications.map(\.id)))
        #expect(viewModel.timetableChangeMessage == nil)
    }

    // MARK: 運休の前日のお知らせ

    /// 2026年12月30日（水）から2027年1月3日（日）まで運休する時刻表です。
    private func newYearClosure() -> [String: TimetableSnapshot] {
        let days = ["2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03"]
        let schedules = ["weekday", "weekend", "holiday"].map {
            RemoteSchedule(id: $0, routeId: "mansion-station", kind: $0, serviceDate: nil, validFrom: nil,
                           validUntil: nil, isSuspended: $0 != "weekday", priority: 0)
        } + days.map {
            RemoteSchedule(id: $0, routeId: "mansion-station", kind: "special", serviceDate: $0, validFrom: nil,
                           validUntil: nil, isSuspended: true, priority: 10)
        }
        return ["mansion-station": TimetableSnapshot(schemaVersion: 1, routeId: "mansion-station", version: 1,
                                                      updatedAt: "2026-12-01T00:00:00Z", schedules: schedules, buses: [])]
    }

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test func closureIsAnnouncedOnlyOnItsEve() throws {
        let snapshots = newYearClosure()
        let eve = try #require(ClosurePeriodNotice.startingTomorrow(in: snapshots, now: day(2026, 12, 29, hour: 12)))
        #expect(eve == ClosurePeriodNotice(firstDay: day(2026, 12, 30), lastDay: day(2027, 1, 3)))
        #expect(eve.notificationDate == day(2026, 12, 29, hour: 21))
        // 前々日、運休中、毎週の土日の前日には出しません。
        for now in [day(2026, 12, 28), day(2026, 12, 30), day(2026, 12, 25, hour: 12)] {
            #expect(ClosurePeriodNotice.startingTomorrow(in: snapshots, now: now) == nil)
        }
        // 祝日の月曜へ続く土日は、金曜に知らせます。
        #expect(ClosurePeriodNotice.startingTomorrow(in: snapshots, now: day(2027, 1, 8))
            == ClosurePeriodNotice(firstDay: day(2027, 1, 9), lastDay: day(2027, 1, 11)))
        #expect(ClosurePeriodNotice.startingTomorrow(in: [:], now: day(2026, 12, 29)) == nil)
    }

    @Test func closureNoticesFollowTheSettingAndTimetable() async {
        let viewModel = NotificationViewModel(center: center, defaults: defaults)
        let now = day(2026, 12, 24, hour: 12)
        let newYear = "closure_notice_2026-12-30"
        await viewModel.synchronize(with: newYearClosure(), now: now)
        #expect(center.requests.isEmpty)

        await viewModel.setClosureNoticeEnabled(true, snapshots: newYearClosure(), now: now)
        #expect(Set(center.requests.keys) == [newYear, "closure_notice_2027-01-09", "closure_notice_2027-02-11"])
        #expect(NotificationViewModel(center: center, defaults: defaults).wantsClosureNotice)

        // 時刻表を読めないあいだは残し、運休が取り消されたら外します。
        await viewModel.synchronize(with: [:], now: now)
        #expect(center.requests[newYear] != nil)
        await viewModel.synchronize(with: snapshots([]), now: now)
        #expect(center.requests.isEmpty)

        await viewModel.synchronize(with: newYearClosure(), now: now)
        #expect(center.requests[newYear] != nil)
        await viewModel.setClosureNoticeEnabled(false, snapshots: newYearClosure(), now: now)
        #expect(center.requests.isEmpty)
    }

    // MARK: いつもの便

    /// 2026年12月24日（木）の正午です。年末年始の運休をはさんで確かめます。
    private var beforeNewYear: Date { day(2026, 12, 24, hour: 12) }

    private func closedNewYear(_ trips: [RemoteTrip]) -> [String: TimetableSnapshot] {
        let base = newYearClosure()["mansion-station"]!
        return ["mansion-station": TimetableSnapshot(
            schemaVersion: 1, routeId: base.routeId, version: 1, updatedAt: base.updatedAt,
            schedules: base.schedules, buses: trips
        )]
    }

    private func routineDays(_ viewModel: NotificationViewModel, _ count: Int) -> [String] {
        viewModel.routineAlerts.prefix(count).map { String($0.identifier.suffix(10)) }
    }

    @Test func routineAlertsSkipHolidaysAndClosures() async throws {
        let viewModel = NotificationViewModel(center: center, defaults: defaults, loadSnapshots: { [:] })
        let snapshots = closedNewYear([trip("a", "8:00", "8:08")])
        await viewModel.synchronize(with: snapshots, now: beforeNewYear)
        let bus = snapshots["mansion-station"]!.timetable(on: day(2026, 12, 25))[0]
        let route = BusRoute.mansionToStation.rawValue
        await viewModel.setRoutine(for: bus, routeName: route, minutesBefore: 10, now: beforeNewYear)

        // 土日、12月30日からの運休、1月11日の成人の日を飛ばします。
        #expect(routineDays(viewModel, 8) == [
            "2026-12-25", "2026-12-28", "2026-12-29", "2027-01-04",
            "2027-01-05", "2027-01-06", "2027-01-07", "2027-01-08"
        ])
        #expect(!viewModel.routineAlerts.contains { $0.identifier.hasSuffix("2027-01-11") })
        let first = try #require(viewModel.routineAlerts.first)
        #expect(first.notificationDate == calendar.date(byAdding: .minute, value: -10, to: day(2026, 12, 25, hour: 8)))
        #expect(Set(center.requests.keys) == Set(viewModel.routineAlerts.map(\.identifier)))
        // 途切れることは、登録した最後の1件でだけ伝えます。
        let reminders = viewModel.routineAlerts.filter {
            center.requests[$0.identifier]?.content.body.contains(L10n.Routine.lastAlert) == true
        }
        #expect(reminders == [try #require(viewModel.routineAlerts.last)])

        // 選び直すと時刻だけが変わり、保存した登録は次の起動でも残ります。
        await viewModel.setRoutine(for: bus, routeName: route, minutesBefore: 5, now: beforeNewYear)
        #expect(viewModel.routineNotices.map(\.minutesBefore) == [5])
        #expect(NotificationViewModel(center: center, defaults: defaults).routineNotices == viewModel.routineNotices)

        await viewModel.removeRoutine(viewModel.routineNotices[0], now: beforeNewYear)
        #expect(center.requests.isEmpty)
    }

    @Test func routineFollowsItsTripAndReportsWhenItDisappears() async throws {
        let viewModel = NotificationViewModel(center: center, defaults: defaults, loadSnapshots: { [:] })
        let original = snapshots([trip("a", "8:00", "8:08")])
        let now = date(6, 0)
        await viewModel.synchronize(with: original, now: now)
        let bus = original["mansion-station"]!.timetable(on: serviceDay)[0]
        await viewModel.setRoutine(
            for: bus, routeName: BusRoute.mansionToStation.rawValue, minutesBefore: 10, now: now
        )
        let identifiers = Set(center.requests.keys)

        // 時刻が変わっても、日付ごとに1件のままです。
        let updated = snapshots([trip("b", "8:02", "8:10"), trip("a", "8:05", "8:13")])
        await viewModel.synchronize(with: updated, now: now)
        #expect(viewModel.routineAlerts.first?.notificationDate == date(7, 55))
        #expect(Set(center.requests.keys) == identifiers)
        #expect(viewModel.timetableChangeMessage?.contains("8:05") == true)

        // 時刻表を読めないあいだは残します。
        viewModel.clearTimetableChangeMessage()
        await viewModel.synchronize(with: [:], now: now)
        #expect(Set(center.requests.keys) == identifiers)

        // 近い時刻の便があっても移さず、止めたことを一度だけ伝えます。
        let removed = snapshots([trip("b", "8:02", "8:10")])
        await viewModel.synchronize(with: removed, now: now)
        #expect(center.requests.isEmpty)
        #expect(viewModel.routineNotices.map(\.isMissing) == [true])
        #expect(viewModel.timetableChangeMessage != nil)
        viewModel.clearTimetableChangeMessage()
        await viewModel.synchronize(with: removed, now: now)
        #expect(viewModel.timetableChangeMessage == nil)
    }

    @Test func failedRoutineChangeReportsActualTimeUntilRetry() async throws {
        let original = snapshots([trip("a", "8:00", "8:08")])
        let model = NotificationViewModel(center: center, defaults: defaults, loadSnapshots: { original })
        let bus = original["mansion-station"]!.timetable(on: serviceDay)[0]
        let route = BusRoute.mansionToStation.rawValue
        let now = date(6, 0)
        await model.setRoutine(for: bus, routeName: route, minutesBefore: 5, now: now)
        let first = try #require(model.routineAlerts.first)
        center.failsToAdd = true
        await model.setRoutine(for: bus, routeName: route, minutesBefore: 10, now: now)
        #expect(model.routineAlerts.first?.notificationDate == date(7, 55))
        #expect(model.unconfirmedRoutineIDs == [first.noticeID])
        center.requests[first.identifier] = nil
        await model.synchronize(with: original, now: now)
        #expect(routineDays(model, 1) == ["2027-06-17"])

        center.failsToAdd = false
        await model.synchronize(with: original, now: now)
        #expect(model.routineAlerts.first?.notificationDate == date(7, 50))
        #expect(model.unconfirmedRoutineIDs.isEmpty)
    }

    @Test func oneOffAlertReplacesTheRoutineOnThatDayOnly() async throws {
        let viewModel = NotificationViewModel(center: center, defaults: defaults, loadSnapshots: { [:] })
        let original = snapshots([trip("a", "8:00", "8:08")])
        let now = date(6, 0)
        await viewModel.synchronize(with: original, now: now)
        let bus = original["mansion-station"]!.timetable(on: serviceDay)[0]
        await viewModel.setRoutine(
            for: bus, routeName: BusRoute.mansionToStation.rawValue, minutesBefore: 5, now: now
        )
        #expect(viewModel.routineAlerts.count == NotificationViewModel.maximumRoutineAlerts)
        #expect(routineDays(viewModel, 2) == ["2027-06-16", "2027-06-17"])

        let oneOff = try await schedule(viewModel, from: original).get()
        await viewModel.synchronize(with: original, now: now)
        #expect(routineDays(viewModel, 1) == ["2027-06-17"])
        #expect(center.requests[oneOff.id] != nil)
        #expect(viewModel.hasAlert(for: bus))

        viewModel.cancelNotification(for: oneOff)
        await viewModel.synchronize(with: original, now: now)
        #expect(routineDays(viewModel, 1) == ["2027-06-16"])
    }

    @Test func elapsedOneOffStillSuppressesRoutineUntilDeparture() async throws {
        let original = snapshots([trip("a", "8:00", "8:08")])
        let model = NotificationViewModel(center: center, defaults: defaults, loadSnapshots: { original })
        let bus = original["mansion-station"]!.timetable(on: serviceDay)[0]
        await model.setRoutine(
            for: bus, routeName: BusRoute.mansionToStation.rawValue, minutesBefore: 5, now: date(6, 0)
        )
        let today = try #require(model.routineAlerts.first?.identifier)
        let item = try await schedule(model, from: original).get()
        center.requests[item.id] = nil

        // 7:50の個別通知を受け取ってアプリを開いても、7:55の予約は復活しない。
        for minute in [51, 52] {
            let current = minute == 51 ? model : NotificationViewModel(center: center, defaults: defaults)
            let now = date(7, minute)
            current.refresh(now: now)
            await current.synchronize(with: original, now: now)
            #expect(current.scheduledNotifications.isEmpty)
            #expect(center.requests[today] == nil)
            #expect(routineDays(current, 1) == ["2027-06-17"])
        }
    }

    @Test func skippedRoutineStaysSilentOnThatDayOnly() async throws {
        let original = snapshots([trip("a", "8:00", "8:08"), trip("b", "8:20", "8:28")])
        let viewModel = NotificationViewModel(center: center, defaults: defaults, loadSnapshots: { original })
        let now = date(6, 0)
        await viewModel.synchronize(with: original, now: now)
        let bus = original["mansion-station"]!.timetable(on: serviceDay)[0]
        let route = BusRoute.mansionToStation.rawValue
        await viewModel.setRoutine(for: bus, routeName: route, minutesBefore: 5, now: now)
        let today = try #require(viewModel.routineAlerts.first?.identifier)
        #expect(center.requests[today] != nil)

        // 登録していない便を見送っても変わりません。
        await viewModel.skipRoutine(routeName: route, departure: "8:20", departureDate: date(8, 20), now: now)
        #expect(routineDays(viewModel, 1) == ["2027-06-16"])

        // 登録済みの通知を外し、次の運行日からは残します。便がなくなったとは伝えません。
        await viewModel.skipRoutine(routeName: route, departure: "8:00", departureDate: date(8, 0), now: now)
        #expect(center.requests[today] == nil)
        #expect(routineDays(viewModel, 1) == ["2027-06-17"])
        #expect(!viewModel.hasAlert(for: bus))
        #expect(viewModel.routineNotices.map(\.isMissing) == [false])
        #expect(viewModel.timetableChangeMessage == nil)

        // 個別の通知を取り消したあとや、起動し直したあとも鳴りません。
        let oneOff = try await schedule(viewModel, from: original).get()
        viewModel.cancelNotification(for: oneOff)
        await viewModel.synchronize(with: original, now: now)
        #expect(routineDays(viewModel, 1) == ["2027-06-17"])
        let relaunched = NotificationViewModel(center: center, defaults: defaults, loadSnapshots: { original })
        await relaunched.synchronize(with: original, now: now)
        #expect(routineDays(relaunched, 1) == ["2027-06-17"])

        // 登録し直すと、その日も鳴ります。
        await relaunched.setRoutine(for: bus, routeName: route, minutesBefore: 5, now: now)
        #expect(routineDays(relaunched, 1) == ["2027-06-16"])
    }

    @Test func fullNotificationCenterIsReported() async throws {
        let original = snapshots([trip("a", "8:00", "8:08")])
        let viewModel = NotificationViewModel(center: center, defaults: defaults)
        center.fill(NotificationViewModel.maximumPendingNotifications)
        #expect(await schedule(viewModel, from: original) == .failure(.limitReached))
        #expect(viewModel.scheduledNotifications.isEmpty)

        center.requests["other-0"] = nil
        _ = try await schedule(viewModel, from: original).get()
        // 上限ちょうどでも、同じ便の設定し直しはできます。
        _ = try await schedule(viewModel, from: original).get()
        #expect(center.requests.count == NotificationViewModel.maximumPendingNotifications)
    }

    @Test func listMatchesWhatTheSystemHasRegistered() async throws {
        let original = snapshots([trip("a", "8:00", "8:08")])
        let viewModel = NotificationViewModel(center: center, defaults: defaults)
        let item = try await schedule(viewModel, from: original).get()

        // OS側だけから消えた通知は戻し、OS側にだけ残る通知は外します。
        center.requests = [:]
        let orphan = BusNotificationIdentifier.value(for: "orphan")
        center.requests[orphan] = UNNotificationRequest(identifier: orphan, content: UNNotificationContent(), trigger: nil)
        center.fill(1)
        await viewModel.synchronize(with: original)
        #expect(Set(center.requests.keys) == [item.id, "other-0"])
        #expect(viewModel.scheduledNotifications == [item])

        // 許可がないあいだは一覧を消しません。
        center.requests = [:]
        center.status = .denied
        await viewModel.synchronize(with: original)
        #expect(viewModel.scheduledNotifications == [item])

        // 登録し直せなければ、一覧にも残さず伝えます。
        center.status = .authorized
        center.failsToAdd = true
        await viewModel.synchronize(with: original)
        #expect(viewModel.scheduledNotifications.isEmpty)
        #expect(viewModel.timetableChangeMessage != nil)
    }

    @Test func unreadableStorageDoesNotCancelSystemAlerts() async {
        defaults.set(Data("broken".utf8), forKey: "scheduledBusNotifications")
        let id = BusNotificationIdentifier.value(for: "kept")
        center.requests[id] = UNNotificationRequest(identifier: id, content: UNNotificationContent(), trigger: nil)
        let viewModel = NotificationViewModel(center: center, defaults: defaults)
        await viewModel.synchronize(with: [:])
        #expect(center.requests.keys.contains(id))
    }
}
