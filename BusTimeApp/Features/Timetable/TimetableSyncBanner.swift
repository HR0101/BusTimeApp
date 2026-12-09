import SwiftUI

/// Connection and freshness stay visible while saved timetables remain usable.
struct TimetableSyncBanner: View {
    @Environment(\.sky) private var sky
    @ObservedObject var viewModel: HomeViewModel

    private var info: TimetableSyncInfo { viewModel.timetableSyncInfo }
    private var fallbackText: String { info.hasCache ? L10n.Sync.savedTimetable : L10n.Sync.noTimetable }
    private var sourceRevisionDate: Date? { viewModel.timetableSourceRevisionDate }

    var body: some View {
        if viewModel.hasTimetableAPI {
            HStack(alignment: .top, spacing: 12) {
              VStack(alignment: .leading, spacing: 8) {
                switch info.connection {
                case .offline:
                    Label(L10n.Sync.offline + " · " + fallbackText, systemImage: "wifi.slash")
                        .accessibilityIdentifier("timetable-offline-status")
                case .unavailable:
                    Label(L10n.Sync.failed + " · " + fallbackText, systemImage: "exclamationmark.triangle.fill")
                        .accessibilityIdentifier("timetable-sync-error")
                case .syncing:
                    Label(L10n.Sync.updating, systemImage: "arrow.triangle.2.circlepath")
                case .current, .cached:
                    if info.didUpdate {
                        Label(L10n.Sync.updated, systemImage: "checkmark.circle.fill")
                            .accessibilityIdentifier("timetable-update-notice")
                    }
                }

                if let date = viewModel.timetableLastUpdatedAt {
                    let displayDate = date.formatted(date: .abbreviated, time: .shortened)
                    Text(sourceRevisionDate == nil ? L10n.Sync.lastUpdated(displayDate) : L10n.Sync.appDataUpdatedAt(displayDate))
                        .accessibilityIdentifier("timetable-last-updated")
                } else if info.connection == .cached || info.connection == .syncing {
                    Text(fallbackText)
                }

                if let date = sourceRevisionDate {
                    let displayDate = date.formatted(Date.FormatStyle(
                        date: .abbreviated, time: .omitted, calendar: AppCalendar.japan,
                        timeZone: AppCalendar.timeZone
                    ))
                    Text(L10n.Sync.sourceRevisedOn(displayDate))
                        .accessibilityIdentifier("timetable-source-revised-on")
                }

                if info.isStale(at: AppDate.now()) {
                    Label(L10n.Sync.stale, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(sky.warning)
                        .accessibilityIdentifier("timetable-stale-warning")
                }
              }
              Spacer(minLength: 0)
              Button {
                  Task { await viewModel.refreshTimetables(force: true) }
              } label: {
                  Image(systemName: "arrow.clockwise")
                      .frame(minWidth: SkyMetrics.minimumTapSize, minHeight: SkyMetrics.minimumTapSize)
              }
              .accessibilityLabel(L10n.Sync.refresh)
              .disabled(info.connection == .syncing)
            }
            .dynamicFont(size: 12, relativeTo: .caption, weight: .medium)
            .foregroundStyle(sky.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .skyCard(padding: 16)
        }
    }
}
