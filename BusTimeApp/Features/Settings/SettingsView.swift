import SwiftUI

struct SettingsView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.sky) private var sky
  @Environment(\.skyWeather) private var skyWeather
  @ObservedObject var viewModel: SettingsViewModel
  @ObservedObject var weatherViewModel: WeatherViewModel
  @ObservedObject var notificationViewModel: NotificationViewModel
  let timetableSnapshots: [String: TimetableSnapshot]
  @State private var isShowingInquiry = false

  var body: some View {
    NavigationStack {
      ScrollView(showsIndicators: false) {
        VStack(alignment: .leading, spacing: SkyMetrics.sectionSpacing) {
          appearanceCard
          cardOpacityCard
          liveActivityCard
          supportCard
          legalCard
        }
        .padding(.horizontal, SkyMetrics.screenPadding)
        .padding(.top, 16)
        .padding(.bottom, 32)
      }
      .background(SkyBackground())
      .navigationTitle(L10n.Settings.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .navigationBarTrailing) {
          Button(L10n.Common.done) { dismiss() }
            .fontWeight(.semibold)
            .foregroundStyle(sky.accentReadable)
        }
      }
      .onAppear {
        viewModel.refreshLiveActivityAvailability()
      }
      .sheet(isPresented: $isShowingInquiry) {
        InquiryView(tripReport: nil)
          .environment(\.sky, sky)
          .environment(\.skyWeather, skyWeather)
          .environment(\.skyCardOpacity, viewModel.cardOpacity)
          .presentationDragIndicator(.visible)
      }
    }
    // この画面自身のカードにも、選んでいる濃さをその場で反映します。
    .environment(\.skyCardOpacity, viewModel.cardOpacity)
  }

  /// 時刻に連動する配色について説明するカードです。設定項目ではなく案内です。
  private var appearanceCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      SkySectionLabel(text: L10n.Settings.appearanceSection)

      Text(L10n.Settings.appearanceTitle)
        .dynamicFont(size: 18, relativeTo: .title3, weight: .semibold, design: .rounded)
        .foregroundStyle(sky.ink)
        .fixedSize(horizontal: false, vertical: true)

      Text(L10n.Settings.appearanceDescription)
        .dynamicFont(size: 13, relativeTo: .footnote, weight: .regular)
        .foregroundStyle(sky.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)

      Picker(
        L10n.Settings.appearanceMode,
        selection: Binding(
          get: { viewModel.appearancePreference },
          set: viewModel.setAppearancePreference
        )
      ) {
        ForEach(AppearancePreference.allCases) { preference in
          Text(preference.title).tag(preference)
        }
      }
      .pickerStyle(.menu)
      .tint(sky.accent)

      skyPreviewStrip

      if let weatherStatusMessage {
        SkyNoticeRow(message: weatherStatusMessage, systemImage: "cloud.rain")
      }

      Text(L10n.Settings.weatherNotice)
        .dynamicFont(size: 12, relativeTo: .caption, weight: .regular)
        .foregroundStyle(sky.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)

      VStack(alignment: .leading, spacing: 4) {
        Link(L10n.Settings.weatherAttribution, destination: URL(string: "https://open-meteo.com/")!)
        Link("CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
      }
      .dynamicFont(size: 12, relativeTo: .caption, weight: .medium)
      .tint(sky.accentReadable)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard()
  }

  /// 天気の取得状況です。まだ一度も取得していないときは、下の説明だけで足りるのでnilです。
  private var weatherStatusMessage: String? {
    guard let lastUpdate = weatherViewModel.lastSuccessfulUpdate else {
      return weatherViewModel.hasFailedRecently ? L10n.Settings.weatherUnavailable : nil
    }

    let formatter = DateFormatter()
    formatter.calendar = AppCalendar.japan
    formatter.timeZone = AppCalendar.timeZone
    formatter.dateStyle = AppCalendar.japan.isDate(lastUpdate, inSameDayAs: AppDate.now())
      ? .none
      : .short
    formatter.timeStyle = .short
    let time = formatter.string(from: lastUpdate)
    return weatherViewModel.hasFailedRecently
      ? L10n.Settings.weatherCached(time)
      : L10n.Settings.weatherUpdated(time)
  }

  /// 1日の色の移り変わりを小さな帯で示します。
  private var skyPreviewStrip: some View {
    let previewHours: [(hour: Double, label: String)] = [
      (7, L10n.Settings.previewMorning),
      (12, L10n.Settings.previewNoon),
      (17.5, L10n.Settings.previewEvening),
      (22, L10n.Settings.previewNight)
    ]

    return HStack(spacing: 8) {
      ForEach(previewHours, id: \.hour) { item in
        VStack(spacing: 8) {
          // 日付は背景本体と同じものを使い、今日の背景と同じ空の移り変わりを見せます。
          SkyCanvas()
            .environment(\.sky, SkyPalette.at(hour: item.hour, day: sky.day))
            .frame(height: 80)
            .clipShape(RoundedRectangle(cornerRadius: SkyMetrics.controlRadius, style: .continuous))

          Text(item.label)
            .dynamicFont(size: 12, relativeTo: .caption, weight: .medium)
            .foregroundStyle(sky.inkSecondary)
        }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(L10n.Settings.previewAccessibility)
  }

  /// カードの地の濃さを選ぶカードです。
  private var cardOpacityCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      SkySectionLabel(text: L10n.Settings.cardOpacitySection)

      Text(L10n.Settings.cardOpacityDescription)
        .dynamicFont(size: 13, relativeTo: .footnote, weight: .regular)
        .foregroundStyle(sky.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)

      HStack(spacing: 12) {
        Text(L10n.Settings.cardOpacityLight)
          .dynamicFont(size: 12, relativeTo: .caption, weight: .medium)
          .foregroundStyle(sky.inkSecondary)

        Slider(
          value: Binding(
            get: { viewModel.cardOpacity },
            set: viewModel.setCardOpacity
          ),
          in: SkyCardOpacity.minimum...SkyCardOpacity.maximum
        )
        .tint(sky.accent)
        .accessibilityLabel(L10n.Settings.cardOpacitySection)

        Text(L10n.Settings.cardOpacityDense)
          .dynamicFont(size: 12, relativeTo: .caption, weight: .medium)
          .foregroundStyle(sky.inkSecondary)
      }

      SkyNoticeRow(message: L10n.Settings.cardOpacityNotice)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard()
  }

  private var supportCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      SkySectionLabel(text: L10n.Settings.supportSection)

      Text(L10n.Settings.contactDescription)
        .dynamicFont(size: 13, relativeTo: .footnote, weight: .regular)
        .foregroundStyle(sky.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)

      Button {
        isShowingInquiry = true
      } label: {
        HStack {
          Label(L10n.Settings.contactButton, systemImage: "exclamationmark.bubble")
            .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
            .foregroundStyle(sky.accentReadable)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
          Spacer()
          Image(systemName: "chevron.right")
            .font(.caption.weight(.medium))
            .foregroundStyle(sky.inkSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: SkyMetrics.minimumTapSize, alignment: .leading)
      }
      .buttonStyle(SkyPressStyle())
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard()
  }

  private var legalCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      SkySectionLabel(text: L10n.Settings.legalSection)
      Link(destination: URL(string: "https://hr0101.dev/apps/bustimeapp/privacy/")!) {
        Label(L10n.Settings.privacyPolicy, systemImage: "arrow.up.right.square")
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 8)
      }
      Link(destination: URL(string: "https://hr0101.dev/apps/bustimeapp/terms/")!) {
        Label(L10n.Settings.termsOfUse, systemImage: "arrow.up.right.square")
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 8)
      }
      Text(L10n.Settings.legalWebsiteNotice)
        .dynamicFont(size: 12, relativeTo: .caption, weight: .regular)
        .foregroundStyle(sky.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .tint(sky.accentReadable)
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard()
  }

  private var liveActivityCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      SkySectionLabel(text: L10n.Settings.notificationsSection)

      Toggle(
        isOn: Binding(
          get: { viewModel.prefersLiveActivity },
          set: viewModel.setLiveActivityEnabled
        )
      ) {
        VStack(alignment: .leading, spacing: 4) {
          Text(L10n.Settings.liveActivityToggle)
            .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
            .foregroundStyle(sky.ink)
          Text(L10n.Settings.liveActivityDescription)
            .dynamicFont(size: 12, relativeTo: .caption, weight: .regular)
            .foregroundStyle(sky.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .tint(sky.accent)
      .disabled(!viewModel.isLiveActivityAvailable)

      if viewModel.isLiveActivityAvailable {
        SkyNoticeRow(message: L10n.Settings.liveActivityAvailable)
      } else {
        SkyNoticeRow(
          message: L10n.Options.liveActivityUnavailable,
          systemImage: "exclamationmark.circle.fill",
          isWarning: true
        )
      }

      closureNoticeToggle
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .skyCard()
  }

  @ViewBuilder
  private var closureNoticeToggle: some View {
    Toggle(
      isOn: Binding(
        get: { notificationViewModel.wantsClosureNotice },
        set: { isEnabled in
          Task {
            await notificationViewModel.setClosureNoticeEnabled(isEnabled, snapshots: timetableSnapshots)
          }
        }
      )
    ) {
      VStack(alignment: .leading, spacing: 4) {
        Text(L10n.Settings.closureNoticeToggle)
          .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
          .foregroundStyle(sky.ink)
        Text(L10n.Settings.closureNoticeDescription)
          .dynamicFont(size: 12, relativeTo: .caption, weight: .regular)
          .foregroundStyle(sky.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .tint(sky.accent)
    .accessibilityIdentifier("closure-notice-toggle")

    if notificationViewModel.wantsClosureNotice, notificationViewModel.permissionStatus == .denied {
      SkyNoticeRow(
        message: L10n.Permission.denied,
        systemImage: "exclamationmark.circle.fill",
        isWarning: true
      )
      Button(L10n.LiveActivity.openSettings, action: notificationViewModel.openNotificationSettings)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(sky.accentReadable)
        .frame(minHeight: SkyMetrics.minimumTapSize)
    }
  }
}
