import SwiftUI

struct NotificationManagementView: View {
  @ObservedObject var viewModel: NotificationViewModel
  let liveActivityTrip: String?
  let onEndLiveActivity: () -> Void
  let onCancel: ([ScheduledBusNotification]) -> Void

  @Environment(\.dismiss) private var dismiss
  @Environment(\.sky) private var sky

  var body: some View {
    NavigationStack {
      ScrollView(showsIndicators: false) {
        VStack(alignment: .leading, spacing: SkyMetrics.sectionSpacing) {
          permissionCard
          liveActivityCard
          if !viewModel.routineNotices.isEmpty { routineNotices }
          localNotifications
        }
        .padding(.horizontal, SkyMetrics.screenPadding)
        .padding(.top, 16)
        .padding(.bottom, 32)
      }
      .background(SkyBackground())
      .navigationTitle(L10n.Manage.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .navigationBarTrailing) {
          Button(L10n.Common.close) { dismiss() }
            .fontWeight(.semibold)
            .foregroundStyle(sky.accentReadable)
        }
      }
    }
  }

  private var isAuthorized: Bool {
    viewModel.permissionStatus == .authorized
  }

  private var permissionCard: some View {
    DynamicTypeStack(verticalAlignment: .top, spacing: 12) {
      Image(systemName: isAuthorized ? "checkmark.circle.fill" : "bell.slash.fill")
        .dynamicFont(size: 20, relativeTo: .title3, weight: .medium)
        .foregroundStyle(isAuthorized ? sky.positive : sky.warning)

      VStack(alignment: .leading, spacing: 4) {
        Text(viewModel.permissionStatus.title)
          .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
          .foregroundStyle(sky.ink)
          .fixedSize(horizontal: false, vertical: true)

        Text(L10n.Manage.permissionMessage)
          .dynamicFont(size: 12, relativeTo: .caption, weight: .regular)
          .foregroundStyle(sky.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)

        if viewModel.permissionStatus == .denied {
          Button(L10n.Manage.openNotificationSettings, action: viewModel.openNotificationSettings)
            .dynamicFont(size: 13, relativeTo: .footnote, weight: .medium, design: .rounded)
            .foregroundStyle(sky.accentReadable)
            .frame(minHeight: SkyMetrics.minimumTapSize, alignment: .leading)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard()
  }

  private var liveActivityCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      SkySectionLabel(text: "Live Activity")

      if let liveActivityTrip {
        // 通知が鳴ったあとは下の一覧から消えるため、どの便の表示かをここでも示します。
        Text(liveActivityTrip)
          .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
          .foregroundStyle(sky.ink)
          .fixedSize(horizontal: false, vertical: true)

        Text(L10n.Manage.liveActivityShowing)
          .dynamicFont(size: 13, relativeTo: .footnote, weight: .regular)
          .foregroundStyle(sky.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)

        Button(L10n.Manage.endLiveActivity, action: onEndLiveActivity)
          .dynamicFont(size: 14, relativeTo: .subheadline, weight: .medium, design: .rounded)
          .foregroundStyle(sky.ink)
          .frame(minHeight: SkyMetrics.minimumTapSize, alignment: .leading)
      } else {
        Text(L10n.Manage.noLiveActivity)
          .dynamicFont(size: 13, relativeTo: .footnote, weight: .regular)
          .foregroundStyle(sky.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard()
  }

  private var routineNotices: some View {
    VStack(alignment: .leading, spacing: 12) {
      SkySectionLabel(text: L10n.Routine.section)
        .frame(maxWidth: .infinity, alignment: .leading)
        .skyCaptionSurface(sky)

      ForEach(viewModel.routineNotices) { notice in
        routineRow(for: notice)
      }
    }
  }

  private func routineRow(for notice: RoutineBusNotice) -> some View {
    DynamicTypeStack(verticalAlignment: .top, spacing: 12) {
      Image(systemName: "repeat")
        .dynamicFont(size: 16, relativeTo: .body, weight: .medium)
        .foregroundStyle(sky.accentReadable)
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 4) {
        Text(notice.busDescription)
          .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
          .foregroundStyle(sky.ink)
          .fixedSize(horizontal: false, vertical: true)
        Text(viewModel.unconfirmedRoutineIDs.contains(notice.id)
          ? L10n.Routine.requested(notice.minutesBefore)
          : L10n.Routine.rowTiming(notice.minutesBefore))
          .dynamicFont(size: 12, relativeTo: .caption, weight: .medium)
          .foregroundStyle(sky.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)
        RoutineStatusText(
          notice: notice,
          nextDate: viewModel.nextRoutineAlert(for: notice)?.notificationDate,
          updateFailed: viewModel.unconfirmedRoutineIDs.contains(notice.id)
        )
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      Button {
        Task { await viewModel.removeRoutine(notice) }
      } label: {
        Image(systemName: "trash")
          .dynamicFont(size: 16, relativeTo: .body, weight: .regular)
          .foregroundStyle(sky.warning)
          .scaledTapTarget()
      }
      .buttonStyle(SkyPressStyle())
      .accessibilityLabel(L10n.Routine.remove)
    }
    .skyCard(radius: 16, padding: 16)
  }

  private var localNotifications: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 8) {
        DynamicTypeStack(spacing: 8) {
          SkySectionLabel(text: L10n.Options.standardSection)
            .frame(maxWidth: .infinity, alignment: .leading)
          if !viewModel.scheduledNotifications.isEmpty {
            Button {
              onCancel(viewModel.scheduledNotifications)
            } label: {
              Text(L10n.Manage.clearAll)
                .dynamicFont(size: 13, relativeTo: .footnote, weight: .medium, design: .rounded)
                .foregroundStyle(sky.ink)
                .frame(minHeight: SkyMetrics.minimumTapSize)
                .contentShape(Rectangle())
            }
          }
        }

        if viewModel.scheduledNotifications.isEmpty {
          Text(L10n.Manage.empty)
            .dynamicFont(size: 14, relativeTo: .subheadline, weight: .regular)
            .foregroundStyle(sky.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .skyCaptionSurface(sky)

      ForEach(viewModel.scheduledNotifications) { item in
        notificationRow(for: item)
      }
    }
  }

  private func notificationRow(for item: ScheduledBusNotification) -> some View {
    DynamicTypeStack(verticalAlignment: .top, spacing: 12) {
      Image(systemName: "bell.fill")
        .dynamicFont(size: 16, relativeTo: .body, weight: .medium)
        .foregroundStyle(sky.accentReadable)

      VStack(alignment: .leading, spacing: 4) {
        Text(item.busDescription)
          .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
          .foregroundStyle(sky.ink)
          .fixedSize(horizontal: false, vertical: true)
        Text(L10n.Manage.notificationRow(item.notificationDescription))
          .dynamicFont(size: 12, relativeTo: .caption, weight: .medium)
          .foregroundStyle(sky.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)
        Text(item.routeName)
          .dynamicFont(size: 12, relativeTo: .caption, weight: .regular)
          .foregroundStyle(sky.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      Button {
        onCancel([item])
      } label: {
        Image(systemName: "trash")
          .dynamicFont(size: 16, relativeTo: .body, weight: .regular)
          .foregroundStyle(sky.warning)
          .scaledTapTarget()
      }
      .buttonStyle(SkyPressStyle())
      .accessibilityLabel(L10n.Manage.cancelOne)
    }
    .skyCard(radius: 16, padding: 16)
  }
}
