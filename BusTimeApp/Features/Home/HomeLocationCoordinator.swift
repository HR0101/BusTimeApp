import CoreLocation
import Foundation

/// `HomeViewModel` が利用する位置情報取得機能の抽象境界です。
/// 本番では `CLLocationManager` を使い、テストでは任意の権限状態・非同期callbackを差し替えられます。
@MainActor
protocol HomeLocationManaging: AnyObject {
    var delegate: CLLocationManagerDelegate? { get set }
    var desiredAccuracy: CLLocationAccuracy { get set }
    var authorizationStatus: CLAuthorizationStatus { get }
    func requestWhenInUseAuthorization()
    func requestLocation()
}

@MainActor
final class SystemHomeLocationService: HomeLocationManaging {
    private let manager = CLLocationManager()

    var delegate: CLLocationManagerDelegate? {
        get { manager.delegate }
        set { manager.delegate = newValue }
    }

    var desiredAccuracy: CLLocationAccuracy {
        get { manager.desiredAccuracy }
        set { manager.desiredAccuracy = newValue }
    }

    var authorizationStatus: CLAuthorizationStatus {
        manager.authorizationStatus
    }

    func requestWhenInUseAuthorization() {
        manager.requestWhenInUseAuthorization()
    }

    func requestLocation() {
        manager.requestLocation()
    }
}

/// 非隔離で呼ばれる `CLLocationManagerDelegate` の通知を `@MainActor` 上の `HomeViewModel` へ安全に橋渡しします。
/// 全ミュータブル状態（`viewModel` 弱参照およびテスト完了フック）への読み書きを `lock` で直列化して保護しています。
final class HomeLocationDelegateBridge: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private weak var viewModel: HomeViewModel?
    private var _onMainActorEventHandled: (@Sendable () -> Void)?

    /// テストで非同期ホップの完了を待ち合わせるためのフックです。
    var onMainActorEventHandled: (@Sendable () -> Void)? {
        get {
            lock.withLock { _onMainActorEventHandled }
        }
        set {
            lock.withLock { _onMainActorEventHandled = newValue }
        }
    }

    func bind(to viewModel: HomeViewModel) {
        lock.withLock {
            self.viewModel = viewModel
        }
    }

    private func currentTarget() -> (HomeViewModel?, (@Sendable () -> Void)?) {
        lock.withLock {
            (viewModel, _onMainActorEventHandled)
        }
    }

    private func forwardToMainActor(_ operation: @escaping @MainActor @Sendable (HomeViewModel) -> Void) {
        if Thread.isMainThread {
            let (target, callback) = currentTarget()
            MainActor.assumeIsolated {
                if let target {
                    operation(target)
                }
                callback?()
            }
        } else {
            Task { @MainActor [weak self] in
                guard let self else { return }
                let (target, callback) = self.currentTarget()
                if let target {
                    operation(target)
                }
                callback?()
            }
        }
    }

    func receiveAuthorizationChange(_ status: CLAuthorizationStatus) {
        forwardToMainActor { viewModel in
            viewModel.handleLocationAuthorizationChange(status)
        }
    }

    func receiveLocations(_ locations: [CLLocation]) {
        forwardToMainActor { viewModel in
            viewModel.handleUpdatedLocations(locations)
        }
    }

    func receiveError(_ error: any Error) {
        let description = error.localizedDescription
        forwardToMainActor { viewModel in
            viewModel.handleLocationFailure(description)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        receiveAuthorizationChange(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        receiveLocations(locations)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        receiveError(error)
    }
}
