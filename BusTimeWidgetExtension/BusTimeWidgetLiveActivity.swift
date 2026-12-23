import ActivityKit
import AppIntents
import WidgetKit
import SwiftUI

struct BusTimeWidgetLiveActivity: Widget {
    /// 残り時間は通常の情報色です。表示場所で警告の意味を変えません。
    /// ロック画面では外観に合わせて濃さを変え、常に黒いDynamic Islandでは明るい色を使います。
    private let countdownColor = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.45, green: 0.75, blue: 0.98, alpha: 1)
            : UIColor(red: 0.08, green: 0.38, blue: 0.60, alpha: 1)
    })
    private let islandCountdownColor = Color(red: 0.45, green: 0.75, blue: 0.98)
    /// 展開表示で使う、いちばん大きな文字サイズです。高さに上限があり、これより大きいと残り時間の下端が切れます。
    private let islandTextSizes = ...DynamicTypeSize.xxLarge

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BusActivityAttributes.self) { context in
            VStack(spacing: 10) {
                HStack(alignment: .center) {
                    // 左側: ルート情報と時刻
                    VStack(alignment: .leading, spacing: 6) {
                        Text(context.attributes.routeName)
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    
                        HStack(alignment: .lastTextBaseline, spacing: 6) {
                            Text(context.attributes.busDepartureTime)
                                .font(.title2.bold())
                                .foregroundStyle(.primary)
                        
                            Image(systemName: "arrow.right")
                                .font(.subheadline.bold())
                                .foregroundStyle(.secondary)
                        
                            Text(context.attributes.busArrivalTime)
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                
                    .layoutPriority(1)
                    Spacer(minLength: 10)
                
                    // 右側: 出発までの時間を、秒を含まない時間・分表記で表示
                    VStack(alignment: .trailing, spacing: 0) {
                        if context.showsDeparted {
                            Text(L10n.Remaining.departed)
                                .font(.headline.bold())
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.gray.opacity(0.2))
                                .clipShape(Capsule())
                        } else {
                            Text(L10n.Widget.untilDeparture)
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                        
                            RemainingDepartureTimeText(
                                departureDate: context.attributes.departureDate,
                                showsSeconds: context.attributes.startedFromControl == true
                            )
                                .font(.headline.bold())
                                .foregroundColor(countdownColor)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }

                if context.attributes.hasLaterBus == true {
                    LaterBusButton(activityID: context.activityID, tint: countdownColor)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

        } dynamicIsland: { context in
            DynamicIsland {
                // 停留所の名前はカメラの両脇に置き、時刻と道、残り時間は下の段にまとめます。
                DynamicIslandExpandedRegion(.leading) {
                    IslandStopName(name: context.attributes.originName)
                        .dynamicTypeSize(islandTextSizes)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    IslandStopName(name: context.attributes.destinationName)
                        .dynamicTypeSize(islandTextSizes)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        IslandJourney(
                            departure: context.attributes.busDepartureTime,
                            arrival: context.attributes.busArrivalTime,
                            hasDeparted: context.showsDeparted
                        )
                        IslandStatusRow(
                            activityID: context.activityID, attributes: context.attributes,
                            hasDeparted: context.showsDeparted, tint: islandCountdownColor
                        )
                    }
                    .dynamicTypeSize(islandTextSizes)
                }
            } compactLeading: {
                Image(systemName: "bus.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.blue)
            } compactTrailing: {
                if !context.showsDeparted {
                    RemainingDepartureTimeText(
                        departureDate: context.attributes.departureDate,
                        showsSeconds: context.attributes.startedFromControl == true
                    )
                        .foregroundColor(islandCountdownColor)
                        .font(.system(size: 13, weight: .semibold).width(.condensed))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        // タイマーが提案幅いっぱいに広がらないよう、カメラ側に寄せる。
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: 36, alignment: .leading)
                } else {
                    Text(verbatim: "--")
                }
            } minimal: {
                Image(systemName: "bus.fill")
                    .foregroundColor(.blue)
            }
        }
    }
}

/// 乗り遅れたときや見送るときに、アプリを開かずに1本あとの便へ切り替えるボタンです。
/// 出発したあとも、次にアプリを開くまで表示が残るあいだは使えます。
private struct LaterBusButton: View {
    let activityID: String
    let tint: Color

    var body: some View {
        Button(intent: SwitchToLaterBusIntent(activityID: activityID)) {
            Label(L10n.BusControl.later, systemImage: "forward.end.fill")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(tint.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Dynamic Islandの展開表示

/// カメラの脇に置く停留所の名前です。すぐ下の時刻に寄せます。
private struct IslandStopName: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.top, 14)
    }
}

/// 出発と到着の時刻を道でつなぎます。これから向かう側の時刻を白く見せます。
/// 出発前のバスは出発地で待ち、出発後は道の途中に出ます。実際の走行位置ではありません。
private struct IslandJourney: View {
    let departure: String
    let arrival: String
    let hasDeparted: Bool

    var body: some View {
        HStack(spacing: 9) {
            time(departure, isNext: !hasDeparted)
            if hasDeparted { lane }
            Image(systemName: "bus.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityHidden(true)
            lane
            Circle()
                .strokeBorder(.secondary, lineWidth: 2)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            time(arrival, isNext: hasDeparted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Result.a11yTimeRow(departure, arrival))
    }

    private func time(_ value: String, isNext: Bool) -> some View {
        Text(value)
            .font(.system(.title2, design: .rounded).weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(isNext ? .primary : .secondary)
            .lineLimit(1)
            .fixedSize()
    }

    private var lane: some View {
        IslandLane()
            .stroke(.tertiary, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.5, 5]))
            .frame(height: 2)
            .accessibilityHidden(true)
    }
}

/// 道の点線です。
private struct IslandLane: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// 残り時間と「1本あとの便へ」を並べる段です。
/// 文字を大きくしていて幅が足りないときは、ボタンを記号だけにして残り時間を優先します。
private struct IslandStatusRow: View {
    /// 「3時間 21分」とボタンの文字が1段に収まる、いちばん大きな文字サイズです。
    /// 数え進む文字は幅が広めに見積もられ、`ViewThatFits`では標準の大きさでも記号だけになるため、サイズで決めます。
    private static let largestTitledSize = DynamicTypeSize.xLarge

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let activityID: String
    let attributes: BusActivityAttributes
    let hasDeparted: Bool
    let tint: Color

    var body: some View {
        if attributes.hasLaterBus == true {
            HStack(spacing: 12) {
                countdown(fillsRow: false)
                IslandLaterBusButton(
                    activityID: activityID, tint: tint, isProminent: hasDeparted,
                    showsTitle: dynamicTypeSize <= Self.largestTitledSize
                )
            }
        } else {
            countdown(fillsRow: true)
        }
    }

    private func countdown(fillsRow: Bool) -> some View {
        IslandCountdown(
            departureDate: attributes.departureDate, showsSeconds: attributes.startedFromControl == true,
            hasDeparted: hasDeparted, fillsRow: fillsRow, tint: tint
        )
    }
}

/// 出発までの残り時間です。展開表示の中でいちばん大きく、色も付けます。
private struct IslandCountdown: View {
    let departureDate: Date
    let showsSeconds: Bool
    let hasDeparted: Bool
    /// ボタンが並ばないときは、見出しと残り時間を左右に分けて段の幅を使います。
    let fillsRow: Bool
    let tint: Color

    var body: some View {
        Group {
            if hasDeparted {
                Text(L10n.Remaining.departed)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else if fillsRow {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    caption.fixedSize()
                    remaining
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    caption
                    remaining.multilineTextAlignment(.leading)
                }
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var caption: some View {
        Text(L10n.Widget.untilDeparture)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
    }

    private var remaining: some View {
        RemainingDepartureTimeText(departureDate: departureDate, showsSeconds: showsSeconds)
            .font(.system(.title, design: .rounded).weight(.bold))
            .monospacedDigit()
            .foregroundStyle(tint)
    }
}

/// 展開表示で使う「1本あとの便へ」です。乗り遅れたあとは、次にすることとして目立たせます。
private struct IslandLaterBusButton: View {
    let activityID: String
    let tint: Color
    let isProminent: Bool
    let showsTitle: Bool

    var body: some View {
        Button(intent: SwitchToLaterBusIntent(activityID: activityID)) {
            HStack(spacing: 6) {
                Image(systemName: "forward.end.fill")
                if showsTitle { Text(L10n.BusControl.later) }
            }
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(isProminent ? Color.black : .white)
            .padding(.horizontal, 14)
            .frame(minWidth: 52, minHeight: 44)
            .background(isProminent ? tint : Color.white.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(L10n.BusControl.later)
    }
}

private extension ActivityViewContext where Attributes == BusActivityAttributes {
    /// 残り時間の代わりに「出発済み」を出すかどうかです。
    var showsDeparted: Bool {
        let hasPassedStaleDate: Bool
        if #available(iOS 16.2, *) {
            hasPassedStaleDate = isStale
        } else {
            hasPassedStaleDate = false
        }
        return attributes.showsDeparted(state: state, isStale: hasPassedStaleDate, now: .now)
    }
}

/// 出発までの残り時間です。
///
/// Live Activityは一度描いた内容を保存して表示するため、`TimelineView`では描き直されません。
/// アプリが停止していても減っていくよう、システムが時刻に合わせて数え進める表示を使います。
private struct RemainingDepartureTimeText: View {
    let departureDate: Date
    let showsSeconds: Bool

    /// 数え始める時刻です。描いた時点から出発時刻までを数えます。
    private var countdownStart: Date {
        min(.now, departureDate)
    }

    var body: some View {
        if #available(iOS 18.0, *) {
            // コントロールから開始した直近の便では、発車直前も残り秒数を確認できます。
            Text(
                .currentDate,
                format: .timer(
                    countingDownIn: countdownStart..<departureDate,
                    showsHours: true,
                    maxFieldCount: 2,
                    maxPrecision: .seconds(showsSeconds ? 1 : 60)
                )
            )
        } else {
            // iOS 18より前には分単位で数え進める表示がないため、秒を含むタイマーで代替します。
            // 止まったままの表示より、減っていく表示を優先します。
            Text(
                timerInterval: countdownStart...departureDate,
                countsDown: true,
                showsHours: true
            )
            .monospacedDigit()
        }
    }
}
