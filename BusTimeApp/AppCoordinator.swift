import Foundation
import Combine

/// アプリ全体で発生するイベントです。
/// Viewは状態を直接変更せず、Coordinatorへイベントを送ります。
enum AppEvent {
    case launch
    case showTutorial
    case tutorialCompleted
    case showSettings
    case showNotifications
    case selectBus(Bus, report: TimetableTripReport? = nil)
    case notificationScheduled(String)
    case liveActivityFailed(String)
    case dismiss
    /// SwiftUIが、指定した画面を閉じたと知らせてきました。
    case dismissed(AppState)
    case clearError
}

/// アプリの画面・モーダル状態を表す有限状態機械です。
enum AppState: Equatable {
    case dashboard
    case tutorial
    case whatsNew
    case settings
    case notifications
    case notificationOptions
    case notificationResult
    case liveActivityError
}

/// 画面遷移とアプリ横断状態を一元管理するCoordinatorです。
///
/// 画面側は `state` を描画し、ユーザー操作は `send(_:)` にイベントとして
/// 送ります。これにより、sheetやconfirmationDialogの表示状態がView内に
/// 分散しません。
@MainActor
final class AppCoordinator: ObservableObject {
    @Published private(set) var state: AppState = .dashboard
    @Published private(set) var selectedBus: Bus?
    @Published private(set) var selectedTripReport: TimetableTripReport?
    @Published private(set) var notificationMessage: String?
    @Published private(set) var liveActivityErrorMessage: String?

    /// 新機能の案内を用意した版です。次の案内を作るときは、案内の内容と一緒に更新します。
    static let whatsNewVersion = "1.3"
    private static let seenWhatsNewKey = "lastWhatsNewVersion"

    private let defaults: UserDefaults
    private let appVersion: String
    private var hasStarted = false

    init(
        defaults: UserDefaults = .standard,
        appVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    ) {
        self.defaults = defaults
        self.appVersion = appVersion
    }

    /// 案内を用意した版以降で、まだ案内を閉じていないかどうかです。
    private var shouldShowWhatsNew: Bool {
        let seen = defaults.string(forKey: Self.seenWhatsNewKey) ?? ""
        return Self.isAtLeastWhatsNewVersion(appVersion) && !Self.isAtLeastWhatsNewVersion(seen)
    }

    private static func isAtLeastWhatsNewVersion(_ version: String) -> Bool {
        version.compare(whatsNewVersion, options: .numeric) != .orderedAscending
    }

    private func markWhatsNewSeen() {
        // 古い版で使い方を見終えた人にも、更新後の案内を出せるように残します。
        guard Self.isAtLeastWhatsNewVersion(appVersion) else { return }
        defaults.set(Self.whatsNewVersion, forKey: Self.seenWhatsNewKey)
    }

    func send(_ event: AppEvent) {
        switch event {
        case .launch:
            guard !hasStarted else { return }
            hasStarted = true

            if !defaults.bool(forKey: "hasSeenTutorial") {
                state = .tutorial
            } else {
                state = shouldShowWhatsNew ? .whatsNew : .dashboard
            }

        case .showTutorial:
            guard state == .dashboard else { return }
            state = .tutorial

        case .tutorialCompleted:
            defaults.set(true, forKey: "hasSeenTutorial")
            // 初めて使う人には、使い方に続けて新機能まで案内しません。
            markWhatsNewSeen()
            state = .dashboard

        case .showSettings:
            guard state == .dashboard else { return }
            state = .settings

        case .showNotifications:
            guard state == .dashboard else { return }
            state = .notifications

        case let .selectBus(bus, report):
            guard state == .dashboard else { return }
            selectedBus = bus
            selectedTripReport = report
            state = .notificationOptions

        case let .notificationScheduled(message):
            notificationMessage = message
            state = .notificationResult

        case let .liveActivityFailed(message):
            liveActivityErrorMessage = message
            state = .liveActivityError

        case .dismiss:
            // 閉じ方によらず、一度見た案内は次から出しません。
            if state == .whatsNew { markWhatsNewSeen() }
            selectedBus = nil
            selectedTripReport = nil
            state = .dashboard

        case let .dismissed(screen):
            // 次の画面へ移ったあとに届いた知らせで、新しい画面まで閉じないようにします。
            guard state == screen else { return }
            send(.dismiss)

        case .clearError:
            notificationMessage = nil
            liveActivityErrorMessage = nil
            selectedBus = nil
            selectedTripReport = nil
            state = .dashboard
        }
    }

    var isTutorialPresented: Bool { state == .tutorial }
    var isWhatsNewPresented: Bool { state == .whatsNew }
    var isSettingsPresented: Bool { state == .settings }
    var isNotificationsPresented: Bool { state == .notifications }
    var isNotificationOptionsPresented: Bool { state == .notificationOptions }
    var isNotificationResultPresented: Bool { state == .notificationResult }
    var isLiveActivityErrorPresented: Bool { state == .liveActivityError }
}
