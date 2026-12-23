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

    private let defaults: UserDefaults
    private var hasStarted = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func send(_ event: AppEvent) {
        switch event {
        case .launch:
            guard !hasStarted else { return }
            hasStarted = true

            if !defaults.bool(forKey: "hasSeenTutorial") {
                state = .tutorial
            } else {
                state = .dashboard
            }

        case .showTutorial:
            guard state == .dashboard else { return }
            state = .tutorial

        case .tutorialCompleted:
            defaults.set(true, forKey: "hasSeenTutorial")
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
    var isSettingsPresented: Bool { state == .settings }
    var isNotificationsPresented: Bool { state == .notifications }
    var isNotificationOptionsPresented: Bool { state == .notificationOptions }
    var isNotificationResultPresented: Bool { state == .notificationResult }
    var isLiveActivityErrorPresented: Bool { state == .liveActivityError }
}
