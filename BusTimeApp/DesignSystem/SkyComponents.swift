import SwiftUI

/// 画面全体で共有する寸法です。値をここに集約し、画面ごとの数値のばらつきを防ぎます。
enum SkyMetrics {
  /// カードの角丸半径です。
  static let cardRadius: CGFloat = 20
  /// カード内側の余白です。背景のピクセルと同じ4pt格子に乗せます。
  static let cardPadding: CGFloat = 20
  /// カードの中に敷く面（説明の帯や選択の溝）の角丸半径です。
  static let innerRadius: CGFloat = 12
  /// ボタンや入力欄など、操作部品の角丸半径です。
  static let controlRadius: CGFloat = 8
  /// 画面左右の余白です。
  static let screenPadding: CGFloat = 20
  /// アクセシビリティ文字サイズ時の画面左右の余白です。
  static let compactScreenPadding: CGFloat = 12
  /// これより低い表示領域では、通知の操作が最初から見えるように配置を詰めます。
  /// iPhone SEだけが当てはまります。
  static let shortScreenHeight: CGFloat = 620
  /// 低い画面での、カード内側の余白です。
  static let shortScreenCardPadding: CGFloat = 10
  /// 低い画面での、カードや行の間隔です。
  static let shortScreenSpacing: CGFloat = 8
  /// カード同士の間隔です。
  static let sectionSpacing: CGFloat = 20
  /// タップ領域として確保する最小の一辺です。
  static let minimumTapSize: CGFloat = 44
  /// カード輪郭線の太さです。
  static let borderWidth: CGFloat = 1
  /// 一覧の下に空ける余白です。
  ///
  /// iOS 26のタブバーは中身の上に浮かんで重なります。
  /// 最後の行がその下に潜り込むと、半透明の帯ごしに読むことになるので、
  /// 帯をよけられるだけの余白を下に確保します。
  static let scrollBottomInset: CGFloat = 72
  /// 本文の横幅の上限です。
  ///
  /// iPadのように横に広い画面では、1列のまま画面いっぱいに広げると
  /// 1行が長くなりすぎて目で追いにくくなります。読みやすい幅で止めます。
  static let contentMaxWidth: CGFloat = 520
}

// MARK: - カード

/// カードの地の濃さの決め方をまとめたものです。
enum SkyCardOpacity {
  /// 設定できる濃さの下限です。地を1枚だけ塗った、最も背景が透ける状態です。
  static let minimum: Double = 0
  /// 設定できる濃さの上限です。
  static let maximum: Double = 1
  /// 初期値です。
  static let standard: Double = 0.75
  /// 文字が詰まった面で追加する濃さです。
  static let denseBoost: Double = 0.25

  /// 背景を隠す地をどれだけ効かせるかを返します。
  /// 1で背景が完全に隠れ、0で半透明の地だけになります。
  ///
  /// 「透明度を下げる」がオンのときは、設定の濃さにかかわらず地を敷き切ります。
  /// 背景の風景が透けること自体がこの設定で避けたいことなので、
  /// 濃さの好みより、読みやすさの求めを優先します。
  static func coverage(
    for value: Double,
    isDense: Bool,
    reduceTransparency: Bool = false
  ) -> Double {
    guard !reduceTransparency else { return maximum }

    let boosted = value + (isDense ? denseBoost : 0)
    return min(max(boosted, minimum), maximum)
  }
}

extension EnvironmentValues {
  /// iPhone SEのように縦が短い画面で、配置を詰めるかどうかです。
  @Entry var isShortScreen = false
}

private struct SkyCardOpacityKey: EnvironmentKey {
  static let defaultValue: Double = SkyCardOpacity.standard
}

extension EnvironmentValues {
  /// カードの地の濃さです。0が最も透け、1が最も濃くなります。設定画面で変えられます。
  var skyCardOpacity: Double {
    get { self[SkyCardOpacityKey.self] }
    set { self[SkyCardOpacityKey.self] = newValue }
  }
}

/// ボタンの輪郭の濃さです。
///
/// このアプリのボタンは、塗りつぶさないものには薄い輪郭を引いています。
/// iPhoneの「ボタンの形」設定は、押せる範囲をはっきり示すためのものなので、
/// オンのときは輪郭をはっきりさせて、文字との区別が付くようにします。
enum SkyButtonOutline {
  /// ふだんの濃さです。風景を邪魔しない薄さにしています。
  static let normal: Double = 0.22
  /// 「ボタンの形」がオンのときの濃さです。
  static let emphasized: Double = 0.65

  static func opacity(showButtonShapes: Bool) -> Double {
    showButtonShapes ? emphasized : normal
  }
}

/// カードと同じ地を、好きな形で敷く修飾子です。
///
/// カードだけでなく、風景の上に直接置くボタンにも同じ地が要ります。
/// 形が違うだけで濃さの決め方は同じなので、ここにまとめます。
private struct SkyFillModifier<S: Shape>: ViewModifier {
  @Environment(\.sky) private var sky
  @Environment(\.skyCardOpacity) private var cardOpacity
  /// iPhoneの「透明度を下げる」設定です。
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  let shape: S
  /// 文字や数字が詰まった面かどうかです。
  /// あてはまる場合は、設定された濃さよりさらに濃く塗ります。
  let isDense: Bool

  /// 背景を隠す地をどれだけ効かせるかです。1で完全に隠れます。
  private var coverage: Double {
    SkyCardOpacity.coverage(
      for: cardOpacity,
      isDense: isDense,
      reduceTransparency: reduceTransparency
    )
  }

  func body(content: Content) -> some View {
    content.background(
      ZStack {
        // 半透明の地です。背景の風景がうっすら残ります。
        shape.fill(sky.surface)

        // 不透明の地です。濃さに応じて重ね、最大で背景を完全に隠します。
        shape.fill(sky.surfaceOpaque).opacity(coverage)
      }
    )
  }
}

/// カードの地と輪郭を与える修飾子です。
private struct SkyCardModifier: ViewModifier {
  @Environment(\.sky) private var sky

  let radius: CGFloat
  let padding: CGFloat
  let isDense: Bool

  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: radius, style: .continuous)
  }

  func body(content: Content) -> some View {
    content
      .padding(padding)
      .skyCardFill(shape, isDense: isDense)
      .overlay(shape.stroke(sky.surfaceBorder, lineWidth: SkyMetrics.borderWidth))
  }
}

extension View {
  /// 時刻連動の配色でカードの見た目を与えます。
  /// - Parameter isDense: 文字が詰まった面で、背景の透けをさらに抑えたいときに指定します。
  func skyCard(
    radius: CGFloat = SkyMetrics.cardRadius,
    padding: CGFloat = SkyMetrics.cardPadding,
    isDense: Bool = false
  ) -> some View {
    modifier(SkyCardModifier(radius: radius, padding: padding, isDense: isDense))
  }

  /// カードと同じ濃さの地を、指定した形で敷きます。
  /// 風景の上に直接置く部品を、カードと同じ見え方に揃えるために使います。
  func skyCardFill<S: Shape>(_ shape: S, isDense: Bool = false) -> some View {
    modifier(SkyFillModifier(shape: shape, isDense: isDense))
  }
}

// MARK: - ボタン

/// 押している間だけわずかに縮む、影を使わないボタンスタイルです。
struct SkyPressStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// 押下時の縮小率です。
  private let pressedScale: CGFloat = 0.97

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? pressedScale : 1)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
  }
}

/// 主要な操作に使う、塗りつぶしのボタンです。
struct SkyPrimaryButton: View {
  @Environment(\.sky) private var sky

  let title: String
  let systemImage: String
  let action: () -> Void

  /// ボタンの角丸半径です。
  private let radius: CGFloat = SkyMetrics.innerRadius

  var body: some View {
    Button(action: action) {
      Label(title, systemImage: systemImage)
        .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
        .foregroundStyle(sky.accentInk)
        .padding(.horizontal, 20)
        .frame(minHeight: SkyMetrics.minimumTapSize)
        .background(
          RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(sky.accent)
        )
    }
    .buttonStyle(SkyPressStyle())
  }
}

/// 補助的な操作に使う、枠線だけのボタンです。
struct SkySecondaryButton: View {
  @Environment(\.sky) private var sky
  /// iPhoneの「ボタンの形」設定です。
  @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes

  let title: String
  let systemImage: String
  let action: () -> Void

  /// ボタンの角丸半径です。
  private let radius: CGFloat = SkyMetrics.innerRadius

  var body: some View {
    Button(action: action) {
      Label(title, systemImage: systemImage)
        .dynamicFont(size: 15, relativeTo: .subheadline, weight: .semibold, design: .rounded)
        .foregroundStyle(sky.ink)
        .padding(.horizontal, 20)
        .frame(minHeight: SkyMetrics.minimumTapSize)
        .background(
          RoundedRectangle(cornerRadius: radius, style: .continuous)
            .stroke(
              sky.ink.opacity(SkyButtonOutline.opacity(showButtonShapes: showButtonShapes)),
              lineWidth: SkyMetrics.borderWidth
            )
        )
    }
    .buttonStyle(SkyPressStyle())
  }
}

/// ヘッダーなどで使う、輪郭だけの円形アイコンボタンです。
struct SkyIconButton: View {
  @Environment(\.sky) private var sky
  /// iPhoneの「ボタンの形」設定です。
  @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes

  let systemImage: String
  let accessibilityLabel: String
  var isHighlighted: Bool = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: systemImage)
        .dynamicFont(size: 16, relativeTo: .body, weight: .medium)
        .foregroundStyle(isHighlighted ? sky.accentInk : sky.ink)
        .scaledTapTarget()
        // 強調の色はカードの地より手前に塗ります。奥に塗ると地に隠れ、白い記号が見えなくなります。
        .background(
          Circle().fill(isHighlighted ? sky.accent : Color.clear)
        )
        // 風景の上に直接置くので、カードと同じ地を敷いて見え方を揃えます。
        // 地がないと、うしろの風景がそのまま透けて記号が読みにくくなります。
        .skyCardFill(Circle())
        .overlay(
          Circle().stroke(
            isHighlighted
              ? Color.clear
              : sky.ink.opacity(SkyButtonOutline.opacity(showButtonShapes: showButtonShapes)),
            lineWidth: SkyMetrics.borderWidth
          )
        )
    }
    .buttonStyle(SkyPressStyle())
    .accessibilityLabel(accessibilityLabel)
  }
}

/// 2択以上の選択に使う、溝の中の1区画です。
///
/// 選んでいる区画は、色で塗りつぶさずに一段持ち上げた面と輪郭で示します。
/// 強調色は「この便を通知する」のような主要な操作のために取っておき、
/// 条件の選択が画面でいちばん目立つことを避けるためです。
/// 形の違いで選択が分かるので、「カラー以外で区別」がオンでも同じ見た目で伝わります。
/// 並べるときは `skySegmentTrack()` で溝を敷きます。
struct SkyChip: View {
  @Environment(\.sky) private var sky
  /// iPhoneの「ボタンの形」設定です。
  @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes

  let title: String
  let isSelected: Bool
  let action: () -> Void

  /// 区画の角丸半径です。溝の角丸から溝の内側の余白を引いた値にして、角を揃えます。
  private let radius: CGFloat = SkyMetrics.innerRadius - SkySegmentTrackMetrics.inset
  /// 選んだ区画を持ち上げる面の濃さです。文字色を薄く重ね、昼夜どちらでも一段明暗が変わるようにします。
  private let selectedFillOpacity: Double = 0.14
  /// 選んだ区画の輪郭の濃さです。
  private let selectedOutlineOpacity: Double = 0.36

  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: radius, style: .continuous)
  }

  var body: some View {
    Button(action: action) {
      HStack(spacing: 4) {
        Image(systemName: "checkmark")
          .opacity(isSelected ? 1 : 0)
          .accessibilityHidden(true)
        Text(title)
          .multilineTextAlignment(.center)
      }
        .dynamicFont(
          size: 14,
          relativeTo: .subheadline,
          weight: .medium,
          design: .rounded
        )
        .foregroundStyle(sky.ink)
        .frame(
          minWidth: SkyMetrics.minimumTapSize,
          maxWidth: .infinity,
          minHeight: SkyMetrics.minimumTapSize
        )
        .background(shape.fill(isSelected ? sky.ink.opacity(selectedFillOpacity) : Color.clear))
        .overlay(shape.stroke(outlineColor, lineWidth: SkyMetrics.borderWidth))
        .contentShape(shape)
    }
    .buttonStyle(SkyPressStyle())
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  /// 区画の輪郭の色です。
  ///
  /// 選んでいない区画にはふだん輪郭を引きませんが、「ボタンの形」がオンのときは
  /// 押せる範囲が分かるよう、選んでいない区画にも輪郭を引きます。
  private var outlineColor: Color {
    if isSelected {
      return sky.ink.opacity(selectedOutlineOpacity)
    }
    return showButtonShapes
      ? sky.ink.opacity(SkyButtonOutline.emphasized)
      : Color.clear
  }
}

/// 選択の溝の寸法です。
enum SkySegmentTrackMetrics {
  /// 溝の内側の余白です。
  static let inset: CGFloat = 4
}

/// チップを並べる溝を敷く修飾子です。
private struct SkySegmentTrackModifier: ViewModifier {
  @Environment(\.sky) private var sky
  /// iPhoneの「ボタンの形」設定です。
  @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes

  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: SkyMetrics.innerRadius, style: .continuous)
  }

  func body(content: Content) -> some View {
    content
      .padding(SkySegmentTrackMetrics.inset)
      // 溝にも地を敷きます。地がないとカードごしに風景が透け、
      // うしろの明るさによって文字の読みやすさが変わってしまうためです。
      .skyCardFill(shape, isDense: true)
      .overlay(
        shape.stroke(
          sky.ink.opacity(SkyButtonOutline.opacity(showButtonShapes: showButtonShapes)),
          lineWidth: SkyMetrics.borderWidth
        )
      )
  }
}

extension View {
  /// `SkyChip` を並べる溝を敷きます。
  func skySegmentTrack() -> some View {
    modifier(SkySegmentTrackModifier())
  }
}

// MARK: - 文字とレイアウトの部品

/// セクションの上に置く、小さな見出しです。
///
/// 字間は広げず、太さも中程度に留めます。見出しの役割は大きさと位置で示し、
/// その下にある時刻や停留所名より目立たないようにするためです。
struct SkySectionLabel: View {
  @Environment(\.sky) private var sky
  @Environment(\.legibilityWeight) private var legibilityWeight

  let text: String

  var body: some View {
    Text(text)
      // 標準のテキストスタイルを直接使い、Dynamic Type監査でも追従を判定できるようにします。
      .font(.system(.footnote, design: .rounded, weight: legibilityWeight == .bold ? .bold : .semibold))
      .foregroundStyle(sky.inkSecondary)
      .accessibilityAddTraits(.isHeader)
  }
}

/// 情報の区切りに使う、極細の水平線です。
struct SkyDivider: View {
  @Environment(\.sky) private var sky

  var body: some View {
    Rectangle()
      .fill(sky.inkFaint)
      .frame(height: SkyMetrics.borderWidth)
      .accessibilityHidden(true)
  }
}

/// 補足を伝えるメッセージ行です。
struct SkyNoticeRow: View {
  @Environment(\.sky) private var sky

  let message: String
  var systemImage: String = "info.circle"
  var isWarning: Bool = false

  var body: some View {
    DynamicTypeStack(verticalAlignment: .top, spacing: 8) {
      Image(systemName: systemImage)
        .font(.caption.weight(.medium))
        .foregroundStyle(isWarning ? sky.warning : sky.inkSecondary)
      Text(message)
        .dynamicFont(size: 12, relativeTo: .caption, weight: .regular)
        // 注意状態はアイコンの形と文面で伝え、本文は常に高コントラスト色にします。
        .foregroundStyle(isWarning ? sky.ink : sky.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

extension View {
  /// 雪や街灯に重なる注記は、カードの透明度にかかわらず背景を遮ります。
  func skyCaptionSurface(_ sky: SkyPalette) -> some View {
    padding(.horizontal, 12)
      .padding(.vertical, 8)
      .background(sky.surfaceOpaque, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
  }
}
