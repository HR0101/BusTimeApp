import ActivityKit
import SwiftUI
import Combine

@MainActor
final class BusPickerState: ObservableObject {
  static let shared = BusPickerState()
  @Published var isPresented = false
}

struct BusPickerView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var size
  @State private var route = BusControl.route(at: AppDate.now())
  @State private var message: String?
  @State private var working = false

  var body: some View {
    ZStack(alignment: .top) {
      Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
        .onTapGesture { if !working { dismiss() } }
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          HStack {
            Label(L10n.BusControl.choose, systemImage: "bus.fill")
              .font(.headline).foregroundStyle(.primary)
            Spacer()
            Button { dismiss() } label: {
              Image(systemName: "xmark.circle.fill").font(.title2)
                .foregroundStyle(.secondary).frame(width: 44, height: 44)
            }.accessibilityLabel(L10n.Common.close)
          }
          if let message {
            Text(message).font(.body)
            Button(L10n.Common.done) { dismiss() }.buttonStyle(.borderedProminent)
          } else if working {
            ProgressView().frame(maxWidth: .infinity)
          } else {
            TimelineView(.everyMinute) { _ in
              if let live = Activity<BusActivityAttributes>.activities.first(where: { $0.attributes.departureDate > Date() }) {
                Text(live.attributes.routeName).font(.subheadline.bold())
                Text(live.attributes.busDepartureTime).font(.largeTitle.bold().monospacedDigit())
                Text(L10n.BusControl.stopHelp).font(.footnote)
                Button(L10n.BusControl.stop, role: .destructive) { run(stopping: live.id) }
                  .buttonStyle(.bordered)
              } else {
                choices
              }
            }
          }
        }
        .disabled(working)
        .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
        .frame(maxWidth: 520)
        .padding(12)
      }
    }
  }

  private var choices: some View {
    let now = AppDate.now()
    let candidates = BusControl.candidates(route, at: now)
    let trips = candidates ?? []
    return VStack(alignment: .leading, spacing: 10) {
      Menu {
        Picker(L10n.BusControl.choose, selection: $route) {
          ForEach(BusRoute.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
      } label: {
        HStack {
          Text(route.rawValue).font(.subheadline.bold()).multilineTextAlignment(.leading)
          Image(systemName: "chevron.down").font(.caption.bold())
        }.frame(minHeight: 44)
      }
      if trips.isEmpty { Text(candidates == nil ? L10n.Sync.openAppToSync : L10n.BusControl.empty) }
      ForEach(trips) { trip in
        let lead = NotificationViewModel.shared.notification(for: trip.bus)?.minutesBefore ?? trip.lead(at: now) ?? 1
        Button { run(trip, lead: lead) } label: {
          DynamicTypeStack(spacing: 8) {
            DynamicTypeStack(spacing: 6) {
              Text(trip.departure).font(.title2.bold())
              Image(systemName: size.isAccessibilitySize ? "arrow.down" : "arrow.right").font(.caption)
              Text(trip.arrival).font(.headline)
            }.monospacedDigit()
            if !size.isAccessibilitySize { Spacer(minLength: 0) }
            Label(L10n.Options.minutesBefore(lead), systemImage: "bell.fill").font(.caption.bold())
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(14)
          .foregroundStyle(trip == trips.first ? Color.white : .primary)
          .background(trip == trips.first ? Color(red: 0.06, green: 0.34, blue: 0.71) : Color.primary.opacity(0.07),
                      in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain)
      }
    }
  }

  private func run(_ trip: BusSchedule.UpcomingBus? = nil, lead: Int? = nil, stopping: String? = nil) {
    guard !working else { return }
    working = true
    Task {
      defer { working = false }
      message = await BusControl.run(route: route, selected: trip, expectedLead: lead, stopping: stopping)
    }
  }
}
