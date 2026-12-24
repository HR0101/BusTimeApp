//
//  BusTimeAppUITests.swift
//  BusTimeAppUITests
//
//  Created by hara ryuto   on 2025/06/13.
//

import XCTest
import UIKit

final class BusTimeAppUITests: XCTestCase {

    /// 文字サイズの指定です。iOSが受け付ける名前をそのまま使います。
    private enum ContentSize {
        static let standard = "UICTContentSizeCategoryLarge"
        static let largest = UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - 起動の共通処理

    /// 条件を明示してアプリを起動します。
    ///
    /// 端末の言語や文字サイズをそのまま使うと、実行する環境によって結果が変わります。
    /// テストでは日本語と指定の文字サイズに固定し、どこで動かしても同じ判定になるようにします。
    ///
    /// 背景も静止させます。動き続ける層があるとアプリが静止状態にならず、
    /// 画面の問い合わせが応答を待ち続けて時間切れになることがあるためです。
    @MainActor
    private func launchApp(
        contentSize: String = ContentSize.standard,
        language: String = "ja",
        locale: String = "ja_JP",
        now: String = "1786496400",
        weather: String = "clear",
        showTutorial: Bool = false,
        extraArguments: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(\(language))",
            "-AppleLocale", locale,
            "-UIPreferredContentSizeCategoryName", contentSize,
            "-SkyBackgroundStill",
            "-UITestNow", now,
            "-UITestResetState",
            "-forceWeather", weather,
            "-hasSeenTutorial", showTutorial ? "NO" : "YES",
            // 更新後の案内で画面が隠れないよう、見終えた状態にします。
            "-lastWhatsNewVersion", "99"
        ] + extraArguments
        app.launch()
        if !showTutorial { dismissTutorialIfNeeded(in: app) }
        return app
    }

    /// 初回起動時だけ出るチュートリアルを閉じます。
    @MainActor
    private func dismissTutorialIfNeeded(in app: XCUIApplication) {
        guard app.buttons["次へ"].waitForExistence(timeout: 3) else { return }

        while app.buttons["次へ"].exists {
            app.buttons["次へ"].tap()
        }
        if app.buttons["はじめる"].waitForExistence(timeout: 3) {
            app.buttons["はじめる"].tap()
        }
    }

    @MainActor
    func testTutorialPractice() {
        for size in [ContentSize.standard, ContentSize.largest] {
            let app = launchApp(contentSize: size, showTutorial: true)
            let next = app.buttons["次へ"]
            XCTAssertTrue(next.waitForExistence(timeout: 8))
            func capture(_ page: Int) {
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "Guide\(page)\(size == ContentSize.standard ? "Normal" : "Large")"
                shot.lifetime = .keepAlways
                add(shot)
            }
            capture(1)
            app.scrollViews["guide-page-0"].buttons["設定を開く"].tap()
            XCTAssertTrue(app.staticTexts["guide-toolbar-hint"].label.contains("お問い合わせ"))
            app.scrollViews["guide-page-0"].buttons["出発地と目的地を入れ替える"].tap()
            next.tap()
            let filter = app.scrollViews["guide-page-1"].buttons["trip-filter"]
            XCTAssertTrue(filter.waitForExistence(timeout: 5))
            capture(2)
            filter.tap()
            app.buttons["直行"].tap()
            XCTAssertEqual(filter.value as? String, "直行")
            next.tap()
            let reminder = app.buttons["guide-reminder"]
            XCTAssertTrue(reminder.waitForExistence(timeout: 5))
            capture(3)
            reminder.tap()
            app.buttons["5分前に通知"].tap()
            XCTAssertEqual(reminder.label, "5分前に通知")
            app.buttons["はじめる"].tap()
            XCTAssertTrue(app.buttons["trip-filter"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons["trip-filter"].value as? String, "すべて")
            app.terminate()
        }
    }

    // MARK: - 画面の切り替え

    @MainActor
    func testMainTabsSwitchBetweenHomeAndTimetable() throws {
        let app = launchApp()

        let timetableTab = app.buttons["時刻表タブ"]
        XCTAssertTrue(timetableTab.waitForExistence(timeout: 5))
        XCTAssertTrue(timetableTab.wait(for: \.isHittable, toEqual: true, timeout: 8))
        timetableTab.tap()

        XCTAssertTrue(app.staticTexts["時刻表"].waitForExistence(timeout: 10))
        let swap = app.buttons["出発地と目的地を入れ替える"]
        XCTAssertTrue(swap.waitForExistence(timeout: 5))
        XCTAssertTrue(swap.isHittable)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "GuideTimetable"
        shot.lifetime = .keepAlways
        add(shot)
        swap.tap()
        XCTAssertTrue(app.buttons["出発地、海浜幕張駅"].waitForExistence(timeout: 5))
        let reversed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "10:08発")).firstMatch
        XCTAssertTrue(reversed.waitForExistence(timeout: 5))
        app.buttons["ホームタブ"].tap()
        XCTAssertTrue(app.buttons["今日"].waitForExistence(timeout: 5))
        let times = app.descendants(matching: .any)["next-bus-times"]
        let parts = ["海浜幕張駅", "10:08", "コロンブスシティ", "10:16"]
        var remaining = times.label[...]
        for part in parts {
            guard let range = remaining.range(of: part) else {
                return XCTFail("発着地と時刻の順序が不正です。\(times.label)")
            }
            remaining = remaining[range.upperBound...]
        }
    }

    @MainActor
    func testEnglishTimeHasASpaceAndOpensTheSystemPicker() throws {
        let app = launchApp(language: "en", locale: "en_US", now: "1786528080")
        let time = app.buttons["search-time-picker"]
        XCTAssertTrue(time.waitForExistence(timeout: 5))
        XCTAssertEqual(time.value as? String, "6:48 PM")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Search-time-English-spacing"
        attachment.lifetime = .keepAlways
        add(attachment)
        // A fresh simulator can present the location prompt here. Dismissing it
        // changes the route card height, so resolve and tap the time button afterward.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let denyLocation = springboard.buttons.matching(NSPredicate(
            format: "label IN %@", ["Don’t Allow", "Don't Allow", "許可しない", "不允许"]
        )).firstMatch
        if denyLocation.waitForExistence(timeout: 2) { denyLocation.tap() }
        app.buttons["search-time-picker"].tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertTrue(time.isHittable)
    }

    @MainActor
    func testTimetableShowsNextServiceOnClosedDay() {
        let app = launchApp(now: "1784336400") // Saturday before Marine Day
        app.buttons["時刻表タブ"].tap()
        let today = app.buttons["今日"]
        XCTAssertTrue(app.buttons["明日"].waitForExistence(timeout: 8))
        XCTAssertTrue(today.waitForExistence(timeout: 8))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "NextServiceTimetable"
        shot.lifetime = .keepAlways
        add(shot)
        let cell = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "発、")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 5))
        app.buttons["明日"].tap()
        XCTAssertTrue(app.buttons["明日"].isSelected)
        today.tap()
        XCTAssertTrue(today.isSelected)
        let next = app.buttons["次の運行日を表示"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertFalse(cell.exists)
        next.tap()
        XCTAssertTrue(cell.waitForExistence(timeout: 5))
        cell.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "7月21日")).firstMatch
            .waitForExistence(timeout: 5))
    }

    @MainActor
    func testTimetableOpensNearTheNextBusAndPreservesManualScroll() throws {
        let app = launchApp(now: "1786537980") // 2026-08-12 21:33 JST
        app.buttons["時刻表タブ"].tap()
        let nextBus = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "21:39発")).firstMatch
        XCTAssertTrue(nextBus.waitForExistence(timeout: 5))
        XCTAssertTrue(nextBus.isHittable, "夜の次の便が初期表示内にありません")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Timetable-initial-scroll-night"
        attachment.lifetime = .keepAlways
        add(attachment)

        // 上のカードは動かず、日付の並びは触れると日付が変わるため、表の中の座標を指定して動かします。
        let tableTop = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let tableBottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        for _ in 0..<2 { tableTop.press(forDuration: 0.05, thenDragTo: tableBottom) }
        // 画面外の行は読み込まれなくなるので、いま見えている便を目印にします。
        XCTAssertFalse(nextBus.exists && nextBus.isHittable, "表がスクロールしていません")
        XCTAssertTrue(app.buttons["今日"].isSelected, "スクロールの操作で日付が変わりました")
        let visibleBus = try XCTUnwrap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "発、"))
            .allElementsBoundByIndex.first(where: \.isHittable))
        let landmark = app.buttons[visibleBus.label]
        app.buttons["ホームタブ"].tap()
        app.buttons["時刻表タブ"].tap()
        XCTAssertTrue(landmark.waitForExistence(timeout: 5))
        XCTAssertTrue(landmark.wait(for: \.isHittable, toEqual: true, timeout: 5), "手動でスクロールした位置が変わりました")
        XCTAssertFalse(nextBus.exists && nextBus.isHittable, "手動スクロール後に初期位置へ戻りました")

        app.buttons["出発地と目的地を入れ替える"].tap()
        let reversed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "21:55発")).firstMatch
        XCTAssertTrue(reversed.waitForExistence(timeout: 5))
        XCTAssertTrue(reversed.wait(for: \.isHittable, toEqual: true, timeout: 5), "経路を切り替えても次の便の時台へ移動しません")
    }

    @MainActor
    func testNextBusTimeAndNotificationAreVisibleWithoutScrolling() throws {
        let app = launchApp()
        let notify = app.buttons["この便を通知する"]
        XCTAssertTrue(notify.waitForExistence(timeout: 5))
        XCTAssertTrue(notify.isHittable, "起動直後に通知操作が隠れています")
        let departure = app.descendants(matching: .any)["next-bus-times"]
        XCTAssertTrue(departure.isHittable, "起動直後に発車時刻が隠れています")
        let tabBarTop = app.buttons["ホームタブ"].frame.minY
        XCTAssertLessThan(notify.frame.maxY, tabBarTop, "通知操作がタブバーと重なっています")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Home-primary-action-first-view"
        attachment.lifetime = .keepAlways
        add(attachment)
        notify.tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    private func focusEditor(_ editor: XCUIElement, in app: XCUIApplication) {
        // このボタンは本文にフォーカスがある間だけ表示される。
        let dismiss = app.buttons["キーボードを閉じる"]
        editor.tap()
        if !dismiss.waitForExistence(timeout: 5) {
            editor.tap()
        }
        XCTAssertTrue(dismiss.waitForExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor
    func testTimetableReportSubmitsInAppAndShowsReceipt() {
        let app = launchApp(now: "1786496400", extraArguments: ["-UITestInquiryMode", "success"])
        app.buttons["時刻表タブ"].tap()
        let bus = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "10:30発")).firstMatch
        XCTAssertTrue(bus.waitForExistence(timeout: 5))
        bus.tap()

        let report = app.buttons["時刻表の誤りを報告"]
        XCTAssertTrue(report.waitForExistence(timeout: 5))
        report.tap()

        let editor = app.textViews["inquiry-message-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["inquiry-trip-service-date"].label.contains("2026-08-12"))
        XCTAssertTrue(app.staticTexts["inquiry-trip-times"].label.contains("10:30"))

        let sendButton = app.buttons["送信する"]
        XCTAssertTrue(sendButton.exists)
        XCTAssertFalse(sendButton.isEnabled)

        focusEditor(editor, in: app)
        editor.typeText("10:35 departure")

        app.buttons["キーボードを閉じる"].tap()

        let copyButton = app.buttons["内容をコピー"]
        XCTAssertTrue(copyButton.waitForExistence(timeout: 5))
        copyButton.tap()
        XCTAssertTrue(app.buttons["内容をコピーしました"].exists)

        XCTAssertTrue(sendButton.isEnabled)
        sendButton.tap()

        XCTAssertTrue(app.staticTexts["送信しました"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["inquiry-receipt-id"].label.contains("inq_uitest_0001"))
        app.buttons["閉じる"].firstMatch.tap()
        XCTAssertTrue(report.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSettingsInquiryPreservesDraftWhenOffline() {
        let app = launchApp(now: "1786496400", extraArguments: ["-UITestInquiryMode", "offline"])
        app.buttons["設定を開く"].tap()

        let contactButton = app.buttons["ご意見・お問い合わせ"]
        var scrolls = 0
        while !contactButton.isHittable && scrolls < 6 {
            app.swipeUp()
            scrolls += 1
        }
        XCTAssertTrue(contactButton.waitForExistence(timeout: 5))
        contactButton.tap()

        let editor = app.textViews["inquiry-message-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        focusEditor(editor, in: app)
        editor.typeText("offline test draft")

        let sendButton = app.buttons["送信する"]
        var buttonScrolls = 0
        while !sendButton.isHittable && buttonScrolls < 4 {
            editor.swipeUp()
            buttonScrolls += 1
        }
        XCTAssertTrue(sendButton.isHittable)
        sendButton.tap()

        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "オフラインのため送信できませんでした")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue((editor.value as? String)?.contains("offline test draft") == true)

        app.navigationBars["お問い合わせ"].buttons["閉じる"].tap()
        XCTAssertTrue(contactButton.waitForExistence(timeout: 5))
    }

    @MainActor
    func testInquiryRemainsUsableAtLargestTextSize() {
        let app = launchApp(
            contentSize: ContentSize.largest,
            now: "1786496400",
            extraArguments: ["-UITestInquiryMode", "success"]
        )
        app.buttons["設定を開く"].tap()

        let contactButton = app.buttons["ご意見・お問い合わせ"]
        var scrolls = 0
        while !contactButton.isHittable && scrolls < 10 {
            app.swipeUp()
            scrolls += 1
        }
        XCTAssertTrue(contactButton.waitForExistence(timeout: 5))
        XCTAssertTrue(contactButton.isHittable)
        contactButton.tap()

        let editor = app.textViews["inquiry-message-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let keyboard = app.keyboards.firstMatch
        let dismissKeyboard = app.buttons["キーボードを閉じる"]

        // 負荷の高いシミュレーターでは、入力イベント送信後も読み上げ用の値が
        // 先頭の数文字だけのことがある。全文の反映を待ってから送信を検証する。
        let message = "large text"
        focusEditor(editor, in: app)
        editor.typeText(message)
        let entered = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", message),
            object: editor
        )
        XCTAssertEqual(XCTWaiter.wait(for: [entered], timeout: 15), .completed,
                       "本文が一致しません: \(String(describing: editor.value))")
        let sendButton = app.buttons["送信する"]
        XCTAssertTrue(sendButton.isHittable)
        dismissKeyboard.tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        focusEditor(editor, in: app)
        XCTAssertTrue(sendButton.isHittable)
        sendButton.tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        let confirmation = app.staticTexts["送信しました"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        XCTAssertTrue(confirmation.isHittable)
    }

    // MARK: - 文字サイズ

    /// 文字を最大にしても、主要な操作が画面から消えたり押せなくなったりしないことを確かめます。
    ///
    /// 文字が大きくなると枠から溢れて隠れることがあります。
    /// 見た目の崩れは目視でしか気づけないことが多いため、
    /// 少なくとも「そこにあって押せる」ことは自動で守ります。
    @MainActor
    func testKeyControlsRemainUsableAtLargestTextSize() throws {
        let app = launchApp(contentSize: ContentSize.largest)
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }

        capture("Largest-Route")
        // 大きな文字では1回のフリックでボタンを通り過ぎるため、位置を見て少しずつ動かす。
        func reveal(_ element: XCUIElement) {
            let scroll = app.scrollViews.firstMatch
            for _ in 0..<12 {
                if element.isHittable { return }
                if element.frame.midY < app.frame.midY {
                    scroll.swipeDown(velocity: .slow)
                } else {
                    scroll.swipeUp(velocity: .slow)
                }
            }
        }

        let today = app.buttons["今日"]
        XCTAssertTrue(today.waitForExistence(timeout: 5), "運行日の選択が見つかりません")
        reveal(today)
        XCTAssertTrue(today.isHittable, "スクロールしても運行日の選択が押せません")

        XCTAssertGreaterThan(today.frame.height, 75, "最大サイズが反映されていません")
        capture("Largest-Date")
        // 出発地と目的地の入れ替え
        let swap = app.buttons["出発地と目的地を入れ替える"]
        XCTAssertTrue(swap.exists, "入れ替えボタンが見つかりません")

        // タブ
        XCTAssertTrue(app.buttons["時刻表タブ"].isHittable, "時刻表タブが押せません")
        XCTAssertTrue(app.buttons["ホームタブ"].isHittable, "ホームタブが押せません")

        // 画面下に続く主要操作も、スクロールすれば全体が表示されて押せることを確認します。
        let notifyButton = app.buttons["この便を通知する"]
        XCTAssertTrue(notifyButton.waitForExistence(timeout: 5), "通知ボタンが見つかりません")
        reveal(notifyButton)
        XCTAssertTrue(notifyButton.isHittable, "通知ボタンが押せません")
        capture("Largest-Trip")
        notifyButton.tap()
        let reminder = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "5分前に通知")).firstMatch
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        reveal(reminder)
        capture("Largest-Reminder")
        XCTAssertTrue(reminder.isHittable)
        XCTAssertTrue(reminder.isEnabled)
    }

    @MainActor
    func testTripFilter() {
        let app = launchApp()
        let times = app.descendants(matching: .any)["next-bus-times"]
        XCTAssertTrue(times.label.contains("10:30"), times.label)
        let filter = app.buttons["trip-filter"]
        // タブを切り替える途中は、両方の画面のボタンが同時に見つかることがあります。
        func waitForSingleFilter() {
            let single = expectation(for: NSPredicate(format: "count == 1"),
                                     evaluatedWith: app.buttons.matching(identifier: "trip-filter"))
            wait(for: [single], timeout: 10)
        }
        func selectFilter(_ name: String) {
            waitForSingleFilter()
            XCTAssertTrue(filter.wait(for: \.isHittable, toEqual: true, timeout: 10))
            filter.tap()
            let option = app.buttons[name]
            XCTAssertTrue(option.wait(for: \.isHittable, toEqual: true, timeout: 10))
            option.tap()
        }
        selectFilter("直行")
        XCTAssertTrue(times.label.contains("11:00"), times.label)
        app.buttons["時刻表タブ"].tap()
        let shopping = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "10:30発")).firstMatch
        XCTAssertFalse(shopping.exists)
        for _ in 0..<5 where !filter.isHittable { app.scrollViews.firstMatch.swipeDown() }
        selectFilter("お買い物便")
        XCTAssertTrue(shopping.waitForExistence(timeout: 5))
        app.buttons["ホームタブ"].tap()
        XCTAssertTrue(times.label.contains("10:30"), times.label)
        waitForSingleFilter()
        XCTAssertEqual(filter.value as? String, "お買い物便")
        selectFilter("すべて")
        XCTAssertEqual(filter.value as? String, "すべて")
    }

    @MainActor
    func testDateAndArrivalRecommendation() {
        let app = launchApp(now: "1786488720")
        app.buttons["明日"].tap()
        let times = app.descendants(matching: .any)["next-bus-times"]
        XCTAssertTrue(times.label.contains("8:00"), times.label)
        app.buttons["到着"].tap()
        XCTAssertTrue(times.label.contains("7:58"), times.label)
        app.buttons["この便を通知する"].tap()
        let reminder = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "5分前に通知")).firstMatch
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        XCTAssertTrue(reminder.isEnabled)
    }

    /// 文字を最大にしても、時刻表のマスが押せることを確かめます。
    @MainActor
    func testTimetableCellsRemainTappableAtLargestTextSize() throws {
        let app = launchApp(contentSize: ContentSize.largest)

        app.buttons["時刻表タブ"].tap()

        // 時刻のマスは「◯◯発、◯◯着」という読み上げ文を持ちます。
        let cells = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "発、"))
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 5), "時刻のマスが見つかりません")
        // 次の便の時台まで自動で動くため、先頭のマスは画面の外にあることがあります。
        XCTAssertTrue(cells.allElementsBoundByIndex.contains(where: \.isHittable), "時刻のマスが押せません")
    }

    // MARK: - 読み上げ

    /// 主要な操作に読み上げ用の説明が付いていることを確かめます。
    @MainActor
    func testPrimaryControlsHaveAccessibilityLabels() throws {
        let app = launchApp()

        for label in ["設定した通知を確認", "設定を開く", "使い方を開く", "出発地と目的地を入れ替える"] {
            XCTAssertTrue(
                app.buttons[label].waitForExistence(timeout: 5),
                "\(label) の読み上げ説明が見つかりません"
            )
        }
    }

    /// Xcodeの自動監査で、ラベル・コントラスト・タップ領域などの退行を検出します。
    @MainActor
    func testAccessibilityAudit() throws {
        var app = launchApp(contentSize: ContentSize.largest)

        if #available(iOS 17.0, *) {
            var retryCount = 0
            while true {
                do {
                    try performAccessibilityAudit(in: app)
                    break
                } catch {
                    let auditError = error as NSError
                    guard auditError.domain == "com.apple.accessibilityAudit",
                          auditError.code == -902 else {
                        throw error
                    }
                    guard retryCount < 2 else {
                        throw XCTSkip(
                            "アクセシビリティ監査基盤が対象アプリを認識できませんでした: "
                                + auditError.localizedDescription
                        )
                    }
                    retryCount += 1
                    app.terminate()
                    app = launchApp(contentSize: ContentSize.largest)
                }
            }
        }
    }

    @available(iOS 17.0, *)
    @MainActor
    private func performAccessibilityAudit(in app: XCUIApplication) throws {
        // ScrollView端は下のハンドラで除外し、それ以外はXcodeの監査へ任せます。
        // Dynamic Typeだけは画面遷移を伴う専用テストで検証します。
        let auditTypes = XCUIAccessibilityAuditType.all.subtracting(.dynamicType)
        try app.performAccessibilityAudit(for: auditTypes) { issue in
            // iOS 18の監査は画面端で要素を特定できない問題を返すことがあります。
            // 画面中央の実要素は失敗させ、コントラストはUnit Testでも全配色を検証します。
            guard issue.auditType == .contrast
                || issue.auditType == .textClipped
                || issue.auditType == .hitRegion else {
                return false
            }
            if issue.element == nil { return true }
            guard let element = issue.element else { return false }
            let fullyVisibleFrame = app.frame.insetBy(dx: 0, dy: 44)
            if !fullyVisibleFrame.contains(element.frame) { return true }
            if issue.auditType == .hitRegion,
               ["ホームタブ", "時刻表タブ"].contains(element.label) {
                // SwiftUIが外側の大きなButtonではなく内部Labelを返します。
                // 実際のButtonは最大文字テストで押下可能性を別途検証しています。
                return true
            }
            if issue.auditType == .contrast {
                // 監査は描画された画素を拾うため、カードごしに風景が透けるこの画面では
                // 同じ内容でも実行ごとに判定が変わります（同一コミットで成功と失敗が出ました）。
                // コントラストは cardTextStaysReadableAtEveryHourAndSeason と
                // accentKeepsItsLabelReadable が、全時刻・全季節を計算で検証しています。
                // 取りこぼしのない方に任せ、ここでは扱いません。
                return true
            }
            guard issue.auditType == .textClipped else {
                return false
            }
            XCTFail(
                "\(issue.compactDescription): label=\(element.label), "
                    + "frame=\(String(describing: element.frame)), "
                    + issue.detailedDescription
            )
            return true
        }
    }

    /// 対応言語ごとに主要画面が起動し、タブ操作できることを確かめます。
    @MainActor
    func testSupportedLocalesAndCaptureSnapshots() throws {
        let scenarios = [
            (
                language: "ja",
                locale: "ja_JP",
                timetableTab: "時刻表タブ",
                title: "時刻表",
                swap: "出発地と目的地を入れ替える"
            ),
            (
                language: "en",
                locale: "en_US",
                timetableTab: "Timetable tab",
                title: "Timetable",
                swap: "Swap origin and destination"
            ),
            (
                language: "zh-Hans",
                locale: "zh_CN",
                timetableTab: "时刻表标签页",
                title: "时刻表",
                swap: "交换出发地和目的地"
            )
        ]

        for scenario in scenarios {
            let app = launchApp(language: scenario.language, locale: scenario.locale)
            let tab = app.buttons[scenario.timetableTab]
            XCTAssertTrue(tab.waitForExistence(timeout: 5), "\(scenario.language)のタブが見つかりません")
            XCTAssertTrue(tab.wait(for: \.isHittable, toEqual: true, timeout: 10))

            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "Home-\(scenario.language)"
            attachment.lifetime = .keepAlways
            add(attachment)

            tab.tap()
            XCTAssertTrue(
                app.staticTexts[scenario.title].waitForExistence(timeout: 5) && app.buttons[scenario.swap].isHittable,
                "\(scenario.language)の時刻表画面へ切り替わりません"
            )
            let timetableAttachment = XCTAttachment(screenshot: app.screenshot())
            timetableAttachment.name = "Timetable-\(scenario.language)"
            timetableAttachment.lifetime = .keepAlways
            add(timetableAttachment)
            app.terminate()
        }
    }

    /// 右から左へ読む言語環境でも、主要操作が欠けないことを確かめます。
    @MainActor
    func testRightToLeftLayoutKeepsPrimaryControlsUsable() throws {
        let app = launchApp(language: "ar", locale: "ar_SA")
        XCTAssertTrue(app.buttons["時刻表タブ"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["時刻表タブ"].isHittable)
    }

    @MainActor
    func testReminderExplainsWhenItsAlertTimeHasPassed() {
        let app = launchApp(now: "1786488720") // 2026-08-12 07:52 JST
        app.buttons["この便を通知する"].tap()

        let elapsed = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@ AND label CONTAINS %@",
            "10分前に通知", "通知時刻を過ぎています"
        )).firstMatch
        XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
        XCTAssertFalse(elapsed.isEnabled)

        let upcoming = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "5分前に通知")).firstMatch
        XCTAssertTrue(upcoming.exists)
        XCTAssertTrue(upcoming.isEnabled)
    }

    @MainActor
    func testNotificationCaptionsOnSnowyNight() {
        let app = launchApp(now: "1797847800", weather: "snow") // 2026-12-21 19:10 JST
        app.buttons["設定した通知を確認"].tap()
        XCTAssertTrue(app.staticTexts["設定されている通知はありません。"].waitForExistence(timeout: 5))
        let empty = XCTAttachment(screenshot: app.screenshot())
        empty.name = "SnowEmpty"
        empty.lifetime = .keepAlways
        add(empty)
        app.buttons["閉じる"].firstMatch.tap()
        app.buttons["この便を通知する"].tap()
        XCTAssertTrue(app.staticTexts["通常の通知"].waitForExistence(timeout: 5))
        app.swipeUp()
        let caveat = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "この通知は時刻表")).firstMatch
        XCTAssertTrue(caveat.isHittable)
        let options = XCTAttachment(screenshot: app.screenshot())
        options.name = "SnowOptions"
        options.lifetime = .keepAlways
        add(options)
    }
}
