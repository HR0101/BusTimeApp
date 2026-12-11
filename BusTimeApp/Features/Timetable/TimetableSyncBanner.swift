import SwiftUI

extension TimetableRefreshOutcome {
    var localizedMessage: String {
        switch self {
        case .downloaded: L10n.Sync.downloaded
        case .updated: L10n.Sync.updated
        case .unchanged: L10n.Sync.unchanged
        }
    }
}

extension TimetableSyncInfo {
    var fallbackText: String { hasCache ? L10n.Sync.savedTimetable : L10n.Sync.noTimetable }

    var failureMessage: String? {
        switch connection {
        case .offline: L10n.Sync.offline + " · " + fallbackText
        case .unavailable: L10n.Sync.failed + " · " + fallbackText
        default: nil
        }
    }
}

/// Connection and freshness stay visible while saved timetables remain usable.
struct TimetableSyncBanner: View {
    @Environment(\.sky) private var sky
    @ObservedObject var viewModel: HomeViewModel

    private var info: TimetableSyncInfo { viewModel.timetableSyncInfo }

    var body: some View {
        if viewModel.hasTimetableAPI {
            HStack(alignment: .top, spacing: 12) {
              VStack(alignment: .leading, spacing: 8) {
                switch info.connection {
                case .offline:
                    Label(info.failureMessage ?? info.fallbackText, systemImage: "wifi.slash")
                        .accessibilityIdentifier("timetable-offline-status")
                case .unavailable:
                    Label(info.failureMessage ?? info.fallbackText, systemImage: "exclamationmark.triangle.fill")
                        .accessibilityIdentifier("timetable-sync-error")
                case .syncing:
                    Label(L10n.Sync.updating, systemImage: "arrow.triangle.2.circlepath")
                case .current, .cached:
                    if let outcome = viewModel.manualTimetableRefreshNotice {
                        Label(outcome.localizedMessage, systemImage: "checkmark.circle.fill")
                            .accessibilityIdentifier("timetable-manual-refresh-result")
                    } else if info.didUpdate {
                        Label(L10n.Sync.updated, systemImage: "checkmark.circle.fill")
                            .accessibilityIdentifier("timetable-update-notice")
                    }
                }

                if let date = viewModel.timetableLastUpdatedAt {
                    Text(L10n.Sync.lastUpdated(date.formatted(date: .abbreviated, time: .shortened)))
                        .accessibilityIdentifier("timetable-last-updated")
                } else if info.connection == .cached || info.connection == .syncing {
                    Text(info.fallbackText)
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
