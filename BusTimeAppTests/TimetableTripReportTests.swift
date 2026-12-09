import Foundation
import Testing
@testable import BusTimeApp

struct TimetableTripReportTests {
    @Test func nightTripKeepsItsSelectedServiceDateInJapan() throws {
        let departure = try Date.ISO8601FormatStyle().parse("2026-12-09T17:15:00Z")
        let serviceDate = try #require(BusNotificationTimeCalculator.serviceDayStart(
            for: departure, calendar: AppCalendar.japan
        ))
        let bus = Bus(departure: "02:15", arrival: "02:32", originName: "A", destinationName: "B")
        let report = TimetableTripReport(routeName: "A → B", serviceDate: serviceDate, bus: bus)

        #expect(report.text.contains("2026-12-09"))
        #expect(report.text.contains("A → B"))
        #expect(report.text.contains("02:15"))
        #expect(report.text.contains("02:32"))
    }

    @Test @MainActor func earlyMorningReportUsesTheUpcomingServiceDayWhenSundayIsSuspended() throws {
        let now = try Date.ISO8601FormatStyle().parse("2026-08-09T17:15:00Z")
        let suite = "TimetableTripReport-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = HomeViewModel(nowProvider: { now }, defaults: defaults, timetableRepository: nil)
        let bus = try #require(model.currentFullTimetable.first)
        let report = TimetableTripReport(routeName: model.selectedRoute.rawValue,
                                         serviceDate: model.timetableServiceDate, bus: bus)

        #expect(report.text.contains("2026-08-10"))
    }

    @Test func emailDraftPreservesEditsAndEscapesQueryCharacters() throws {
        let bus = Bus(departure: "08:00", arrival: "08:15", originName: "A", destinationName: "B")
        let report = TimetableTripReport(routeName: "A → B", serviceDate: Date(), bus: bus)
        let url = try #require(report.emailURL(with: "変更 + 補足 & 時刻=?\n次の行\r\n3行目\r4行目"))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

        #expect(components.scheme == "mailto")
        #expect(components.path == TimetableTripReport.recipient)
        #expect(components.queryItems?.first(where: { $0.name == "body" })?.value == "変更 + 補足 & 時刻=?\r\n次の行\r\n3行目\r\n4行目")
    }

    @Test func reportIncludesIntermediateStopsWhenTheTripPathDiffers() {
        let bus = Bus(stops: [
            BusStopTime(name: "A", time: "08:00"),
            BusStopTime(name: "B", time: "08:10"),
            BusStopTime(name: "C", time: "08:15")
        ])
        let report = TimetableTripReport(routeName: "A → C", serviceDate: Date(), bus: bus)

        #expect(report.text.contains("A → C"))
        #expect(report.text.contains("A → B → C"))
    }
}
