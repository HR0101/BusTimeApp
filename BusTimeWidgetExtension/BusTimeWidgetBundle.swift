import AppIntents
import WidgetKit
import SwiftUI

@main
struct BusTimeWidgetBundle: WidgetBundle {
    var body: some Widget {
        NextBusWidget()
        BusTimeWidgetLiveActivity()
        BusPickerControl()
        NextDepartureControl()
    }
}

struct BusPickerControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.hara.BusTimeApp.choose") {
            ControlWidgetButton(action: ChooseBusIntent()) {
                Label("busControl.choose", systemImage: "bus.fill")
            }
        }
        .displayName("busControl.choose")
        .description("busControl.description")
    }
}

struct BusPresetConfiguration: ControlConfigurationIntent {
    static var title: LocalizedStringResource { "busControl.quick" }
    @Parameter(title: "busControl.direction", default: .station) var destination: ControlDestination
    @Parameter(title: "busControl.order", default: .first) var departure: ControlDeparture
}

struct NextDepartureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "com.hara.BusTimeApp.next", intent: BusPresetConfiguration.self) { preset in
            let station = preset.destination == .station
            let first = preset.departure == .first
            ControlWidgetButton(action: ToggleNextBusIntent(destination: preset.destination, departure: preset.departure)) {
                Label {
                    Text(verbatim: (station ? L10n.BusControl.station : L10n.BusControl.mansion)
                         + " · " + (first ? L10n.BusControl.first : L10n.BusControl.second))
                } icon: {
                    Image(systemName: station ? "tram.fill" : "house.fill")
                }
            }
        }
        .displayName("busControl.quick")
        .description("busControl.quickHelp")
        .promptsForUserConfiguration()
    }
}
