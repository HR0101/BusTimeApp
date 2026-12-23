import SwiftUI

struct TutorialView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.sky) private var sky
  @StateObject private var viewModel = TutorialViewModel()
  let onComplete: () -> Void

  init(onComplete: @escaping () -> Void = {}) {
    self.onComplete = onComplete
  }

  var body: some View {
    VStack(spacing: 0) {
      header

      TabView(selection: $viewModel.currentPage) {
        ForEach(viewModel.pages) { page in
          TutorialPage(page: page)
            .tag(page.id)
        }
      }
      .tabViewStyle(.page(indexDisplayMode: .always))
      .indexViewStyle(.page(backgroundDisplayMode: .always))

      advanceButton
    }
    .background(sky.surfaceOpaque.opacity(0.86).ignoresSafeArea())
    .background(SkyBackground())
  }

  private var header: some View {
    HStack {
      SkySectionLabel(text: L10n.Tutorial.section)
      Spacer()
      SkyIconButton(
        systemImage: "xmark",
        accessibilityLabel: L10n.Tutorial.closeAccessibility
      ) {
        dismiss()
      }
    }
    .padding(.horizontal, SkyMetrics.screenPadding)
    .padding(.top, 16)
  }

  private var advanceButton: some View {
    GuideButton(
      title: viewModel.isLastPage ? L10n.Tutorial.start : L10n.Tutorial.next,
      systemImage: viewModel.isLastPage ? "checkmark" : "arrow.right"
    ) {
      if viewModel.isLastPage {
        onComplete()
        dismiss()
      } else {
        viewModel.nextPage()
      }
    }
  }
}

/// 案内の画面の下に置く、先へ進むボタンです。
private struct GuideButton: View {
  @Environment(\.sky) private var sky
  let title: String
  let systemImage: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack {
        Text(title)
        Spacer()
        Image(systemName: systemImage)
      }
      .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
      .foregroundStyle(sky.accentInk)
      .padding(.horizontal, 20)
      .frame(maxWidth: .infinity, minHeight: 52)
      .background(
        RoundedRectangle(cornerRadius: SkyMetrics.innerRadius, style: .continuous)
          .fill(sky.accent)
      )
    }
    .buttonStyle(SkyPressStyle())
    .padding(.horizontal, SkyMetrics.screenPadding)
    .padding(.bottom, 24)
  }
}

/// 更新して最初に開いたときだけ出す、新機能の案内です。
///
/// 急いでいる人がすぐ閉じられるよう、ページを分けずに1画面へまとめます。
struct WhatsNewView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.sky) private var sky
  @Environment(\.dynamicTypeSize) private var size

  private struct Feature: Identifiable {
    let systemImage: String
    let title: String
    let usage: String
    var id: String { systemImage }
  }

  private let features = [
    Feature(systemImage: "repeat", title: L10n.WhatsNew.routineTitle, usage: L10n.WhatsNew.routineUsage),
    Feature(systemImage: "forward.end.fill", title: L10n.WhatsNew.laterTitle, usage: L10n.WhatsNew.laterUsage),
    Feature(systemImage: "calendar", title: L10n.WhatsNew.closureTitle, usage: L10n.WhatsNew.closureUsage),
    Feature(systemImage: "umbrella.fill", title: L10n.WhatsNew.rainTitle, usage: L10n.WhatsNew.rainUsage),
    Feature(systemImage: "photo", title: L10n.WhatsNew.backgroundTitle, usage: L10n.WhatsNew.backgroundUsage)
  ]

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          Text(L10n.WhatsNew.title(AppCoordinator.whatsNewVersion))
            .font(.title2.bold())
            .accessibilityAddTraits(.isHeader)
          ForEach(features) { feature in
            row(feature)
          }
        }
        .foregroundStyle(sky.ink)
        .padding(.horizontal, SkyMetrics.screenPadding)
        .padding(.top, 32)
        .padding(.bottom, 24)
        .frame(maxWidth: SkyMetrics.contentMaxWidth, alignment: .leading)
      }
      .accessibilityIdentifier("whats-new")

      GuideButton(title: L10n.WhatsNew.start, systemImage: "checkmark") { dismiss() }
        .padding(.top, 8)
    }
    .background(sky.surfaceOpaque.opacity(0.86).ignoresSafeArea())
    .background(SkyBackground())
  }

  private func row(_ feature: Feature) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      // 文字を大きくしているときは、飾りの記号を省いて文章の幅を確保します。
      if !size.isAccessibilitySize {
        Image(systemName: feature.systemImage)
          .font(.headline)
          .foregroundStyle(sky.accentReadable)
          .frame(width: 28)
          .accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(feature.title).font(.headline)
        Text(feature.usage).font(.subheadline).foregroundStyle(sky.inkSecondary)
      }
      .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
  }
}

private struct TutorialPage: View {
  @Environment(\.sky) private var sky
  @Environment(\.dynamicTypeSize) private var size
  let page: TutorialViewModel.Page

  // 練習中の操作はホームの検索条件や通知センターに渡さない。
  @State private var route = BusRoute.mansionToStation
  @State private var toolbarHint = L10n.Tutorial.toolbar
  @State private var search = HomeTripSearch()
  @State private var filter = TripFilter.all
  @State private var reminder: Int?
  @State private var now = AppDate.now()

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        Text(page.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
        Text(page.description).font(.body)
        switch page.id {
        case 0:
          HomeHeaderBar(
            hasScheduledNotification: false,
            notificationAction: { toolbarHint = L10n.Tutorial.bell },
            settingsAction: { toolbarHint = L10n.Tutorial.gear },
            helpAction: { toolbarHint = L10n.Tutorial.help }
          )
          Text(toolbarHint).font(.subheadline).accessibilityIdentifier("guide-toolbar-hint")
          RouteSelectionRow(
            selectedOrigin: route.origin,
            selectedDestination: route.destination,
            availableOrigins: BusStop.allCases.filter { BusRoute.route(from: $0, to: route.destination) != nil },
            availableDestinations: BusStop.allCases.filter { BusRoute.route(from: route.origin, to: $0) != nil },
            selectOrigin: { route = BusRoute.route(from: $0, to: route.destination) ?? route },
            selectDestination: { route = BusRoute.route(from: route.origin, to: $0) ?? route },
            canSwapEndpoints: BusRoute.route(from: route.destination, to: route.origin) != nil,
            swapEndpoints: { route = BusRoute.route(from: route.destination, to: route.origin) ?? route }
          )
          .frame(maxWidth: .infinity, alignment: .leading)
          .skyCard(padding: 12)
          hint("clock.fill", L10n.Tutorial.timetable)
        case 1:
          ServiceDayTimeCard(search: $search, tripFilter: $filter, now: now)
          hint("clock.arrow.circlepath", L10n.Tutorial.reset)
          hint("line.3.horizontal.decrease.circle", L10n.Tutorial.filter)
        default:
          reminderDemo
          hint("bell", L10n.Tutorial.alerts)
        }
        Text(page.id == 2 ? L10n.Tutorial.sample : L10n.Tutorial.practice)
          .font(.footnote).foregroundStyle(sky.inkSecondary)
      }
      .foregroundStyle(sky.ink)
      .padding(.horizontal, SkyMetrics.screenPadding)
      .padding(.top, 12)
      .padding(.bottom, 48)
      .frame(maxWidth: SkyMetrics.contentMaxWidth, alignment: .leading)
    }
    .accessibilityIdentifier("guide-page-\(page.id)")
  }

  private func hint(_ symbol: String, _ message: String) -> some View {
    Label(message, systemImage: symbol)
      .font(.subheadline)
      .fixedSize(horizontal: false, vertical: true)
  }

  private var reminderDemo: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(L10n.When.best).font(.headline)
      DynamicTypeStack(spacing: 8) {
        TripEndpointTime(stop: BusStop.mansion.rawValue, text: "8:00", suffix: L10n.Result.departureSuffix)
        if !size.isAccessibilitySize {
          Spacer(minLength: 0)
          Image(systemName: "arrow.right").font(.caption).accessibilityHidden(true)
          Spacer(minLength: 0)
        }
        TripEndpointTime(stop: BusStop.station.rawValue, text: "8:08", suffix: L10n.Result.arrivalSuffix)
      }
      Menu {
        ForEach([5, 10, 15], id: \.self) { minutes in
          Button(L10n.Options.minutesBefore(minutes)) { reminder = minutes }
        }
      } label: {
        Label(reminder.map(L10n.Options.minutesBefore) ?? L10n.Result.notify, systemImage: "bell")
          .font(.subheadline.bold()).padding(.horizontal, 14).frame(minHeight: 44)
          .foregroundStyle(sky.accentInk)
          .background(sky.accent, in: RoundedRectangle(cornerRadius: SkyMetrics.innerRadius))
      }
      .accessibilityIdentifier("guide-reminder")
    }.skyCard(padding: 16)
  }
}
