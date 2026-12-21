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

enum TimetableEmptyPhase: Equatable { case loading, offline, unavailable, retry }

extension TimetableSyncInfo {
    /// 保存済みダイヤが無いときの表示。初回同期前(.cached)は読み込み中として扱う。
    var emptyPhase: TimetableEmptyPhase {
        switch connection {
        case .cached, .syncing: .loading
        case .offline: .offline
        case .unavailable: .unavailable
        case .current: .retry
        }
    }
}

/// Connection and freshness stay visible while saved timetables remain usable.
struct TimetableSyncBanner: View {
    @Environment(\.sky) private var sky
    @ObservedObject var viewModel: HomeViewModel

    private var info: TimetableSyncInfo { viewModel.timetableSyncInfo }

    var body: some View {
        let updatedAt = viewModel.timetableLastUpdatedAt
        let sourceRevisionDate = viewModel.timetableSourceRevisionDate
        if viewModel.hasTimetableAPI, viewModel.hasTimetableData {
            DynamicTypeStack(horizontalAlignment: .trailing, verticalAlignment: .top, spacing: 12) {
              VStack(alignment: .leading, spacing: 8) {
                if let date = updatedAt {
                    let displayDate = date.formatted(date: .abbreviated, time: .shortened)
                    let labels = if sourceRevisionDate == nil {
                        (L10n.Sync.lastUpdated(displayDate), L10n.Sync.lastUpdatedWrapped(displayDate))
                    } else {
                        (L10n.Sync.publishedUpdateAt(displayDate), L10n.Sync.publishedUpdateAtWrapped(displayDate))
                    }
                    dateLabel(
                        labels.0,
                        wrappingTo: labels.1,
                        identifier: "timetable-last-updated"
                    )
                } else if info.connection == .cached || info.connection == .syncing {
                    Text(info.fallbackText)
                }

                if let date = sourceRevisionDate {
                    let displayDate = date.formatted(Date.FormatStyle(
                        date: .abbreviated, time: .omitted, calendar: AppCalendar.japan,
                        timeZone: AppCalendar.timeZone
                    ))
                    dateLabel(
                        L10n.Sync.sourceRevisedOn(displayDate),
                        wrappingTo: L10n.Sync.sourceRevisedOnWrapped(displayDate),
                        identifier: "timetable-source-revised-on"
                    )
                }

                // 「最終確認」は端末が更新を確かめた時刻で、上のダイヤ日付とは別の意味です。
                if let verified = info.verifiedAt {
                    let displayDate = verified.formatted(Date.FormatStyle(
                        date: .abbreviated, time: .shortened, calendar: AppCalendar.japan,
                        timeZone: AppCalendar.timeZone
                    ))
                    Text(L10n.Sync.verifiedAt(displayDate))
                        .accessibilityIdentifier("timetable-verified-at")
                }

                // 日付を先頭に置き、通常の同期状態が変わってもカードの高さを保つ。
                ZStack(alignment: .topLeading) {
                    if updatedAt != nil {
                        ForEach([L10n.Sync.updating, L10n.Sync.downloaded, L10n.Sync.updated,
                                 L10n.Sync.unchanged], id: \.self) { text in
                            Label(text, systemImage: "checkmark.circle.fill")
                                .hidden()
                                .accessibilityHidden(true)
                        }
                    }
                    statusLabel
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if info.isStale(at: AppDate.now()) {
                    Label(L10n.Sync.stale, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(sky.warning)
                        .accessibilityIdentifier("timetable-stale-warning")
                }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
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

    @ViewBuilder
    private var statusLabel: some View {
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
    }

    private func dateLabel(_ label: String, wrappingTo wrappedLabel: String, identifier: String) -> some View {
        ViewThatFits(in: .horizontal) {
            Text(label)
                .fixedSize()
                .accessibilityIdentifier(identifier)
            Text(wrappedLabel)
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
        }
    }
}

/// 時刻表が1件もないとき、取得中は進捗、失敗時は再試行を出す空状態です。
struct TimetableEmptyState: View {
    @Environment(\.sky) private var sky
    @ObservedObject var viewModel: HomeViewModel

    var body: some View {
        if viewModel.hasTimetableAPI, !viewModel.hasTimetableData {
            let phase = viewModel.timetableSyncInfo.emptyPhase
            let syncing = phase == .loading
            VStack(spacing: 12) {
                if syncing {
                    ProgressView()
                    Text(L10n.Sync.loadingTitle).font(.headline)
                } else {
                    Image(systemName: "bus").imageScale(.large)
                    Text(L10n.Sync.emptyTitle).font(.headline)
                    Text(L10n.Sync.emptyMessage).font(.footnote).multilineTextAlignment(.center)
                    if phase == .offline || phase == .unavailable {
                        Text(phase == .offline ? L10n.Sync.offline : L10n.Sync.failed)
                            .font(.footnote)
                            .accessibilityIdentifier(phase == .offline ? "timetable-offline-status" : "timetable-sync-error")
                    }
                    Button(L10n.Sync.retry) {
                        Task { await viewModel.refreshTimetables(force: true) }
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("timetable-retry")
                }
            }
            .foregroundStyle(sky.ink)
            .frame(maxWidth: .infinity)
            .skyCard(padding: 16)
            .accessibilityElement(children: syncing ? .combine : .contain)
            .accessibilityIdentifier(syncing ? "timetable-loading" : "timetable-empty")
        }
    }
}
