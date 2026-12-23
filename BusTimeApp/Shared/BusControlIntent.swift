import ActivityKit
import AppIntents
import Foundation

struct ChooseBusIntent: LiveActivityIntent {
  static var title: LocalizedStringResource { "busControl.choose" }

  @Parameter(title: "busControl.direction", default: .station) var destination: ControlDestination

  init() {}
  init(destination: ControlDestination) { self.destination = destination }

  static var openAppWhenRun: Bool { true }
  @available(iOS 26.0, *)
  static var supportedModes: IntentModes { .foreground(.immediate) }

  @MainActor
  func perform() async throws -> some IntentResult {
    #if !BUS_WIDGET
    BusPickerState.shared.route = destination.route
    BusPickerState.shared.requestID = UUID()
    BusPickerState.shared.isPresented = true
    #endif
    return .result()
  }
}

/// Live Activityのボタンから、表示中の便を1本あとの便へ切り替えます。
struct SwitchToLaterBusIntent: LiveActivityIntent {
  static var title: LocalizedStringResource { "busControl.later" }
  /// 表示中のLive Activityがないと意味を持たないため、ショートカットの一覧には出しません。
  static var isDiscoverable: Bool { false }

  @Parameter(title: "busControl.later") var activityID: String

  init() {}
  init(activityID: String) { self.activityID = activityID }

  @MainActor
  func perform() async throws -> some IntentResult {
    #if !BUS_WIDGET
    await BusControl.switchToLaterBus(from: activityID)
    #endif
    return .result()
  }
}

enum ControlDestination: String, AppEnum {
  case station, mansion
  static var typeDisplayRepresentation: TypeDisplayRepresentation { "busControl.direction" }
  static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
    [.station: "busControl.station", .mansion: "busControl.mansion"]
  }
  var route: BusRoute { self == .station ? .mansionToStation : .stationToMansion }
}

enum ControlDeparture: String, AppEnum {
  case first, second
  static var typeDisplayRepresentation: TypeDisplayRepresentation { "busControl.order" }
  static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
    [.first: "busControl.first", .second: "busControl.second"]
  }
  var index: Int { self == .first ? 0 : 1 }
}

struct ToggleNextBusIntent: LiveActivityIntent {
  static var title: LocalizedStringResource { "busControl.quick" }
  @Parameter(title: "busControl.direction", default: .station) var destination: ControlDestination
  @Parameter(title: "busControl.order", default: .first) var departure: ControlDeparture

  init() {}
  init(destination: ControlDestination, departure: ControlDeparture) {
    self.destination = destination
    self.departure = departure
  }

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    #if BUS_WIDGET
    return .result(dialog: IntentDialog(stringLiteral: L10n.Sync.openAppToSync))
    #else
    let result = await BusControl.run(route: destination.route, preset: departure)
    return .result(dialog: IntentDialog(stringLiteral: result))
    #endif
  }
}
