import Testing
@testable import BusTimeApp

struct TimetableEmptyPhaseTests {
    private func phase(_ c: TimetableConnectionState, cache: Bool = false) -> TimetableEmptyPhase {
        TimetableSyncInfo(connection: c, hasCache: cache).emptyPhase
    }

    @Test func firstLaunchWithoutDataShowsLoadingNotError() {
        #expect(phase(.cached) == .loading)
        #expect(phase(.syncing) == .loading)
    }

    @Test func offlineAndUnavailableOfferRetry() {
        #expect(phase(.offline) == .offline)
        #expect(phase(.unavailable) == .unavailable)
        #expect(phase(.current) == .retry)
    }

    @Test func cachedDataKeepsFailureStatusMessage() {
        let info = TimetableSyncInfo(connection: .offline, hasCache: true)
        #expect(info.failureMessage?.isEmpty == false)
        #expect(info.fallbackText == L10n.Sync.savedTimetable)
    }
}
