import Foundation

/// 画面に出る文言をまとめた入り口です。
///
/// 実際の文字は Localization/Localizable.xcstrings に置き、ここには意味の名前だけを残します。
/// 表示される言語は端末の設定に従います。日本語・英語・簡体字中国語を用意しています。
/// 停留所名などの固有名詞は現地の案内と一致させるため、日本語のままにしています。
///
/// このファイルはウィジェット拡張とも共有します。
/// String(localized:) は各バンドルのカタログを見るため、両方の成果物にカタログを含めています。
///
/// このファイルは Scripts/generate_l10n.py が作ります。直接編集しないでください。
public enum L10n {
  public enum TripKind {
    /// 表示する便の種類
    public static var label: String { String(localized: "tripKind.label") }
    /// すべて
    public static var all: String { String(localized: "tripKind.all") }
    /// 直行
    public static var direct: String { String(localized: "tripKind.direct") }
    /// お買い物便
    public static var shopping: String { String(localized: "tripKind.shopping") }
    /// ヨーカドー経由
    public static var via: String { String(localized: "tripKind.via") }
    /// 所要%d分
    public static func duration(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "tripKind.duration"), arg0)
    }
    /// 最短の直行便より＋%d分
    public static func extra(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "tripKind.extra"), arg0)
    }
    /// 条件に合う便がありません。「すべて」でほかの便を確認できます。
    public static var empty: String { String(localized: "tripKind.empty") }
  }

  public enum When {
    /// 明日
    public static var tomorrow: String { String(localized: "when.tomorrow") }
    /// 今に戻る
    public static var reset: String { String(localized: "when.reset") }
    /// 祝日
    public static var holiday: String { String(localized: "when.holiday") }
    /// この日は運休です
    public static var closed: String { String(localized: "when.closed") }
    /// おすすめの便
    public static var best: String { String(localized: "when.best") }
    /// 指定時刻ぴったり
    public static var onTime: String { String(localized: "when.onTime") }
    /// 指定の%d分前に到着
    public static func before(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "when.before"), arg0)
    }
    /// 指定の%d分後に出発
    public static func after(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "when.after"), arg0)
    }
    /// 指定時刻までに到着できる便はありません
    public static var noArrival: String { String(localized: "when.noArrival") }
    /// 指定時刻以降に出発する便はありません
    public static var noDeparture: String { String(localized: "when.noDeparture") }
    /// もう少し早い便
    public static var earlier: String { String(localized: "when.earlier") }
    /// いつのバス
    public static var title: String { String(localized: "when.title") }
    /// 今日
    public static var serviceDayToday: String { String(localized: "when.serviceDayToday") }
    /// 他の平日
    public static var serviceDayOtherWeekday: String { String(localized: "when.serviceDayOtherWeekday") }
    /// 出発
    public static var searchTypeDeparture: String { String(localized: "when.searchTypeDeparture") }
    /// 到着
    public static var searchTypeArrival: String { String(localized: "when.searchTypeArrival") }
    /// 出発する時刻から探す
    public static var searchTypeDepartureFull: String { String(localized: "when.searchTypeDepartureFull") }
    /// 到着したい時刻から探す
    public static var searchTypeArrivalFull: String { String(localized: "when.searchTypeArrivalFull") }
    /// この時刻以降に出発
    public static var departureTimeTitle: String { String(localized: "when.departureTimeTitle") }
    /// この時刻までに到着
    public static var arrivalTimeTitle: String { String(localized: "when.arrivalTimeTitle") }
    /// 出発の早い順
    public static var departureExplanation: String { String(localized: "when.departureExplanation") }
    /// 希望到着時刻に近い順
    public static var arrivalExplanation: String { String(localized: "when.arrivalExplanation") }
    /// 現在時刻
    public static var currentTime: String { String(localized: "when.currentTime") }
    /// 選択中の検索方法を変えずに現在時刻を入力します
    public static var currentTimeHint: String { String(localized: "when.currentTimeHint") }
    /// 今日
    public static var serviceDayTodayName: String { String(localized: "when.serviceDayTodayName") }
    /// 別の運行日
    public static var serviceDayOtherServiceName: String { String(localized: "when.serviceDayOtherServiceName") }
    /// 他の平日
    public static var serviceDayOtherWeekdayName: String { String(localized: "when.serviceDayOtherWeekdayName") }
  }

  public enum Outlook {
    /// 逃すと＋%d分待ち
    public static func wait(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "outlook.wait"), arg0)
    }
    /// 逃すと＋%1$d時間%2$d分待ち
    public static func waitHours(_ arg0: Int, _ arg1: Int) -> String {
      String.localizedStringWithFormat(String(localized: "outlook.waitHours"), arg0, arg1)
    }
    /// 本日残り%d本
    public static func remaining(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "outlook.remaining"), arg0)
    }
    /// 最終便です
    public static var last: String { String(localized: "outlook.last") }
    /// 最終便は出ました。表示は次の始発です
    public static var ended: String { String(localized: "outlook.ended") }
  }

  public enum Shortcut {
    /// 次のバスを調べる
    public static var nextBusTitle: String { String(localized: "shortcut.nextBusTitle") }
    /// 次に出るバスの時刻と、出発までの時間を答えます。
    public static var nextBusDescription: String { String(localized: "shortcut.nextBusDescription") }
    /// %@で次のバス
    public static func phrase(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "shortcut.phrase"), arg0)
    }
    /// %1$@は%2$@発、%3$@着です。%4$@。
    public static func answer(_ arg0: String, _ arg1: String, _ arg2: String, _ arg3: String) -> String {
      String.localizedStringWithFormat(String(localized: "shortcut.answer"), arg0, arg1, arg2, arg3)
    }
    /// 次に出るバスが見つかりませんでした。
    public static var noService: String { String(localized: "shortcut.noService") }
    /// 経路
    public static var routeParameter: String { String(localized: "shortcut.routeParameter") }
    /// 指定しないときは、アプリと同じ判断（自分で選んだ経路、なければ時間帯と前回の行き先）で決めます。
    public static var routeAutoDescription: String { String(localized: "shortcut.routeAutoDescription") }
    /// コロンブスシティ → 海浜幕張駅
    public static var routeMansionToStation: String { String(localized: "shortcut.routeMansionToStation") }
    /// 海浜幕張駅 → コロンブスシティ
    public static var routeStationToMansion: String { String(localized: "shortcut.routeStationToMansion") }
    /// コロンブスシティ → ヨーカドー前
    public static var routeMansionToYokado: String { String(localized: "shortcut.routeMansionToYokado") }
    /// 海浜幕張駅 → ヨーカドー前
    public static var routeStationToYokado: String { String(localized: "shortcut.routeStationToYokado") }
    /// ヨーカドー前 → コロンブスシティ
    public static var routeYokadoToMansion: String { String(localized: "shortcut.routeYokadoToMansion") }
    /// 通知のタイミング
    public static var leadTimeParameter: String { String(localized: "shortcut.leadTimeParameter") }
    /// 5分前
    public static var leadTimeFiveMinutes: String { String(localized: "shortcut.leadTimeFiveMinutes") }
    /// 10分前
    public static var leadTimeTenMinutes: String { String(localized: "shortcut.leadTimeTenMinutes") }
    /// 15分前
    public static var leadTimeFifteenMinutes: String { String(localized: "shortcut.leadTimeFifteenMinutes") }
    /// Live Activityも開始
    public static var liveActivityParameter: String { String(localized: "shortcut.liveActivityParameter") }
    /// 経路を指定して開く
    public static var openRouteTitle: String { String(localized: "shortcut.openRouteTitle") }
    /// 選んだ経路のホームをアプリで開きます。
    public static var openRouteDescription: String { String(localized: "shortcut.openRouteDescription") }
    /// 次の便の通知を設定
    public static var startAlertTitle: String { String(localized: "shortcut.startAlertTitle") }
    /// 選んだ経路の次の便に通知を設定します。Live Activityも一緒に開始できます。
    public static var startAlertDescription: String { String(localized: "shortcut.startAlertDescription") }
    /// %1$@の%2$@発の便に、%3$lld分前の通知を設定しました。
    public static func alertScheduled(_ arg0: String, _ arg1: String, _ arg2: Int) -> String {
      String.localizedStringWithFormat(String(localized: "shortcut.alertScheduled"), arg0, arg1, arg2)
    }
    /// この経路には、今日これから通知を設定できる便がありません。
    public static var noBusToAlert: String { String(localized: "shortcut.noBusToAlert") }
    /// アプリでの処理が完了しませんでした。アプリを開いて確認してください。
    public static var noResponse: String { String(localized: "shortcut.noResponse") }
  }

  public enum Common {
    /// 、
    public static var listSeparator: String { String(localized: "common.listSeparator") }
    /// 閉じる
    public static var close: String { String(localized: "common.close") }
    /// 完了
    public static var done: String { String(localized: "common.done") }
    /// OK
    public static var ok: String { String(localized: "common.ok") }
  }

  public enum Tab {
    /// ホーム
    public static var home: String { String(localized: "tab.home") }
    /// 時刻表
    public static var timetable: String { String(localized: "tab.timetable") }
    /// ホームタブ
    public static var homeAccessibility: String { String(localized: "tab.homeAccessibility") }
    /// 時刻表タブ
    public static var timetableAccessibility: String { String(localized: "tab.timetableAccessibility") }
  }

  public enum Home {
    /// 設定した通知を確認
    public static var notificationsButton: String { String(localized: "home.notificationsButton") }
    /// 設定を開く
    public static var settingsButton: String { String(localized: "home.settingsButton") }
    /// 使い方を開く
    public static var tutorialButton: String { String(localized: "home.tutorialButton") }
    /// バス時刻表
    public static var serviceName: String { String(localized: "home.serviceName") }
    /// コロンブスシティ
    public static var brandName: String { String(localized: "home.brandName") }
  }

  public enum Route {
    /// 出発地
    public static var originLabel: String { String(localized: "route.originLabel") }
    /// 目的地
    public static var destinationLabel: String { String(localized: "route.destinationLabel") }
    /// 変更するには二回タップします
    public static var menuHint: String { String(localized: "route.menuHint") }
    /// %1$@、%2$@
    public static func stopAccessibility(_ arg0: String, _ arg1: String) -> String {
      String.localizedStringWithFormat(String(localized: "route.stopAccessibility"), arg0, arg1)
    }
    /// 出発地と目的地を入れ替える
    public static var swapLabel: String { String(localized: "route.swapLabel") }
    /// 入れ替えます
    public static var swapHintAvailable: String { String(localized: "route.swapHintAvailable") }
    /// 逆向きの便は本日終了しているため使えません
    public static var swapHintUnavailable: String { String(localized: "route.swapHintUnavailable") }
    /// 現在地に合わせる
    public static var useCurrentLocation: String { String(localized: "route.useCurrentLocation") }
    /// 現在地を使うには、iPhoneの設定で位置情報を許可してください。
    public static var locationPermissionDenied: String { String(localized: "route.locationPermissionDenied") }
    /// 位置情報の設定を開く
    public static var openLocationSettings: String { String(localized: "route.openLocationSettings") }
    /// 現在地に合わせました：%1$@ → %2$@
    public static func adjustedForLocation(_ arg0: String, _ arg1: String) -> String {
      String.localizedStringWithFormat(String(localized: "route.adjustedForLocation"), arg0, arg1)
    }
    /// 現在地から自動で選びました
    public static var decisionAutomatic: String { String(localized: "route.decisionAutomatic") }
    /// 時間帯と前回の行き先から選びました
    public static var decisionTimeOfDay: String { String(localized: "route.decisionTimeOfDay") }
    /// 自分で選んだ経路です
    public static var decisionManual: String { String(localized: "route.decisionManual") }
    /// 便によってヨーカドー前を経由します
    public static var guidanceViaYokado: String { String(localized: "route.guidanceViaYokado") }
    /// 海浜幕張駅を経由してヨーカドー前へ向かいます
    public static var guidanceToYokado: String { String(localized: "route.guidanceToYokado") }
    /// 選択した出発地から目的地まで運行します
    public static var guidanceDefault: String { String(localized: "route.guidanceDefault") }
    /// ヨーカドー前から出発する本日の便は終了しました
    public static var yokadoDepartureEnded: String { String(localized: "route.yokadoDepartureEnded") }
    /// 現在地付近から出発する本日の便は終了しました
    public static var nearbyDepartureEnded: String { String(localized: "route.nearbyDepartureEnded") }
    /// ヨーカドー前へ向かう本日の便は終了したため、候補から外しました
    public static var yokadoRemoved: String { String(localized: "route.yokadoRemoved") }
    /// 本日のバスはすべて終了しました
    public static var allServicesEnded: String { String(localized: "route.allServicesEnded") }
  }

  public enum Result {
    /// つぎのバス
    public static var nextBus: String { String(localized: "result.nextBus") }
    /// 平日ダイヤの便
    public static var weekdayService: String { String(localized: "result.weekdayService") }
    /// このあとの便
    public static var followingTitle: String { String(localized: "result.followingTitle") }
    /// 計算中
    public static var calculating: String { String(localized: "result.calculating") }
    /// 出発済み
    public static var departed: String { String(localized: "result.departed") }
    /// まもなく出発
    public static var leavingSoon: String { String(localized: "result.leavingSoon") }
    /// あと
    public static var remainingPrefix: String { String(localized: "result.remainingPrefix") }
    /// 分
    public static var unitMinute: String { String(localized: "result.unitMinute") }
    /// 時間
    public static var unitHour: String { String(localized: "result.unitHour") }
    /// 発
    public static var departureSuffix: String { String(localized: "result.departureSuffix") }
    /// 着
    public static var arrivalSuffix: String { String(localized: "result.arrivalSuffix") }
    /// 残り時間を計算中
    public static var a11yCalculating: String { String(localized: "result.a11yCalculating") }
    /// この便は出発済みです
    public static var a11yDeparted: String { String(localized: "result.a11yDeparted") }
    /// まもなく出発します
    public static var a11yLeavingSoon: String { String(localized: "result.a11yLeavingSoon") }
    /// あと%lld分で出発します
    public static func a11yMinutes(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "result.a11yMinutes"), arg0)
    }
    /// あと%lld時間で出発します
    public static func a11yHours(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "result.a11yHours"), arg0)
    }
    /// あと%1$lld時間%2$lld分で出発します
    public static func a11yHoursMinutes(_ arg0: Int, _ arg1: Int) -> String {
      String.localizedStringWithFormat(String(localized: "result.a11yHoursMinutes"), arg0, arg1)
    }
    /// %1$@、%2$@発です
    public static func a11yScheduledDeparture(_ arg0: String, _ arg1: String) -> String {
      String.localizedStringWithFormat(String(localized: "result.a11yScheduledDeparture"), arg0, arg1)
    }
    /// %1$@発、%2$@着
    public static func a11yTimeRow(_ arg0: String, _ arg1: String) -> String {
      String.localizedStringWithFormat(String(localized: "result.a11yTimeRow"), arg0, arg1)
    }
    /// 通知を設定済み
    public static var notifyScheduled: String { String(localized: "result.notifyScheduled") }
    /// 通知の内容を変更できます
    public static var notifyScheduledHint: String { String(localized: "result.notifyScheduledHint") }
    /// この便を通知する
    public static var notify: String { String(localized: "result.notify") }
    /// 出発前に通知する方法を選びます
    public static var notifyHint: String { String(localized: "result.notifyHint") }
    /// %1$@発 %2$@着
    public static func rowLabel(_ arg0: String, _ arg1: String) -> String {
      String.localizedStringWithFormat(String(localized: "result.rowLabel"), arg0, arg1)
    }
    /// 、通知設定済み
    public static var rowLabelScheduled: String { String(localized: "result.rowLabelScheduled") }
    /// この便には通知を設定できません
    public static var rowHintCannotNotify: String { String(localized: "result.rowHintCannotNotify") }
    /// 条件に合うバスがありません
    public static var emptyTitle: String { String(localized: "result.emptyTitle") }
    /// 行き先または時刻を変えて検索してください
    public static var emptyMessage: String { String(localized: "result.emptyMessage") }
    /// 読み込みできませんでした
    public static var failedTitle: String { String(localized: "result.failedTitle") }
    /// 運行のお知らせ
    public static var serviceNoticeTitle: String { String(localized: "result.serviceNoticeTitle") }
    /// 平日のみ運行・時刻表は現地の案内を優先してください
    public static var footer: String { String(localized: "result.footer") }
    /// ひとつ前の便
    public static var earlierTitle: String { String(localized: "result.earlierTitle") }
  }

  public enum Search {
    /// 検索条件: まだ検索されていません
    public static var criteriaInitial: String { String(localized: "search.criteriaInitial") }
    /// 出発地・目的地と時刻を選んでください
    public static var resultInitial: String { String(localized: "search.resultInitial") }
    /// 条件に合う便がありません。時刻または目的地を変更してください
    public static var noResults: String { String(localized: "search.noResults") }
    /// 平日ダイヤの%lld便・本日は運休
    public static func resultCountSuspended(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "search.resultCountSuspended"), arg0)
    }
    /// %1$lld便・%2$@
    public static func resultCount(_ arg0: Int, _ arg1: String) -> String {
      String.localizedStringWithFormat(String(localized: "search.resultCount"), arg0, arg1)
    }
    /// %1$@ → %2$@｜%3$@までに到着
    public static func criteriaArrival(_ arg0: String, _ arg1: String, _ arg2: String) -> String {
      String.localizedStringWithFormat(String(localized: "search.criteriaArrival"), arg0, arg1, arg2)
    }
    /// 過去の指定時刻を現在時刻に合わせました
    public static var adjustedToCurrentTime: String { String(localized: "search.adjustedToCurrentTime") }
    /// %1$@ → %2$@｜%3$@以降に出発
    public static func criteriaDeparture(_ arg0: String, _ arg1: String, _ arg2: String) -> String {
      String.localizedStringWithFormat(String(localized: "search.criteriaDeparture"), arg0, arg1, arg2)
    }
    /// 選択された路線の時刻表を読み込めませんでした。
    public static var timetableLoadFailed: String { String(localized: "search.timetableLoadFailed") }
    /// %@到着・希望時刻までに到着
    public static func reasonArrival(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "search.reasonArrival"), arg0)
    }
    /// %@出発・指定時刻以降
    public static func reasonDeparture(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "search.reasonDeparture"), arg0)
    }
  }

  public enum Holiday {
    /// 運行ダイヤの設定
    public static var scheduleSuspension: String { String(localized: "holiday.scheduleSuspension") }
    /// 土日
    public static var weekend: String { String(localized: "holiday.weekend") }
    /// 祝日
    public static var publicHoliday: String { String(localized: "holiday.publicHoliday") }
    /// 本日は%@のため運休です。
    public static func message(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "holiday.message"), arg0)
    }
    /// 本日は%@のため運休です。以下は平日ダイヤの時刻です。
    public static func serviceDayNotice(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "holiday.serviceDayNotice"), arg0)
    }
    /// 明日はシャトルバスが運休です
    public static var noticeTitle: String { String(localized: "holiday.noticeTitle") }
    /// 明日%@は運休です
    public static func tomorrowClosed(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "holiday.tomorrowClosed"), arg0)
    }
    /// 明日%1$@から%2$@まで運休です
    public static func tomorrowClosedUntil(_ arg0: String, _ arg1: String) -> String {
      String.localizedStringWithFormat(String(localized: "holiday.tomorrowClosedUntil"), arg0, arg1)
    }
  }

  public enum Notify {
    /// 運休日のため通知は設定できません。平日になると設定できます
    public static var unavailableSuspended: String { String(localized: "notify.unavailableSuspended") }
    /// 他の平日の時刻のため、通知は運行当日に設定してください
    public static var unavailableOtherDay: String { String(localized: "notify.unavailableOtherDay") }
    /// 通知設定
    public static var resultTitle: String { String(localized: "notify.resultTitle") }
    /// 通知を設定しました。\n\n%1$@\n%2$@にお知らせします。%3$@\n\n※時刻表の予定です。遅延・運休は反映されません。
    public static func scheduledMessage(_ arg0: String, _ arg1: String, _ arg2: String) -> String {
      String.localizedStringWithFormat(String(localized: "notify.scheduledMessage"), arg0, arg1, arg2)
    }
    /// \nLive Activityも表示中です。
    public static var alsoLiveActivity: String { String(localized: "notify.alsoLiveActivity") }
    /// \n別の便をLive Activityで表示中のため、通常通知だけを設定しました。
    public static var onlyNormalNotification: String { String(localized: "notify.onlyNormalNotification") }
    /// \nLive Activityも開始しました。
    public static var liveActivityStarted: String { String(localized: "notify.liveActivityStarted") }
    /// \n通常通知は設定されましたが、Live Activityは開始できませんでした。
    public static var liveActivityFailed: String { String(localized: "notify.liveActivityFailed") }
    /// バスの時間をお知らせします
    public static var pushTitle: String { String(localized: "notify.pushTitle") }
    /// %1$@が、あと%2$lld分で出発します。\n※時刻表の予定です。遅延・運休は反映されません。
    public static func pushBody(_ arg0: String, _ arg1: Int) -> String {
      String.localizedStringWithFormat(String(localized: "notify.pushBody"), arg0, arg1)
    }
    /// 時刻表などの変更に合わせて、設定済みの通知を見直しました。\n\n%@
    public static func timetableChanged(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "notify.timetableChanged"), arg0)
    }
    /// %1$@：%2$@発に変更
    public static func movedByTimetable(_ arg0: String, _ arg1: String) -> String {
      String.localizedStringWithFormat(String(localized: "notify.movedByTimetable"), arg0, arg1)
    }
    /// %@：通知を取り消しました
    public static func cancelledByTimetable(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "notify.cancelledByTimetable"), arg0)
    }
    /// ほか%lld件
    public static func moreChanges(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "notify.moreChanges"), arg0)
    }
    /// %1$@発｜%2$@
    public static func busDescription(_ arg0: String, _ arg1: String) -> String {
      String.localizedStringWithFormat(String(localized: "notify.busDescription"), arg0, arg1)
    }
    /// %1$lld分前（%2$@）
    public static func minutesBefore(_ arg0: Int, _ arg1: String) -> String {
      String.localizedStringWithFormat(String(localized: "notify.minutesBefore"), arg0, arg1)
    }
    /// MdEjmm
    public static var dateFormat: String { String(localized: "notify.dateFormat") }
    /// 別の運行日の時刻のため、通知は運行当日に設定してください
    public static var unavailableOtherServiceDay: String { String(localized: "notify.unavailableOtherServiceDay") }
  }

  public enum Countdown {
    /// 出発済み
    public static var departed: String { String(localized: "countdown.departed") }
    /// まもなく出発
    public static var leavingSoon: String { String(localized: "countdown.leavingSoon") }
    /// あと%d時間
    public static func hours(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "countdown.hours"), arg0)
    }
    /// あと%1$d時間%2$d分
    public static func hoursMinutes(_ arg0: Int, _ arg1: Int) -> String {
      String.localizedStringWithFormat(String(localized: "countdown.hoursMinutes"), arg0, arg1)
    }
    /// あと%d分
    public static func minutes(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "countdown.minutes"), arg0)
    }
  }

  public enum BusControl {
    /// 操作を処理しています。
    public static var busy: String { String(localized: "busControl.busy") }
    /// 乗るバスを選ぶ
    public static var choose: String { String(localized: "busControl.choose") }
    /// 指定した便を開始・終了
    public static var quick: String { String(localized: "busControl.quick") }
    /// 行き先
    public static var direction: String { String(localized: "busControl.direction") }
    /// 駅行き
    public static var station: String { String(localized: "busControl.station") }
    /// マンション行き
    public static var mansion: String { String(localized: "busControl.mansion") }
    /// 乗る便
    public static var order: String { String(localized: "busControl.order") }
    /// 次の便
    public static var first: String { String(localized: "busControl.first") }
    /// 次の次の便
    public static var second: String { String(localized: "busControl.second") }
    /// 行き先を設定し、タップするたびに乗る便を選べます。
    public static var description: String { String(localized: "busControl.description") }
    /// さらに先の便を見る
    public static var more: String { String(localized: "busControl.more") }
    /// 行き先と乗る便を設定し、タップでLive Activityと通知を開始します。
    public static var quickHelp: String { String(localized: "busControl.quickHelp") }
    /// 指定した便を開始できません。発車まで1分を超え、60分以内の便が対象です。
    public static var presetUnavailable: String { String(localized: "busControl.presetUnavailable") }
    /// 発車まで1分超・8時間未満の便がありません。
    public static var empty: String { String(localized: "busControl.empty") }
    /// この操作で追加した通知も取り消します。以前からの通知は残ります。
    public static var stopHelp: String { String(localized: "busControl.stopHelp") }
    /// 表示を終了
    public static var stop: String { String(localized: "busControl.stop") }
    /// 1本あとの便へ
    public static var later: String { String(localized: "busControl.later") }
    /// Live Activityを終了しました。
    public static var stopped: String { String(localized: "busControl.stopped") }
    /// 便が変更されました。もう一度選んでください。
    public static var changed: String { String(localized: "busControl.changed") }
  }

  public enum LiveActivity {
    /// 別の便のLive Activityを表示中です。先に「設定した通知」から表示を終了してください。
    public static var otherBusShowing: String { String(localized: "liveActivity.otherBusShowing") }
    /// Live Activityを開始できません。iPhoneの設定で、BusTimeのLive Activityを許可してください。
    public static var notPermitted: String { String(localized: "liveActivity.notPermitted") }
    /// この便はすでにLive Activityで表示中です。
    public static var alreadyShowing: String { String(localized: "liveActivity.alreadyShowing") }
    /// 出発時刻を確認できないため、Live Activityを開始できません。
    public static var noDepartureTime: String { String(localized: "liveActivity.noDepartureTime") }
    /// この便はすでに出発しています。別の便を選んでください。
    public static var alreadyDeparted: String { String(localized: "liveActivity.alreadyDeparted") }
    /// Live Activityを開始できませんでした。iPhoneの設定を確認して、もう一度お試しください。
    public static var startFailed: String { String(localized: "liveActivity.startFailed") }
    /// Live Activityでエラーが発生しました。
    public static var genericError: String { String(localized: "liveActivity.genericError") }
    /// Live Activityエラー
    public static var errorTitle: String { String(localized: "liveActivity.errorTitle") }
    /// 設定を確認
    public static var openSettings: String { String(localized: "liveActivity.openSettings") }
  }

  public enum Permission {
    /// まだ確認していません
    public static var notDetermined: String { String(localized: "permission.notDetermined") }
    /// 通知は許可されています
    public static var authorized: String { String(localized: "permission.authorized") }
    /// 通知が許可されていません
    public static var denied: String { String(localized: "permission.denied") }
  }

  public enum ScheduleError {
    /// 通知が許可されていません。iPhoneの設定で「BusTime」の通知をオンにしてください。
    public static var notPermitted: String { String(localized: "scheduleError.notPermitted") }
    /// バスの出発時刻を確認できませんでした。別の便を選んでください。
    public static var noDeparture: String { String(localized: "scheduleError.noDeparture") }
    /// この便は通知時刻がすでに過ぎています。もう少し先の便を選んでください。
    public static var tooLate: String { String(localized: "scheduleError.tooLate") }
    /// 設定できる通知の上限（64件）に達しています。不要な通知を解除してから、もう一度お試しください。
    public static var limitReached: String { String(localized: "scheduleError.limitReached") }
    /// 通知を設定できませんでした。もう一度お試しください。
    public static var unknown: String { String(localized: "scheduleError.unknown") }
  }

  public enum Manage {
    /// 設定した通知
    public static var title: String { String(localized: "manage.title") }
    /// 通常の通知を受け取るには、iPhoneの通知許可が必要です。
    public static var permissionMessage: String { String(localized: "manage.permissionMessage") }
    /// 通知の設定を開く
    public static var openNotificationSettings: String { String(localized: "manage.openNotificationSettings") }
    /// ロック画面にバスの出発時間を表示しています。
    public static var liveActivityShowing: String { String(localized: "manage.liveActivityShowing") }
    /// Live Activityを終了
    public static var endLiveActivity: String { String(localized: "manage.endLiveActivity") }
    /// 表示中のLive Activityはありません。便を選ぶと開始できます。
    public static var noLiveActivity: String { String(localized: "manage.noLiveActivity") }
    /// 通常の通知
    public static var standardSection: String { String(localized: "manage.standardSection") }
    /// すべて解除
    public static var clearAll: String { String(localized: "manage.clearAll") }
    /// 設定されている通知はありません。
    public static var empty: String { String(localized: "manage.empty") }
    /// 通知：%@
    public static func notificationRow(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "manage.notificationRow"), arg0)
    }
    /// この通知を解除
    public static var cancelOne: String { String(localized: "manage.cancelOne") }
  }

  public enum Options {
    /// この便をお知らせ
    public static var title: String { String(localized: "options.title") }
    /// 対象のバス
    public static var targetSection: String { String(localized: "options.targetSection") }
    /// 途中停車：%@
    public static func intermediateStops(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "options.intermediateStops"), arg0)
    }
    /// この便の停留所：%@
    public static func tripStops(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "options.tripStops"), arg0)
    }
    /// 選択中の経路：%@
    public static func selectedRoute(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "options.selectedRoute"), arg0)
    }
    /// 通常の通知
    public static var standardSection: String { String(localized: "options.standardSection") }
    /// 現在の設定：%@
    public static func currentSetting(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "options.currentSetting"), arg0)
    }
    /// 同じ便の通知は1件だけ設定できます。選び直すと通知時刻が変更されます。
    public static var onlyOnePerBus: String { String(localized: "options.onlyOnePerBus") }
    /// 通知が許可されていません。
    public static var notPermitted: String { String(localized: "options.notPermitted") }
    /// iPhoneの設定で通知を許可する
    public static var allowInSettings: String { String(localized: "options.allowInSettings") }
    /// この通知は時刻表の予定時刻を基準にしています。遅延や運休は自動では反映されません。
    public static var timetableCaveat: String { String(localized: "options.timetableCaveat") }
    /// %lld分前に通知
    public static func minutesBefore(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "options.minutesBefore"), arg0)
    }
    /// 通知時刻：%@
    public static func notificationTime(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "options.notificationTime"), arg0)
    }
    /// この便では設定できません
    public static var notAvailable: String { String(localized: "options.notAvailable") }
    /// 通知時刻を過ぎています
    public static var notificationTimePassed: String { String(localized: "options.notificationTimePassed") }
    /// ロック画面やDynamic Islandで、出発までの時間を確認できます。
    public static var liveActivityDescription: String { String(localized: "options.liveActivityDescription") }
    /// この端末では利用できないか、iPhoneの設定でLive Activityがオフになっています。
    public static var liveActivityUnavailable: String { String(localized: "options.liveActivityUnavailable") }
    /// アプリの設定で自動表示がオフです。必要なときは下のボタンから開始できます。
    public static var autoStartOff: String { String(localized: "options.autoStartOff") }
    /// 設定済みの%lld分前通知も、そのまま届きます。
    public static func existingAlertKept(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "options.existingAlertKept"), arg0)
    }
    /// 通常の通知を設定すると、Live Activityも自動で開始します。下のボタンでは出発5分前、残り5分以下なら1分前に通知します。
    public static var autoStartDescription: String { String(localized: "options.autoStartDescription") }
    /// この便の表示を終了
    public static var endThisDisplay: String { String(localized: "options.endThisDisplay") }
    /// %lld分前通知とLive Activityを開始
    public static func startWithAlert(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "options.startWithAlert"), arg0)
    }
    /// Live Activityを開始（通知は継続）
    public static var startKeepingAlert: String { String(localized: "options.startKeepingAlert") }
    /// 別の便をLive Activityで表示中です。先に管理画面から終了してください。
    public static var otherBusShowing: String { String(localized: "options.otherBusShowing") }
  }

  public enum Routine {
    /// いつもの便
    public static var section: String { String(localized: "routine.section") }
    /// この便が走る平日に、毎回お知らせします。土日・祝日・運休日は鳴りません。
    public static var description: String { String(localized: "routine.description") }
    /// いつもの便に登録
    public static var register: String { String(localized: "routine.register") }
    /// 希望：%lld分前
    public static func requested(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "routine.requested"), arg0)
    }
    /// 登録済み：%lld分前
    public static func current(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "routine.current"), arg0)
    }
    /// 平日の%lld分前
    public static func rowTiming(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "routine.rowTiming"), arg0)
    }
    /// 次回のお知らせ：%@
    public static func next(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "routine.next"), arg0)
    }
    /// いつもの便の登録を解除
    public static var remove: String { String(localized: "routine.remove") }
    /// この便が時刻表に見つかりません。登録を解除して、別の便を選び直してください。
    public static var missing: String { String(localized: "routine.missing") }
    /// 通知をまだ登録できていません。通知の許可と、設定済みの通知の数を確認してください。
    public static var notRegistered: String { String(localized: "routine.notRegistered") }
    /// いつもの便は%lld件まで登録できます。追加するには、「設定した通知」で不要な便を解除してください。
    public static func limit(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "routine.limit"), arg0)
    }
    /// 一部の通知に設定を反映できませんでした。次回の通知時刻をご確認ください。
    public static var updateFailed: String { String(localized: "routine.updateFailed") }
    /// 先の日付の通知は、アプリを開いたときに追加します。
    public static var rolling: String { String(localized: "routine.rolling") }
    /// 続けて受け取るには、アプリを一度開いてください。
    public static var lastAlert: String { String(localized: "routine.lastAlert") }
    /// %@：時刻表に便が見つからないため、いつもの便のお知らせを止めました
    public static func stopped(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "routine.stopped"), arg0)
    }
  }

  public enum Timetable {
    /// 次の運行日を表示
    public static var nextService: String { String(localized: "timetable.nextService") }
    /// 今日に戻る
    public static var backToToday: String { String(localized: "timetable.backToToday") }
    /// この日は運休です
    public static var closed: String { String(localized: "timetable.closed") }
    /// 運休のため次の運行日を表示中
    public static var showingNext: String { String(localized: "timetable.showingNext") }
    /// 時刻表
    public static var title: String { String(localized: "timetable.title") }
    /// 本日の運行
    public static var serviceNoticeTitle: String { String(localized: "timetable.serviceNoticeTitle") }
    /// 時刻表がありません
    public static var emptyTitle: String { String(localized: "timetable.emptyTitle") }
    /// 上の経路カードで出発地と目的地を選び直してください
    public static var emptyMessage: String { String(localized: "timetable.emptyMessage") }
    /// %lld便
    public static func serviceCount(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "timetable.serviceCount"), arg0)
    }
    /// 時刻をタップすると通知できます
    public static var notificationHintTitle: String { String(localized: "timetable.notificationHintTitle") }
    /// %lld時台
    public static func hourAccessibility(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "timetable.hourAccessibility"), arg0)
    }
    /// 色のついた時刻は通知を設定済みです
    public static var legendScheduled: String { String(localized: "timetable.legendScheduled") }
    /// 取り消し線の時刻は出発済みです
    public static var legendDepartedMark: String { String(localized: "timetable.legendDepartedMark") }
    /// 点の付いた便はお買い物便や経由便です
    public static var legendNote: String { String(localized: "timetable.legendNote") }
    /// %1$@発、%2$@着
    public static func cellAccessibility(_ arg0: String, _ arg1: String) -> String {
      String.localizedStringWithFormat(String(localized: "timetable.cellAccessibility"), arg0, arg1)
    }
    /// 、通知設定済み
    public static var cellScheduled: String { String(localized: "timetable.cellScheduled") }
    /// 、出発済み
    public static var cellDeparted: String { String(localized: "timetable.cellDeparted") }
    /// 運休日のため通知は設定できません
    public static var cannotNotifyHint: String { String(localized: "timetable.cannotNotifyHint") }
    /// ベルの印が付いた時刻は通知を設定済みです
    public static var legendScheduledMark: String { String(localized: "timetable.legendScheduledMark") }
    /// 破線で囲まれた便は検索条件に合う便です
    public static var legendRecommendedMark: String { String(localized: "timetable.legendRecommendedMark") }
  }

  public enum Settings {
    /// プライバシーポリシー
    public static var privacyPolicy: String { String(localized: "settings.privacyPolicy") }
    /// 利用規約
    public static var termsOfUse: String { String(localized: "settings.termsOfUse") }
    /// ブラウザで開きます。本文は日本語です。
    public static var legalWebsiteNotice: String { String(localized: "settings.legalWebsiteNotice") }
    /// 設定
    public static var title: String { String(localized: "settings.title") }
    /// 見た目
    public static var appearanceSection: String { String(localized: "settings.appearanceSection") }
    /// 表示モード
    public static var appearanceMode: String { String(localized: "settings.appearanceMode") }
    /// 背景
    public static var backgroundStyle: String { String(localized: "settings.backgroundStyle") }
    /// ドット絵
    public static var backgroundPixel: String { String(localized: "settings.backgroundPixel") }
    /// シンプル
    public static var backgroundSimple: String { String(localized: "settings.backgroundSimple") }
    /// 時刻に合わせる
    public static var appearanceAutomatic: String { String(localized: "settings.appearanceAutomatic") }
    /// システム設定
    public static var appearanceSystem: String { String(localized: "settings.appearanceSystem") }
    /// ライト
    public static var appearanceLight: String { String(localized: "settings.appearanceLight") }
    /// ダーク
    public static var appearanceDark: String { String(localized: "settings.appearanceDark") }
    /// 天気データ提供：Open-Meteo
    public static var weatherAttribution: String { String(localized: "settings.weatherAttribution") }
    /// 天気は%@に更新しました
    public static func weatherUpdated(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "settings.weatherUpdated"), arg0)
    }
    /// 現在は更新できないため、%@に取得した天気を表示しています。
    public static func weatherCached(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "settings.weatherCached"), arg0)
    }
    /// 天気を取得できません。通信状態を確認すると自動で再試行します。
    public static var weatherUnavailable: String { String(localized: "settings.weatherUnavailable") }
    /// 朝
    public static var previewMorning: String { String(localized: "settings.previewMorning") }
    /// 昼
    public static var previewNoon: String { String(localized: "settings.previewNoon") }
    /// 夕
    public static var previewEvening: String { String(localized: "settings.previewEvening") }
    /// 夜
    public static var previewNight: String { String(localized: "settings.previewNight") }
    /// 朝、昼、夕方、夜の背景の見本
    public static var previewAccessibility: String { String(localized: "settings.previewAccessibility") }
    /// カードの濃さ
    public static var cardOpacitySection: String { String(localized: "settings.cardOpacitySection") }
    /// うすい
    public static var cardOpacityLight: String { String(localized: "settings.cardOpacityLight") }
    /// こい
    public static var cardOpacityDense: String { String(localized: "settings.cardOpacityDense") }
    /// バスのお知らせ
    public static var notificationsSection: String { String(localized: "settings.notificationsSection") }
    /// Live Activityを使う
    public static var liveActivityToggle: String { String(localized: "settings.liveActivityToggle") }
    /// ロック画面やDynamic Islandに残り時間を表示します。
    public static var liveActivityDescription: String { String(localized: "settings.liveActivityDescription") }
    /// 運休の前日に知らせる
    public static var closureNoticeToggle: String { String(localized: "settings.closureNoticeToggle") }
    /// 祝日や年末年始の前日21時に1回通知します。毎週の土日は対象外です。
    public static var closureNoticeDescription: String { String(localized: "settings.closureNoticeDescription") }
    /// サポート
    public static var supportSection: String { String(localized: "settings.supportSection") }
    /// ご意見・お問い合わせ
    public static var contactButton: String { String(localized: "settings.contactButton") }
  }

  public enum Tutorial {
    /// はじめに
    public static var section: String { String(localized: "tutorial.section") }
    /// 使い方を閉じる
    public static var closeAccessibility: String { String(localized: "tutorial.closeAccessibility") }
    /// はじめる
    public static var start: String { String(localized: "tutorial.start") }
    /// 次へ
    public static var next: String { String(localized: "tutorial.next") }
    /// 行き先を選ぶ
    public static var page1Title: String { String(localized: "tutorial.page1Title") }
    /// 停留所名をタップして出発地と目的地を選びます。帰りは右の上下矢印で入れ替えられます。
    public static var page1Description: String { String(localized: "tutorial.page1Description") }
    /// 乗りたい日時を選ぶ
    public static var page2Title: String { String(localized: "tutorial.page2Title") }
    /// 日付を選び、「出発」か「到着」を選んで、大きな時刻をタップします。
    public static var page2Description: String { String(localized: "tutorial.page2Description") }
    /// 出発前に通知を受け取る
    public static var page3Title: String { String(localized: "tutorial.page3Title") }
    /// 発着地と時刻を確認し、ベルのボタンで通知を設定します。ほかの便はベルのある行をタップします。
    public static var page3Description: String { String(localized: "tutorial.page3Description") }
    /// ここで試せます。設定は変わりません。
    public static var practice: String { String(localized: "tutorial.practice") }
    /// 右上は左から、通知一覧・設定・使い方です。押して試せます。
    public static var toolbar: String { String(localized: "tutorial.toolbar") }
    /// 予約した通知を確認したり、取り消したりできます。
    public static var bell: String { String(localized: "tutorial.bell") }
    /// 表示や通知の設定、お問い合わせはこちらです。
    public static var gear: String { String(localized: "tutorial.gear") }
    /// この使い方をいつでも見直せます。
    public static var help: String { String(localized: "tutorial.help") }
    /// 駅とマンションの間では「今に戻る」の隣で直行・お買い物便を絞り込めます。「すべて」で解除します。
    public static var filter: String { String(localized: "tutorial.filter") }
    /// 今日の現在時刻から探し直します。
    public static var reset: String { String(localized: "tutorial.reset") }
    /// 練習用の便です。通知は登録されません。
    public static var sample: String { String(localized: "tutorial.sample") }
    /// 出発の5・10・15分前から選べます。予約の確認はホーム右上のベルから。
    public static var alerts: String { String(localized: "tutorial.alerts") }
    /// 「時刻表」でも同じカードで経路を変えられます。選んだ経路はホームにも反映されます。
    public static var timetable: String { String(localized: "tutorial.timetable") }
  }

  public enum WhatsNew {
    /// バージョン%@の新機能
    public static func title(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "whatsNew.title"), arg0)
    }
    /// 使ってみる
    public static var start: String { String(localized: "whatsNew.start") }
    /// いつもの便を毎回お知らせ
    public static var routineTitle: String { String(localized: "whatsNew.routineTitle") }
    /// 平日の便をタップし、「いつもの便に登録」から何分前かを選びます。その便が走る平日だけ通知します。
    public static var routineUsage: String { String(localized: "whatsNew.routineUsage") }
    /// 乗り遅れたら、1本あとの便へ
    public static var laterTitle: String { String(localized: "whatsNew.laterTitle") }
    /// Live Activityの表示中に、ロック画面の「1本あとの便へ」を押します。Dynamic Islandでは長押しすると出ます。
    public static var laterUsage: String { String(localized: "whatsNew.laterUsage") }
    /// 運休を前日にお知らせ
    public static var closureTitle: String { String(localized: "whatsNew.closureTitle") }
    /// 設定の「運休の前日に知らせる」をオンにします。祝日や年末年始の前日21時に通知します。
    public static var closureUsage: String { String(localized: "whatsNew.closureUsage") }
    /// 雨が降りそうなときに一言
    public static var rainTitle: String { String(localized: "whatsNew.rainTitle") }
    /// 1時間以内に雨が降りそうなとき、ホームに表示します。設定はいりません。
    public static var rainUsage: String { String(localized: "whatsNew.rainUsage") }
    /// 背景を選べるように
    public static var backgroundTitle: String { String(localized: "whatsNew.backgroundTitle") }
    /// 設定の「見た目」にある「背景」で、「ドット絵」か「シンプル」を選びます。
    public static var backgroundUsage: String { String(localized: "whatsNew.backgroundUsage") }
  }

  public enum Weather {
    /// 1時間以内に雨が降りそうです。傘があると安心です。
    public static var rainSoon: String { String(localized: "weather.rainSoon") }
    /// 天気情報の取得先を組み立てられませんでした。
    public static var invalidURL: String { String(localized: "weather.invalidURL") }
    /// 天気情報を取得できませんでした。通信状態を確認してください。
    public static var requestFailed: String { String(localized: "weather.requestFailed") }
    /// 天気情報の形式を解釈できませんでした。
    public static var decodingFailed: String { String(localized: "weather.decodingFailed") }
  }

  public enum Remaining {
    /// 出発済み
    public static var departed: String { String(localized: "remaining.departed") }
    /// 1分未満
    public static var lessThanMinute: String { String(localized: "remaining.lessThanMinute") }
    /// %lld分
    public static func minutes(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "remaining.minutes"), arg0)
    }
    /// %lld時間
    public static func hours(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "remaining.hours"), arg0)
    }
    /// %1$lld時間%2$lld分
    public static func hoursMinutes(_ arg0: Int, _ arg1: Int) -> String {
      String.localizedStringWithFormat(String(localized: "remaining.hoursMinutes"), arg0, arg1)
    }
  }

  public enum Widget {
    /// 出発まで
    public static var untilDeparture: String { String(localized: "widget.untilDeparture") }
    /// 出発済
    public static var departedShort: String { String(localized: "widget.departedShort") }
    /// 次のバス
    public static var displayName: String { String(localized: "widget.displayName") }
    /// 次とその次のバスを表示します
    public static var description: String { String(localized: "widget.description") }
    /// 次
    public static var nextLabel: String { String(localized: "widget.nextLabel") }
    /// その次
    public static var followingLabel: String { String(localized: "widget.followingLabel") }
    /// 便が見つかりません
    public static var noService: String { String(localized: "widget.noService") }
  }

  public enum BusNote {
    /// お買い物便
    public static var shopping: String { String(localized: "busNote.shopping") }
    /// ヨーカドー経由
    public static var viaYokado: String { String(localized: "busNote.viaYokado") }
    /// 海浜幕張駅経由
    public static var viaStation: String { String(localized: "busNote.viaStation") }
  }

  public enum Sync {
    /// オフライン
    public static var offline: String { String(localized: "sync.offline") }
    /// 保存済みの時刻表を表示しています
    public static var savedTimetable: String { String(localized: "sync.savedTimetable") }
    /// 時刻表をまだ取得していません
    public static var noTimetable: String { String(localized: "sync.noTimetable") }
    /// データ更新: %@
    public static func publishedUpdateAt(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "sync.publishedUpdateAt"), arg0)
    }
    /// 掲示の改定日: %@
    public static func sourceRevisedOn(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "sync.sourceRevisedOn"), arg0)
    }
    /// データ更新:\n%@
    public static func publishedUpdateAtWrapped(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "sync.publishedUpdateAtWrapped"), arg0)
    }
    /// 掲示の改定日:\n%@
    public static func sourceRevisedOnWrapped(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "sync.sourceRevisedOnWrapped"), arg0)
    }
    /// アプリを開いて時刻表を取得してください
    public static var openAppToSync: String { String(localized: "sync.openAppToSync") }
    /// 時刻表を更新できませんでした
    public static var failed: String { String(localized: "sync.failed") }
    /// 時刻表を確認中…
    public static var updating: String { String(localized: "sync.updating") }
    /// 新しいダイヤに更新しました
    public static var updated: String { String(localized: "sync.updated") }
    /// 時刻表を取得しました
    public static var downloaded: String { String(localized: "sync.downloaded") }
    /// 確認しました。ダイヤの変更はありません
    public static var unchanged: String { String(localized: "sync.unchanged") }
    /// 最終更新: %@
    public static func lastUpdated(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "sync.lastUpdated"), arg0)
    }
    /// 最終更新:\n%@
    public static func lastUpdatedWrapped(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "sync.lastUpdatedWrapped"), arg0)
    }
    /// 最終確認: %@
    public static func verifiedAt(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "sync.verifiedAt"), arg0)
    }
    /// 時刻表を取得中
    public static var loadingTitle: String { String(localized: "sync.loadingTitle") }
    /// 時刻表がありません
    public static var emptyTitle: String { String(localized: "sync.emptyTitle") }
    /// 時刻表を取得できず、この端末にも保存されていません。通信状況を確認して再試行してください。
    public static var emptyMessage: String { String(localized: "sync.emptyMessage") }
    /// 再試行
    public static var retry: String { String(localized: "sync.retry") }
    /// 最後に時刻表を確認できてから3日以上たちました。通信できる場所で更新してください。
    public static var stale: String { String(localized: "sync.stale") }
    /// 時刻表を更新
    public static var refresh: String { String(localized: "sync.refresh") }
  }

  public enum Report {
    /// 時刻表の誤りを報告
    public static var title: String { String(localized: "report.title") }
    /// 経路：%@
    public static func route(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "report.route"), arg0)
    }
    /// この便の停留所：%@
    public static func tripStops(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "report.tripStops"), arg0)
    }
    /// 運行日（日本時間・午前4時区切り）：%@
    public static func serviceDate(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "report.serviceDate"), arg0)
    }
    /// 予定時刻（日本時間）：%@ 発 → %@ 着
    public static func tripTimes(_ arg0: String, _ arg1: String) -> String {
      String.localizedStringWithFormat(String(localized: "report.tripTimes"), arg0, arg1)
    }
    /// 誤りの内容：
    public static var details: String { String(localized: "report.details") }
    /// 気づいた点や正しい時刻を入力して送信してください。
    public static var editPrompt: String { String(localized: "report.editPrompt") }
    /// 内容をコピー
    public static var copy: String { String(localized: "report.copy") }
    /// 内容をコピーしました
    public static var copied: String { String(localized: "report.copied") }
  }

  public enum Inquiry {
    /// お問い合わせ
    public static var title: String { String(localized: "inquiry.title") }
    /// 対象の便
    public static var targetTripSection: String { String(localized: "inquiry.targetTripSection") }
    /// 問い合わせの種別
    public static var categorySection: String { String(localized: "inquiry.categorySection") }
    /// 時刻表の誤り
    public static var categoryTimetableError: String { String(localized: "inquiry.categoryTimetableError") }
    /// アプリの不具合
    public static var categoryBug: String { String(localized: "inquiry.categoryBug") }
    /// ご意見・ご要望
    public static var categoryFeedback: String { String(localized: "inquiry.categoryFeedback") }
    /// その他
    public static var categoryOther: String { String(localized: "inquiry.categoryOther") }
    /// 内容
    public static var messageSection: String { String(localized: "inquiry.messageSection") }
    /// お気づきの点やご要望をご記入ください。
    public static var generalPrompt: String { String(localized: "inquiry.generalPrompt") }
    /// お問い合わせ内容
    public static var messageLabel: String { String(localized: "inquiry.messageLabel") }
    /// %1$lld / %2$lld文字
    public static func characterCount(_ arg0: Int, _ arg1: Int) -> String {
      String.localizedStringWithFormat(String(localized: "inquiry.characterCount"), arg0, arg1)
    }
    /// %lld文字以内で入力してください。
    public static func tooLong(_ arg0: Int) -> String {
      String.localizedStringWithFormat(String(localized: "inquiry.tooLong"), arg0)
    }
    /// 内容は保存し、担当者にSlackとメールで通知します。個人情報は入力しないでください。返信はありません。
    public static var privacyNotice: String { String(localized: "inquiry.privacyNotice") }
    /// キーボードを閉じる
    public static var dismissKeyboard: String { String(localized: "inquiry.dismissKeyboard") }
    /// 送信する
    public static var send: String { String(localized: "inquiry.send") }
    /// 送信中…
    public static var sending: String { String(localized: "inquiry.sending") }
    /// 送信しました
    public static var sentTitle: String { String(localized: "inquiry.sentTitle") }
    /// ご報告・ご意見ありがとうございます。内容を確認して改善に活かします。
    public static var sentMessage: String { String(localized: "inquiry.sentMessage") }
    /// 受付番号：%@
    public static func receiptID(_ arg0: String) -> String {
      String.localizedStringWithFormat(String(localized: "inquiry.receiptID"), arg0)
    }
    /// オフラインのため送信できませんでした。入力内容は残っています。通信できる場所でやり直してください。
    public static var errorOffline: String { String(localized: "inquiry.errorOffline") }
    /// 短時間に送信が集中しています。1分ほど待ってからもう一度お試しください。
    public static var errorRateLimited: String { String(localized: "inquiry.errorRateLimited") }
    /// 入力内容の形式を確認してください。
    public static var errorInvalidInput: String { String(localized: "inquiry.errorInvalidInput") }
    /// ただいま送信を受け付けられませんでした。時間をおいて再度お試しください。
    public static var errorServer: String { String(localized: "inquiry.errorServer") }
    /// 送信先の接続設定が見つかりませんでした。
    public static var errorNotConfigured: String { String(localized: "inquiry.errorNotConfigured") }
  }

}