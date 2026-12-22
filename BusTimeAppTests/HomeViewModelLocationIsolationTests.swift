import CoreLocation
import Foundation
import Testing
@testable import BusTimeApp

@MainActor
private final class MockHomeLocationService: HomeLocationManaging {
    weak var delegate: CLLocationManagerDelegate?
    var desiredAccuracy: CLLocationAccuracy = kCLLocationAccuracyBest
    var authorizationStatus: CLAuthorizationStatus
    private(set) var authorizationRequestCount = 0
    private(set) var locationRequestCount = 0

    init(authorizationStatus: CLAuthorizationStatus = .notDetermined) {
        self.authorizationStatus = authorizationStatus
    }

    func requestWhenInUseAuthorization() {
        authorizationRequestCount += 1
    }

    func requestLocation() {
        locationRequestCount += 1
    }
}

struct HomeViewModelLocationIsolationTests {
    private let calendar = AppCalendar.japan

    private func makeIsolatedDefaults() -> UserDefaults {
        let suiteName = "HomeLocationIsolationTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private func makeWeekdayDate(hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: hour, minute: minute))!
    }

    private func makeLocation(latitude: Double, longitude: Double, timestamp: Date, accuracy: Double = 25) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            altitude: 0,
            horizontalAccuracy: accuracy,
            verticalAccuracy: 10,
            timestamp: timestamp
        )
    }

    @Test @MainActor
    func backgroundDelegateAuthorizationAndLocationCallbacksBridgeToMainActor() async {
        let now = makeWeekdayDate(hour: 9)
        let mockService = MockHomeLocationService(authorizationStatus: .notDetermined)
        let viewModel = HomeViewModel(
            nowProvider: { now },
            defaults: makeIsolatedDefaults(),
            calendar: calendar,
            timetableRepository: nil,
            locationService: mockService
        )
        defer { viewModel.setAutomaticUpdatesActive(false) }

        #expect(viewModel.selectedRoute == .mansionToStation)
        #expect(viewModel.locationAuthorizationStatus == .notDetermined)

        let bridge = viewModel.locationDelegateBridge

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            bridge.onMainActorEventHandled = {
                continuation.resume()
            }
            DispatchQueue.global(qos: .userInitiated).async {
                #expect(!Thread.isMainThread)
                bridge.receiveAuthorizationChange(.authorizedWhenInUse)
            }
        }
        bridge.onMainActorEventHandled = nil

        #expect(viewModel.locationAuthorizationStatus == .authorizedWhenInUse)
        #expect(mockService.locationRequestCount == 1)

        let stationLocation = makeLocation(
            latitude: 35.6485608,
            longitude: 140.0416924,
            timestamp: now
        )
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            bridge.onMainActorEventHandled = {
                continuation.resume()
            }
            DispatchQueue.global(qos: .userInitiated).async {
                #expect(!Thread.isMainThread)
                bridge.receiveLocations([stationLocation])
            }
        }
        bridge.onMainActorEventHandled = nil

        #expect(viewModel.selectedOrigin == .station)
        #expect(viewModel.selectedRoute == .stationToMansion)
        #expect(viewModel.routeDecision == .automatic)
    }

    @Test @MainActor
    func backgroundDelegateIgnoresStaleOrInaccurateLocationsAndPreservesManualSelection() async {
        let now = makeWeekdayDate(hour: 9)
        let mockService = MockHomeLocationService(authorizationStatus: .authorizedWhenInUse)
        let viewModel = HomeViewModel(
            nowProvider: { now },
            defaults: makeIsolatedDefaults(),
            calendar: calendar,
            timetableRepository: nil,
            locationService: mockService
        )
        defer { viewModel.setAutomaticUpdatesActive(false) }

        let bridge = viewModel.locationDelegateBridge
        let staleStationLocation = makeLocation(
            latitude: 35.6485608,
            longitude: 140.0416924,
            timestamp: now.addingTimeInterval(-300)
        )
        let inaccurateStationLocation = makeLocation(
            latitude: 35.6485608,
            longitude: 140.0416924,
            timestamp: now,
            accuracy: 800
        )

        for invalidLocation in [staleStationLocation, inaccurateStationLocation] {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                bridge.onMainActorEventHandled = {
                    continuation.resume()
                }
                DispatchQueue.global(qos: .utility).async {
                    bridge.receiveLocations([invalidLocation])
                }
            }
        }
        bridge.onMainActorEventHandled = nil

        #expect(viewModel.selectedRoute == .mansionToStation)
        #expect(viewModel.routeDecision == .timeOfDay)

        // 手動選択後は有効なバックグラウンド位置情報が届いても上書きしない
        viewModel.selectDestination(.yokado)
        #expect(viewModel.selectedRoute == .mansionToYokado)
        #expect(viewModel.routeDecision == .manual)

        let validStationLocation = makeLocation(
            latitude: 35.6485608,
            longitude: 140.0416924,
            timestamp: now
        )
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            bridge.onMainActorEventHandled = {
                continuation.resume()
            }
            DispatchQueue.global(qos: .userInitiated).async {
                bridge.receiveLocations([validStationLocation])
            }
        }
        bridge.onMainActorEventHandled = nil

        #expect(viewModel.selectedRoute == .mansionToYokado)
        #expect(viewModel.routeDecision == .manual)

        // 明示的に「現在地から選び直す」を実行するとロック解除と再取得が行われる
        mockService.authorizationStatus = .notDetermined
        viewModel.useCurrentLocationForRoute()
        #expect(mockService.authorizationRequestCount == 1)
    }

    @Test @MainActor
    func backgroundDelegateFailureFallsBackToTimeOfDayAndAliasRemainsCompatible() async {
        let afternoon = makeWeekdayDate(hour: 15)
        let mockService = MockHomeLocationService(authorizationStatus: .authorizedWhenInUse)
        let legacyTypedViewModel: BusTimetableViewModel = HomeViewModel(
            nowProvider: { afternoon },
            defaults: makeIsolatedDefaults(),
            calendar: calendar,
            timetableRepository: nil,
            locationService: mockService
        )
        defer { legacyTypedViewModel.setAutomaticUpdatesActive(false) }

        let mansionLocation = makeLocation(
            latitude: 35.6579930,
            longitude: 140.0422480,
            timestamp: afternoon
        )
        legacyTypedViewModel.updateOriginForCurrentLocation(mansionLocation, at: afternoon)
        #expect(legacyTypedViewModel.selectedRoute == .mansionToStation)
        #expect(legacyTypedViewModel.routeDecision == .automatic)

        struct SampleLocationError: LocalizedError {
            var errorDescription: String? { "kCLErrorLocationUnknown" }
        }

        let bridge = legacyTypedViewModel.locationDelegateBridge
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            bridge.onMainActorEventHandled = {
                continuation.resume()
            }
            DispatchQueue.global(qos: .default).async {
                #expect(!Thread.isMainThread)
                bridge.receiveError(SampleLocationError())
            }
        }
        bridge.onMainActorEventHandled = nil

        // 午後の時間帯フォールバック（駅→マンション）へ戻ることを確認
        #expect(legacyTypedViewModel.selectedRoute == .stationToMansion)
        #expect(legacyTypedViewModel.routeDecision == .timeOfDay)
    }
}

/// ウィジェットが使う、時間制限つきの測位です。
@MainActor
struct OneShotLocationRequestTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// 測位の開始と打ち切りを数えます。
    private final class Recorder {
        var starts = 0
        var stops = 0
        var onStart: () -> Void = {}
    }

    private let recorder = Recorder()

    private func location(age: TimeInterval = 0, accuracy: Double = 25) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 35.6485608, longitude: 140.0416924),
            altitude: 0,
            horizontalAccuracy: accuracy,
            verticalAccuracy: 10,
            timestamp: Self.now.addingTimeInterval(-age)
        )
    }

    private func makeRequest(timeout: Duration = .seconds(30)) -> OneShotLocationRequest {
        OneShotLocationRequest(
            timeout: timeout,
            nowProvider: { Self.now },
            start: { [recorder] in
                recorder.starts += 1
                recorder.onStart()
            },
            stop: { [recorder] in recorder.stops += 1 }
        )
    }

    @Test func freshCacheIsUsedWithoutMeasuring() async {
        let cached = location(age: 120, accuracy: 500)
        #expect(await makeRequest().location(cached: cached) === cached)
        #expect(recorder.starts == 0)
    }

    @Test func staleOrCoarseLocationsAreRejected() async {
        for bad in [location(age: 121), location(accuracy: 501), location(accuracy: -1)] {
            let request = makeRequest()
            let fresh = location()
            recorder.onStart = { request.finish(with: fresh) }
            #expect(await request.location(cached: bad) === fresh)
            // 測り直した結果が基準外でも採用しません。
            recorder.onStart = { request.finish(with: bad) }
            #expect(await request.location(cached: nil) == nil)
        }
    }

    @Test func timeoutReturnsNilAndIgnoresLateResults() async {
        let request = makeRequest(timeout: .milliseconds(50))
        #expect(await request.location(cached: nil) == nil)
        #expect(recorder.stops == 1)

        // 遅れて届いた結果は無視し、次の測位は普段どおり動きます。
        request.finish(with: location())
        let fresh = location()
        recorder.onStart = { request.finish(with: fresh) }
        #expect(await request.location(cached: nil) === fresh)
        #expect(recorder.stops == 1)
    }

    @Test func onlyTheFirstOfCompetingResultsIsReturned() async {
        let request = makeRequest()
        let fresh = location()
        recorder.onStart = {
            request.finish(with: fresh)
            request.finish(with: nil)
        }
        #expect(await request.location(cached: nil) === fresh)

        recorder.onStart = {
            request.finish(with: nil)
            request.finish(with: fresh)
        }
        #expect(await request.location(cached: nil) == nil)
    }

    @Test func overlappingRequestsShareOneMeasurement() async {
        let request = makeRequest()
        let fresh = location()
        async let first = request.location(cached: nil)
        async let second = request.location(cached: nil)
        // 両方が待ち始めてから結果を渡します。
        for _ in 0..<1_000 where request.waitingCount < 2 { await Task.yield() }
        #expect(request.waitingCount == 2)
        request.finish(with: fresh)
        let results = await [first, second]
        #expect(results.allSatisfy { $0 === fresh })
        #expect(recorder.starts == 1)
    }
}
