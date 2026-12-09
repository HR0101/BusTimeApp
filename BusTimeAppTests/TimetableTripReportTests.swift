import Foundation
import Testing
@testable import BusTimeApp

struct TimetableTripReportTests {
    @Test func nightTripKeepsItsSelectedServiceDateInJapan() throws {
        let serviceDate = try Date.ISO8601FormatStyle().parse("2026-12-08T19:00:00Z")
        let bus = Bus(departure: "02:15", arrival: "02:32", originName: "A", destinationName: "B")
        let report = TimetableTripReport(routeName: "A → B", serviceDate: serviceDate, bus: bus)

        #expect(report.text.contains("2026-12-09"))
        #expect(report.text.contains("A → B"))
        #expect(report.text.contains("02:15"))
        #expect(report.text.contains("02:32"))
    }

    @Test func emailDraftPreservesEditsAndEscapesQueryCharacters() throws {
        let bus = Bus(departure: "08:00", arrival: "08:15", originName: "A", destinationName: "B")
        let report = TimetableTripReport(routeName: "A → B", serviceDate: Date(), bus: bus)
        let url = try #require(report.emailURL(with: "変更 + 補足 & 時刻\n次の行"))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

        #expect(components.scheme == "mailto")
        #expect(components.path == TimetableTripReport.recipient)
        #expect(components.queryItems?.first(where: { $0.name == "body" })?.value == "変更 + 補足 & 時刻\r\n次の行")
    }
}
