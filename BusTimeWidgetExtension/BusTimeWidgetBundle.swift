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

struct NextDepartureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.hara.BusTimeApp.next") {
            ControlWidgetButton(action: ToggleNextBusIntent()) {
                Label("busControl.quick", systemImage: "bus.doubledecker.fill")
            }
        }
        .displayName("busControl.quick")
        .description("busControl.quickHelp")
    }
}
