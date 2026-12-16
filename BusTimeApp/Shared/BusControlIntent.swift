import ActivityKit
import AppIntents
import Foundation

struct ChooseBusIntent: LiveActivityIntent {
  static var title: LocalizedStringResource { "busControl.choose" }

  static var supportedModes: IntentModes { .foreground(.immediate) }

  @MainActor
  func perform() async throws -> some IntentResult {
    #if !BUS_WIDGET
    BusPickerState.shared.isPresented = true
    #endif
    return .result()
  }
}

struct ToggleNextBusIntent: LiveActivityIntent {
  static var title: LocalizedStringResource { "busControl.quick" }

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    #if BUS_WIDGET
    return .result(dialog: IntentDialog(stringLiteral: L10n.Sync.openAppToSync))
    #else
    let result = await BusControl.run()
    return .result(dialog: IntentDialog(stringLiteral: result))
    #endif
  }
}
