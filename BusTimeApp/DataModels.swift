import Foundation

// 1つのバスの便を表す構造体です。
// SwiftUIのリストで各項目をユニークに識別するためにIdentifiableプロトコルに準拠させます。
struct Bus: Identifiable {
    var stops: [BusStopTime]
    var note: String?
    // 表示言語に左右されないように、配信データから表示用の注記と別に保持する。
    var shopping = false
    var viaYokado = false
    /// API schedules pin a trip to its chosen service day, including special weekend service.
    var scheduledServiceDate: Date? = nil
    /// 配信データの便IDです。時刻が変わっても同じ便を追うために使います。
    var tripID: String? = nil
    
    var departure: String {
        stops.first?.time ?? ""
    }
    
    var arrival: String {
        stops.last?.time ?? ""
    }
    
    // Identifiableプロトコルに必須のプロパティ。
    var id: String {
        stops.map { "\($0.name)-\($0.time)" }.joined(separator: "|")
    }
    
    var originName: String {
        stops.first?.name ?? ""
    }
    
    var destinationName: String {
        stops.last?.name ?? ""
    }
    
    var intermediateStops: [BusStopTime] {
        guard stops.count > 2 else { return [] }
        return Array(stops.dropFirst().dropLast())
    }
    
    var stopSummary: String {
        stops.map(\.name).joined(separator: " → ")
    }
    
    init(departure: String, arrival: String, originName: String, destinationName: String, note: String? = nil) {
        self.stops = [
            BusStopTime(name: originName, time: departure),
            BusStopTime(name: destinationName, time: arrival)
        ]
        self.note = note
    }
    
    init(stops: [BusStopTime], note: String? = nil) {
        self.stops = stops
        self.note = note
    }
}

struct BusStopTime: Identifiable, Hashable {
    var name: String
    var time: String
    
    var id: String {
        "\(name)-\(time)"
    }
}

enum TripFilter: CaseIterable {
    case all, direct, shopping

    func includes(_ bus: Bus) -> Bool {
        switch self {
        case .all: true
        case .direct: !bus.isShoppingService
        case .shopping: bus.isShoppingService
        }
    }

    var title: String {
        switch self {
        case .all: L10n.TripKind.all
        case .direct: L10n.TripKind.direct
        case .shopping: L10n.TripKind.shopping
        }
    }
}

extension BusRoute {
    var offersTripFilter: Bool { self == .stationToMansion || self == .mansionToStation }
}

extension Bus {
    // 駅までの区間では、駅から先の立ち寄り先は stops に含まれない。
    var isShoppingService: Bool {
        shopping || viaYokado || intermediateStops.contains { $0.name == BusStop.yokado.rawValue }
    }

    var serviceTitle: String {
        if intermediateStops.contains(where: { $0.name == BusStop.yokado.rawValue }) || viaYokado {
            return L10n.TripKind.via
        }
        return isShoppingService ? L10n.TripKind.shopping : L10n.TripKind.direct
    }

    var additionalNote: String? {
        note == L10n.BusNote.shopping || note == L10n.BusNote.viaYokado ? nil : note
    }

    var serviceSymbol: String { isShoppingService ? "cart.fill" : "arrow.right" }

    var durationMinutes: Int {
        let delta = TimetableSnapshot.minutes(arrival) - TimetableSnapshot.minutes(departure)
        return delta < 0 ? delta + 1440 : delta
    }

    func serviceDescription(fastestDirect: Int?) -> String {
        var parts = [serviceTitle, L10n.TripKind.duration(durationMinutes)]
        if isShoppingService, let fastestDirect, durationMinutes > fastestDirect {
            parts.append(L10n.TripKind.extra(durationMinutes - fastestDirect))
        }
        if let additionalNote {
            parts.append(additionalNote)
        }
        return parts.joined(separator: " · ")
    }
}

extension Array where Element == Bus {
    var fastestDirectMinutes: Int? {
        lazy.filter { !$0.isShoppingService }.map(\.durationMinutes).min()
    }
}
