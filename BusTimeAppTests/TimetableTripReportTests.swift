import Foundation
import Testing
@testable import BusTimeApp

private final class InquiryStubState: @unchecked Sendable {
    private let lock = NSLock()
    private var _statusCode = 201
    private var _offline = false
    private var _requests: [(request: URLRequest, body: Data?)] = []

    var statusCode: Int {
        get { lock.withLock { _statusCode } }
        set { lock.withLock { _statusCode = newValue } }
    }

    var offline: Bool {
        get { lock.withLock { _offline } }
        set { lock.withLock { _offline = newValue } }
    }

    var requests: [(request: URLRequest, body: Data?)] {
        lock.withLock { _requests }
    }

    func record(request: URLRequest, body: Data?) {
        lock.withLock { _requests.append((request, body)) }
    }

    func reset() {
        lock.withLock {
            _statusCode = 201
            _offline = false
            _requests = []
        }
    }
}

private final class InquiryURLProtocol: URLProtocol, @unchecked Sendable {
    static let state = InquiryStubState()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        if Self.state.offline {
            Self.state.record(request: request, body: readBody(from: request))
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }

        let body = readBody(from: request)
        Self.state.record(request: request, body: body)

        let status = Self.state.statusCode
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)

        let payload: [String: Any]
        if (200..<300).contains(status) {
            payload = [
                "id": "inq_test_123",
                "status": "received",
                "created_at": "2026-12-10T00:00:00Z"
            ]
        } else {
            payload = ["detail": "error"]
        }

        if let data = try? JSONSerialization.data(withJSONObject: payload) {
            client?.urlProtocol(self, didLoad: data)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    private func readBody(from request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let count = stream.read(buffer, maxLength: bufferSize)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

private struct MockInquirySubmitter: InquirySubmitting {
    let result: Result<InquiryReceipt, Error>

    func submit(_ submission: InquirySubmission) async throws -> InquiryReceipt {
        try result.get()
    }
}

@Suite(.serialized)
struct TimetableTripReportTests {
    private func makeService() -> CloudflareInquiryService {
        InquiryURLProtocol.state.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [InquiryURLProtocol.self]
        return CloudflareInquiryService(
            baseURL: URL(string: "https://inquiry.test/api/v1")!,
            session: URLSession(configuration: config)
        )
    }

    @Test func nightTripKeepsItsSelectedServiceDateInJapan() throws {
        let departure = try Date.ISO8601FormatStyle().parse("2026-12-09T17:15:00Z")
        let serviceDate = try #require(BusNotificationTimeCalculator.serviceDayStart(
            for: departure, calendar: AppCalendar.japan
        ))
        let bus = Bus(departure: "02:15", arrival: "02:32", originName: "A", destinationName: "B")
        let report = TimetableTripReport(routeID: "mansion-station", routeName: "A → B", serviceDate: serviceDate, bus: bus)

        #expect(report.serviceDate == "2026-12-09")
        #expect(report.routeName == "A → B")
        #expect(report.departure == "02:15")
        #expect(report.arrival == "02:32")
        #expect(report.tripStops == nil)
    }

    @Test @MainActor func timetableSkipsWeekendAndMondayHolidayWithoutChangingSearch() throws {
        let now = try Date.ISO8601FormatStyle().parse("2026-07-18T01:00:00Z")
        let suite = "TimetableDay-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = HomeViewModel(nowProvider: { now }, defaults: defaults, timetableRepository: nil)
        let original = model.timetableServiceDate
        #expect(model.timetableForDisplay(on: now).isEmpty)
        let next = try #require(model.nextTimetableDay(after: now))
        #expect(next == now.addingTimeInterval(3 * 86400))
        #expect(model.displayedTimetableDay(from: now, selection: nil) == next)
        #expect(model.displayedTimetableDay(from: now, selection: now) == now)
        #expect(!model.timetableForDisplay(on: next).isEmpty)
        #expect(model.timetableServiceDate == original)
    }

    @Test @MainActor func earlyMorningReportUsesTheUpcomingServiceDayWhenSundayIsSuspended() throws {
        let now = try Date.ISO8601FormatStyle().parse("2026-08-09T17:15:00Z")
        let suite = "TimetableTripReport-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = HomeViewModel(nowProvider: { now }, defaults: defaults, timetableRepository: nil)
        let bus = try #require(model.currentFullTimetable.first)
        let report = TimetableTripReport(
            routeID: model.selectedRoute.timetableID,
            routeName: model.selectedRoute.rawValue,
            serviceDate: model.timetableServiceDate,
            bus: bus
        )

        #expect(report.serviceDate == "2026-08-10")
    }

    @Test func reportIncludesIntermediateStopsWhenTheTripPathDiffers() {
        let bus = Bus(stops: [
            BusStopTime(name: "A", time: "08:00"),
            BusStopTime(name: "B", time: "08:10"),
            BusStopTime(name: "C", time: "08:15")
        ])
        let report = TimetableTripReport(routeName: "A → C", serviceDate: Date(), bus: bus)

        #expect(report.routeName == "A → C")
        #expect(report.tripStops == "A → B → C")
        #expect(report.summaryLines.contains(where: { $0.contains("A → B → C") }))
    }

    @Test func cloudflareInquiryServicePostsSnakeCasePayloadAndParsesReceipt() async throws {
        let service = makeService()
        let bus = Bus(stops: [
            BusStopTime(name: "A", time: "10:30"),
            BusStopTime(name: "B", time: "10:40"),
            BusStopTime(name: "C", time: "10:47")
        ])
        let date = try Date.ISO8601FormatStyle().parse("2026-08-12T01:00:00Z")
        let report = TimetableTripReport(routeID: "mansion-station", routeName: "A → C", serviceDate: date, bus: bus)
        let submission = InquirySubmission(
            category: .timetableError,
            message: "10:35発になっています",
            trip: report.payload,
            appVersion: "1.0 (1)",
            locale: "ja"
        )

        let receipt = try await service.submit(submission)
        #expect(receipt == InquiryReceipt(id: "inq_test_123", status: "received", createdAt: "2026-12-10T00:00:00Z"))

        let recorded = try #require(InquiryURLProtocol.state.requests.first)
        #expect(recorded.request.httpMethod == "POST")
        #expect(recorded.request.url?.absoluteString == "https://inquiry.test/api/v1/inquiries")
        #expect(recorded.request.value(forHTTPHeaderField: "Content-Type")?.contains("application/json") == true)
        #expect(recorded.request.value(forHTTPHeaderField: "Idempotency-Key") == submission.idempotencyKey.uuidString.lowercased())

        let body = try #require(recorded.body)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["category"] as? String == "timetable_error")
        #expect(json["message"] as? String == "10:35発になっています")
        #expect(json["app_version"] as? String == "1.0 (1)")
        #expect(json["locale"] as? String == "ja")
        let trip = try #require(json["trip"] as? [String: Any])
        #expect(trip["route_id"] as? String == "mansion-station")
        #expect(trip["trip_stops"] as? String == "A → B → C")
        #expect(trip["service_date"] as? String == "2026-08-12")
        #expect(trip["departure_time"] as? String == "10:30")
        #expect(trip["arrival_time"] as? String == "10:47")

        InquiryURLProtocol.state.statusCode = 200
        #expect(try await service.submit(submission) == receipt)
        let replay = try #require(InquiryURLProtocol.state.requests.last)
        #expect(InquiryURLProtocol.state.requests.count == 2)
        #expect(replay.request.value(forHTTPHeaderField: "Idempotency-Key") ==
                recorded.request.value(forHTTPHeaderField: "Idempotency-Key"))
    }

    @Test func cloudflareInquiryServiceMapsErrorsForOfflineRateLimitAndInvalidInput() async {
        let service = makeService()
        let submission = InquirySubmission(
            category: .feedback,
            message: "テスト",
            trip: nil,
            appVersion: nil,
            locale: nil
        )

        InquiryURLProtocol.state.offline = true
        await #expect(throws: InquirySubmissionError.offline) {
            _ = try await service.submit(submission)
        }

        InquiryURLProtocol.state.offline = false
        InquiryURLProtocol.state.statusCode = 429
        await #expect(throws: InquirySubmissionError.rateLimited) {
            _ = try await service.submit(submission)
        }

        InquiryURLProtocol.state.statusCode = 422
        await #expect(throws: InquirySubmissionError.invalidInput) {
            _ = try await service.submit(submission)
        }

        InquiryURLProtocol.state.statusCode = 503
        await #expect(throws: InquirySubmissionError.serverError) {
            _ = try await service.submit(submission)
        }
    }

    @Test @MainActor func inquiryViewModelValidatesLengthPreservesDraftOnFailureAndCompletesOnSuccess() async {
        let failingModel = InquiryViewModel(
            tripReport: nil,
            submitter: MockInquirySubmitter(result: .failure(InquirySubmissionError.offline))
        )
        #expect(failingModel.category == .feedback)
        #expect(!failingModel.canSubmit)

        failingModel.message = "   \n  "
        #expect(!failingModel.canSubmit)

        failingModel.message = String(repeating: "あ", count: InquiryViewModel.maxMessageLength + 1)
        #expect(failingModel.isMessageTooLong)
        #expect(!failingModel.canSubmit)

        failingModel.category = .bug
        failingModel.message = "時刻表の更新に失敗します"
        #expect(failingModel.canSubmit)

        await failingModel.submit()
        #expect(failingModel.receipt == nil)
        #expect(failingModel.errorMessage == InquirySubmissionError.offline.localizedDescription)
        #expect(failingModel.message == "時刻表の更新に失敗します")
        #expect(failingModel.category == .bug)
        #expect(failingModel.copyableText.contains("時刻表の更新に失敗します"))

        let succeedingModel = InquiryViewModel(
            tripReport: nil,
            submitter: MockInquirySubmitter(
                result: .success(InquiryReceipt(id: "inq_ok", status: "received", createdAt: "2026-12-10T00:00:00Z"))
            )
        )
        succeedingModel.message = "便利なアプリです"
        await succeedingModel.submit()
        #expect(succeedingModel.receipt?.id == "inq_ok")
        #expect(succeedingModel.errorMessage == nil)
        #expect(!succeedingModel.canSubmit)
    }

    @Test @MainActor func retryReusesTheKeyUntilTheDraftChanges() async {
        let service = RecordingInquirySubmitter()
        let model = InquiryViewModel(tripReport: nil, submitter: service)
        model.message = "original draft"
        await model.submit()
        await model.submit()
        model.message = "edited draft"
        await model.submit()
        model.category = .bug
        await model.submit()

        let keys = await service.submissions.map(\.idempotencyKey)
        #expect(keys.count == 4)
        #expect(keys.first == keys.dropFirst().first)
        #expect(Set(keys).count == 3)
    }

    @Test func singleDigitHoursArePaddedInTheReportPayload() {
        let bus = Bus(departure: "6:03", arrival: "6:11", originName: "A", destinationName: "B")
        let report = TimetableTripReport(routeName: "A → B", serviceDate: Date(), bus: bus)
        #expect(report.payload.departureTime == "06:03")
        #expect(report.payload.arrivalTime == "06:11")
    }
}

private actor RecordingInquirySubmitter: InquirySubmitting {
    private(set) var submissions: [InquirySubmission] = []

    func submit(_ submission: InquirySubmission) async throws -> InquiryReceipt {
        submissions.append(submission)
        throw InquirySubmissionError.networkError
    }
}
