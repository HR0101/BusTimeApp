import Foundation
import Testing
@testable import BusTimeApp

struct BusControlTests {
    private let now = Date(timeIntervalSince1970: 1_786_496_400)

    @Test(arguments: [(-1, nil), (60, nil), (61, 1), (300, 1), (301, 5), (3600, 5), (3601, nil)] as [(Int, Int?)])
    func reminderWindow(seconds: Int, lead: Int?) {
        let bus = Bus(departure: "10:10", arrival: "10:18", originName: "A", destinationName: "B")
        let trip = BusSchedule.UpcomingBus(bus: bus, departureDate: now.addingTimeInterval(Double(seconds)))
        #expect(trip.lead(at: now) == lead)
    }

    @Test(arguments: [(60, nil), (61, 1), (300, 1), (301, 5), (3601, 5), (28799, 5), (28800, nil)] as [(Int, Int?)])
    func pickerReminderWindow(seconds: Int, lead: Int?) {
        let bus = Bus(departure: "10:10", arrival: "10:18", originName: "A", destinationName: "B")
        let trip = BusSchedule.UpcomingBus(bus: bus, departureDate: now.addingTimeInterval(Double(seconds)))
        #expect(trip.lead(at: now, forPicker: true) == lead)
    }

    @MainActor @Test func presetRespectsDirectionAndUnfilteredOrder() {
        #expect(ControlDestination.station.route == .mansionToStation)
        #expect(ControlDestination.mansion.route == .stationToMansion)
        let bus = Bus(departure: "10:10", arrival: "10:18", originName: "A", destinationName: "B")
        func pick(_ preset: ControlDeparture, _ times: [TimeInterval]) -> TimeInterval? {
            let trips = times.map { BusSchedule.UpcomingBus(bus: bus, departureDate: now.addingTimeInterval($0)) }
            return BusControl.presetTrip(preset, departures: trips, now: now)?.departureDate.timeIntervalSince(now)
        }
        #expect(pick(.first, [600, 1200]) == 600)
        #expect(pick(.first, [30, 600]) == nil)
        #expect(pick(.second, [30, 600, 1200]) == 600)
        #expect(pick(.second, [600]) == nil)
        #expect(pick(.second, [600, 3601]) == nil)
    }

    @Test func midnightIsPartOfPreviousService() throws {
        let calendar = AppCalendar.japan
        let service = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 4)))
        let late = try #require(calendar.date(byAdding: .minute, value: 19 * 60 + 44, to: service))
        let departure = try #require(BusNotificationTimeCalculator.nextDepartureDate(
            for: "0:13", from: late, calendar: calendar, serviceDate: service
        ))
        let bus = Bus(departure: "0:13", arrival: "0:19", originName: "A", destinationName: "B")
        let trip = BusSchedule.UpcomingBus(bus: bus, departureDate: departure)
        #expect(trip.lead(at: late) == 5)
        #expect(departure.timeIntervalSince(late) == 29 * 60)
    }
}
