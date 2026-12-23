import Combine
import SwiftUI

/// 月の満ち欠けを、実際の日付から求めます。
///
/// 新月から次の新月までの平均日数（朔望月）を使った近似です。
/// 実際の新月・満月と比べたずれは0.4日ほどで、絵として描くには十分な精度です。
enum MoonPhase {
  /// 基準にする新月です。2000年1月6日18時14分（協定世界時）が新月でした。
  private static let referenceNewMoon = Date(timeIntervalSince1970: 947_182_440)
  /// 朔望月の長さです。新月から次の新月までの平均日数です。
  static let synodicMonth: Double = 29.530588853

  /// その日時の月齢です。0が新月、およそ14.8が満月です。
  static func age(at date: Date) -> Double {
    let days = date.timeIntervalSince(referenceNewMoon) / 86_400
    let age = days.truncatingRemainder(dividingBy: synodicMonth)
    return age < 0 ? age + synodicMonth : age
  }

  /// その日時の位相です。0が新月、0.5が満月、1でまた新月に戻ります。
  static func phase(at date: Date) -> Double {
    age(at: date) / synodicMonth
  }
}

/// 季節ごとの雲の形です。
///
/// 天気による雲量の増減とは別に、晴れた日の空の表情で季節を伝えます。
/// 夏は入道雲、秋はうろこ雲とすじ雲、冬は少なく薄い雲にします。
enum SeasonalCloudStyle: Equatable {
  /// 春の、丸くやわらかい積雲です。
  case soft
  /// 夏の、地平線から高く湧き上がる入道雲です。
  case towering
  /// 秋の、高い空に細かく並ぶうろこ雲と、細く伸びるすじ雲です。
  case mackerel
  /// 冬の、少なく薄い雲です。
  case sparse

  init(season: Season) {
    switch season {
    case .spring:
      self = .soft
    case .summer:
      self = .towering
    case .autumn:
      self = .mackerel
    case .winter:
      self = .sparse
    }
  }

  /// 基本の配置の何番目かに置く雲の形を、季節の混ざり具合から決めます。
  ///
  /// 隣の季節へ移るあいだは、配置ごとに切り替わる日をずらし、
  /// 空の雲が一度にすべて入れ替わらないようにします。
  init(slot: Int, slotCount: Int, blend: SeasonBlend) {
    let switchRatio = Double(slot + 1) / Double(slotCount + 1)
    self.init(season: blend.ratio >= switchRatio ? blend.later : blend.earlier)
  }

  /// 雲の形の1行です。
  struct Row: Equatable {
    /// 左端のセル位置です。
    let offsetX: Int
    /// 幅のセル数です。
    let width: Int
  }

  /// 雲のひとかたまりです。
  struct Piece: Equatable {
    /// 基本の配置からの横のずれです。画面幅に対する割合です。
    let offsetX: Double
    /// 基本の配置からの縦のずれです。画面高さに対する割合です。
    let offsetY: Double
    /// 1マスを何セルぶんの大きさで描くかです。
    let scale: Int
    /// 上から順に並べた行です。
    let rows: [Row]
    /// 薄く描くかどうかです。
    let isFaint: Bool
    /// 雲の底を置く高さです。画面高さに対する割合で、指定があれば縦のずれより優先します。
    var bottomRatio: Double?
  }

  /// 丸くやわらかい積雲の形です。
  static let softRows = [Row(offsetX: 2, width: 3), Row(offsetX: 1, width: 6), Row(offsetX: 0, width: 9)]
  /// 入道雲の形です。上へ行くほど細く、もくもくと積み上がります。
  static let toweringRows = [
    Row(offsetX: 4, width: 3),
    Row(offsetX: 3, width: 5),
    Row(offsetX: 2, width: 6),
    Row(offsetX: 2, width: 8),
    Row(offsetX: 1, width: 9),
    Row(offsetX: 1, width: 10),
    Row(offsetX: 0, width: 12)
  ]
  /// うろこ雲のひと粒です。
  static let scaleRows = [Row(offsetX: 0, width: 3)]
  /// すじ雲です。細く長く伸びます。
  static let streakRows = [Row(offsetX: 0, width: 16)]

  /// 入道雲の底を置く高さです。水平線（0.55）の少し上で、対岸の街に重ならない高さです。
  private static let toweringBottomRatio: Double = 0.47
  /// うろこ雲を並べる数です。
  private static let scaleColumns = 4
  private static let scaleRowsCount = 2

  /// 基本の配置のその位置に置く雲です。何も置かない場合は空の配列を返します。
  func pieces(forSlot slot: Int, baseScale: Int) -> [Piece] {
    let soft = Piece(offsetX: 0, offsetY: 0, scale: baseScale, rows: Self.softRows, isFaint: false)

    switch self {
    case .soft:
      return [soft]
    case .towering:
      // 2つめの雲を入道雲にします。地平線の近くから空高く湧き上がるよう、底を水平線の上に揃えます。
      guard slot == 1 else { return [soft] }
      var tower = Piece(offsetX: -0.04, offsetY: 0, scale: 5, rows: Self.toweringRows, isFaint: false)
      tower.bottomRatio = Self.toweringBottomRatio
      return [tower]
    case .mackerel:
      // 3つめは細く伸びるすじ雲にし、それ以外は小さな雲を鱗のように互い違いに並べます。
      if slot == 2 {
        return [
          Piece(offsetX: -0.12, offsetY: -0.02, scale: 2, rows: Self.streakRows, isFaint: true),
          Piece(offsetX: 0.02, offsetY: 0.02, scale: 2, rows: [Row(offsetX: 0, width: 11)], isFaint: true)
        ]
      }
      return (0..<(Self.scaleColumns * Self.scaleRowsCount)).map { index in
        let column = index % Self.scaleColumns
        let row = index / Self.scaleColumns
        return Piece(
          offsetX: Double(column) * 0.09 + (row % 2 == 1 ? 0.045 : 0),
          offsetY: Double(row) * 0.025,
          scale: 2,
          rows: Self.scaleRows,
          isFaint: false
        )
      }
    case .sparse:
      // 冬は1つだけ、薄く浮かべます。
      guard slot == 0 else { return [] }
      return [Piece(offsetX: 0, offsetY: 0, scale: baseScale, rows: Self.softRows, isFaint: true)]
    }
  }
}

/// 背景に添える、季節を象徴するモチーフの出し方です。
///
/// 景色の雰囲気を壊さず、カードの文字の読みやすさに響かないよう、小さく淡く加えます。
/// 動くものは数を抑え、「視差効果を減らす」が有効なときは止めた一枚として描きます。
/// 隣り合う季節のあいだは、それぞれの季節の割合に応じて少しずつ現れ、消えていきます。
struct SeasonalMotifs: Equatable {
  /// 春に舞う桜の花びらの数です。
  let petalCount: Int
  /// 春霞の濃さです。水平線のあたりを白くかすませます。
  let haze: Double
  /// 夏の強い日差しが、道路に照り返す濃さです。
  let roadGlare: Double
  /// 夏の夜に、対岸で花火が上がるかどうかです。
  let showsFireworks: Bool
  /// 秋の昼に飛ぶ赤とんぼの数です。
  let dragonflyCount: Int
  /// 秋の澄んだ月夜に、海に落ちる月明かりを強める割合です。
  let moonlightBoost: Double
  /// 冬に葉を落とした街路樹に灯す、イルミネーションの濃さです。
  let illumination: Double
  /// 冬の朝、砂浜と道路に降りる霜の濃さです。
  let frost: Double
  /// 冬の澄んだ空気で、対岸の街をくっきり見せる度合いです。
  let distantClarity: Double

  /// 花びらの最大数です。数を抑えて、文字の上を横切るものを減らします。
  static let maximumPetals = 14
  /// 赤とんぼの最大数です。
  static let maximumDragonflies = 3
  /// 花火を上げる日の間隔です。夏の毎晩ではなく、5日に1度だけにします。
  static let fireworksDayInterval = 5
  /// 花火を上げ終える時刻です。
  static let fireworksEndHour: Double = 21.5
  /// 霜が解けきるまでの、日の出からの時間です。
  static let frostMeltHours: Double = 2.5
  /// 霜が降り始める時刻です。
  static let frostStartHour: Double = 3

  init(palette: SkyPalette) {
    let blend = palette.day.seasonBlend
    let spring = blend.weight(of: .spring)
    let summer = blend.weight(of: .summer)
    let autumn = blend.weight(of: .autumn)
    let winter = blend.weight(of: .winter)
    let daylight = 1 - palette.nightness
    let isDaytime = palette.nightness < 0.3

    petalCount = Int((Double(Self.maximumPetals) * spring * daylight).rounded())
    haze = 0.12 * spring * daylight
    // 照り返しは日が高いほど強くなります。
    roadGlare = palette.isSunUp ? 0.16 * summer * palette.celestialAltitude : 0
    showsFireworks = summer >= 0.5
      && palette.day.dayOfYear % Self.fireworksDayInterval == 0
      && palette.nightness > 0.9
      && palette.hour >= palette.daylight.sunset
      && palette.hour < Self.fireworksEndHour
    dragonflyCount = isDaytime ? Int((Double(Self.maximumDragonflies) * autumn).rounded()) : 0
    moonlightBoost = palette.isSunUp ? 0 : 0.4 * autumn
    // イルミネーションは暗くなってから灯します。
    illumination = winter * min(max((palette.nightness - 0.5) / 0.3, 0), 1)
    // 霜は夜明け前に降り、日の出のあと少しずつ解けます。
    let untilMelt = palette.daylight.sunrise + Self.frostMeltHours - palette.hour
    frost = palette.hour >= Self.frostStartHour && untilMelt > 0
      ? winter * min(untilMelt / Self.frostMeltHours, 1)
      : 0
    distantClarity = winter + autumn * 0.4
  }
}

/// 背景の種類です。設定画面で選べます。
enum SkyBackgroundStyle: String, CaseIterable, Identifiable {
  /// 時刻・季節・天気で変わるドット絵の景色です。
  case pixel
  /// 時刻の空の色だけを使う、動かないグラデーションです。
  case simple

  static let storageKey = "skyBackgroundStyle"

  var id: Self { self }

  var title: String {
    switch self {
    case .pixel: return L10n.Settings.backgroundPixel
    case .simple: return L10n.Settings.backgroundSimple
    }
  }
}

/// 選んでいる種類の景色です。背景本体と、設定画面の見本で使います。
struct SkyScene: View {
  @Environment(\.sky) private var sky
  @AppStorage(SkyBackgroundStyle.storageKey) private var style: SkyBackgroundStyle = .pixel

  var body: some View {
    switch style {
    case .pixel:
      SkyCanvas()
    case .simple:
      LinearGradient(colors: [sky.skyTop, sky.skyBottom], startPoint: .top, endPoint: .bottom)
    }
  }
}

/// アプリ全体の背景です。画面いっぱいに、設定で選んだ景色を敷きます。
struct SkyBackground: View {
  var body: some View {
    SkyScene()
      .ignoresSafeArea()
      .accessibilityHidden(true)
      // 「色を反転」は文字を読みやすくするための設定です。
      // 風景まで反転させると、夜空が白くなるなど意図しない絵になるので外します。
      .accessibilityIgnoresInvertColors()
  }
}

/// ドット絵の空そのものです。
///
/// すべての要素を正方形のセル単位に量子化し、グラデーションは横帯と
/// 市松模様のディザで表現します。夜は星空、昼は雲が現れ、太陽と月は
/// セルで組んだ円として時刻に応じて移動します。
///
/// 背景として使う場合は `SkyBackground` を、見本として小さく並べる場合は
/// この型を直接埋め込みます。
struct SkyCanvas: View {
  @Environment(\.sky) private var sky
  @Environment(\.skyWeather) private var weather
  @Environment(\.scenePhase) private var scenePhase
  /// iPhoneの「視差効果を減らす」設定です。
  /// オンのときは背景を動かさず、静止した一枚として描きます。
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled

  /// 背景を静止させるかどうかです。
  ///
  /// 「視差効果を減らす」設定、非アクティブ時、UIテストからの指定で静止させます。
  /// 動き続ける層があるとアプリが静止状態にならず、
  /// UIテストの画面問い合わせが応答を待ち続けて失敗するためです。
  private var isStill: Bool {
    reduceMotion || Self.isStillBackgroundRequested || scenePhase != .active
  }

  /// UIテストから背景の静止を指定されているかどうかです。
  private static let isStillBackgroundRequested = ProcessInfo.processInfo
    .arguments.contains(stillBackgroundArgument)

  /// 背景を静止させるために、UIテストが起動時に渡す引数です。
  static let stillBackgroundArgument = "-SkyBackgroundStill"

  // MARK: - 描画の基準値

  /// 1ドットとして扱う正方形の一辺です。この値がドット絵の粗さを決めます。
  private static let cellSize: CGFloat = 4
  /// 空に使う色の数です。少ないほどドット絵らしい階調になります。
  private static let skyColorSteps = 6
  /// 4×4のベイヤーマトリクスです。中間の階調を市松模様の濃淡で表すために使います。
  private static let ditherMatrix: [[Int]] = [
    [0, 8, 2, 10],
    [12, 4, 14, 6],
    [3, 11, 1, 9],
    [15, 7, 13, 5]
  ]
  /// 動く層を描き直す間隔です。滑らかに動かすより、ドット絵らしいコマ送りにします。
  private static let animationInterval: TimeInterval = 0.4
  /// 動きを止めるときに使う、時間の代わりの値です。
  /// どの値でも絵は成り立ちますが、毎回同じ見た目になるよう固定します。
  private static let stillTick = 0
  /// 動く層の基準時刻です。画面の再描画で周期がずれないよう、固定の起点を使います。
  private static let animationEpoch = Date(timeIntervalSinceReferenceDate: 0)
  /// 星の瞬きが変わる周期です。描き直し何回ぶんかで指定します。
  private static let twinkleTicks = 4
  /// 海面の光の粒のうち、位置が変わらない割合です。
  /// 残りが入れ替わることで、水面全体ではなく一部だけがゆらめきます。
  private static let reflectionStableRatio: Double = 0.62

  /// 雨粒を描き直す間隔です。落下が速いので海面より短くします。
  private static let rainInterval: TimeInterval = 0.05
  /// 低電力中は降水と流れ星を2コマに1回描き、移動速度は経過時間から求めます。
  private static let lowPowerIntervalMultiplier: TimeInterval = 2
  /// 雨粒が1秒間に落ちるマス数です。
  /// 描き直しの間隔を変えても見た目の速さが変わらないよう、秒あたりで持ちます。
  private static let rainSpeedPerSecond: Double = 110
  /// 雨粒1つの長さです。マス数で指定します。長すぎると紐のように見えます。
  private static let rainDropLength = 2
  /// 雨粒の色です。
  private static let rainColor = Color(red: 0.847, green: 0.906, blue: 0.976)
  /// 星を描く空の暗さの下限です。これより明るいと星は見えません。
  /// 夕焼けの残る空に星が出ないよう、暗さがある程度進んでから現れるようにします。
  private static let starVisibilityThreshold: Double = 0.22
  /// 画面に散らす星の数です。1粒が小さいぶん、数を多めにします。
  private static let starCount = 230
  /// 星を散らす範囲の下限です。画面の上からこの割合までに収め、空を見上げた構図にします。
  private static let starFieldRatio: Double = 0.45
  /// 星を散らす範囲の上限です。ステータスバーの真上に星が固まらないよう余白を空けます。
  private static let starFieldTopInset: Double = 0.03

  /// 流れ星が現れる周期です。この間隔ごとに一度だけ流れます。
  private static let shootingStarPeriod: Double = 52
  /// 流れ星が流れきるまでの時間です。
  private static let shootingStarDuration: Double = 1.3
  /// 流れ星を描き直す間隔です。動きが速いので短めにします。
  private static let shootingStarInterval: TimeInterval = 0.08
  /// 流れ星の尾の長さです。マス数で指定します。
  private static let shootingStarTail = 16
  /// 流れ星が横切る距離です。画面幅に対する割合で指定します。
  private static let shootingStarTravel: Double = 0.42
  /// 流れ星の色です。
  private static let shootingStarColor = Color(red: 1.0, green: 0.984, blue: 0.925)
  /// 流れ星の先端の濃さです。
  private static let shootingStarHeadOpacity: Double = 0.92
  /// 流れ星の尾の濃さです。
  private static let shootingStarTailOpacity: Double = 0.34

  /// 昼の太陽の半径です。セル数で指定します。
  private static let sunRadiusCells = 12
  /// 夜の月の半径です。セル数で指定します。
  private static let moonRadiusCells = 6

  /// 太陽・月が天頂にあるときの、画面高さに対する縦位置です。
  /// ステータスバーやDynamic Islandに重ならない高さで止めます。
  private static let zenithRatio: Double = 0.13

  /// 最も数の多い、ごく暗い星の色です。
  private static let faintStarColor = Color(red: 1.0, green: 0.965, blue: 0.855)
  /// 明るい星の色です。
  private static let brightStarColor = Color(red: 1.0, green: 0.937, blue: 0.780)
  /// 少数だけ混ぜる青い星の色です。黄みの中に置くことで色の幅が出ます。
  private static let blueStarColor = Color(red: 0.78, green: 0.87, blue: 1.0)
  /// 最も明るい、十字に描く星の色です。
  private static let warmStarColor = Color(red: 1.0, green: 0.847, blue: 0.494)
  /// 明るい星とみなす明るさの下限です。これより暗い星は、空がかすむと隠れます。
  private static let brightStarThreshold: Double = 0.94

  /// 水平線の位置です。これより下は海面で、太陽・月もこの高さに沈みます。
  private static let horizonRatio: Double = 0.55
  /// 海面の横波の細かさです。値が小さいほど大きなうねりになります。
  private static let waveFrequency: Double = 0.19
  /// 波の山と谷で色を何段ずらすかです。映り込みの位置だけでは分かりにくい明暗を補います。
  private static let waveBrightness: Double = 1.45
  /// 海面の横波の振幅です。空を映す位置をこの分だけ揺らします。
  private static let waveAmplitude: Double = 0.016
  /// 水平線の直下を暗くする範囲です。画面高さに対する割合で指定します。
  private static let horizonShadeBand: Double = 0.05
  /// 水平線の直下を暗くする強さです。色を何段ずらすかで指定します。
  private static let horizonShadeDepth: Double = 1.6
  /// 波が進む速さです。描き直し1回あたりに位相がどれだけ進むかを表します。
  private static let waveSpeed: Double = 0.22
  /// 海面に落ちる光の道の濃さです。文字の読みやすさを保つため控えめにします。
  private static let reflectionOpacity: Double = 0.26
  /// 光の道が水平線から手前に向かって広がる倍率です。
  private static let reflectionSpread: Double = 1.8
  /// 水際での光の粒の密度です。手前に向かって減っていきます。
  private static let reflectionDensity: Double = 0.5
  /// 波が沖から岸へ進む速さです。描き直し1回あたりに位相がどれだけ進むかを表します。
  private static let swellSpeed: Double = 0.045
  /// 画面内に並ぶ波の数です。
  private static let swellFrequency: Double = 7.0
  /// 波の筋を描く高さのしきい値です。値が大きいほど筋が細くなります。
  private static let swellThreshold: Double = 0.55
  /// 白波が立つ高さのしきい値です。波の頂点付近だけが白くなります。
  private static let whitecapThreshold: Double = 0.88
  /// 波の筋にマスが現れる割合です。
  private static let swellChance: Double = 0.55
  /// 波の筋が横方向にうねる細かさです。
  private static let swellWaviness: Double = 0.06
  /// 波の筋が横方向にうねる深さです。位相のずれ量で指定します。
  private static let swellWaveDepth: Double = 0.10
  /// 波の筋の濃さです。
  private static let rippleOpacity: Double = 0.045
  /// 白波の濃さです。
  private static let whitecapOpacity: Double = 0.15

  /// 波打ち際の泡が伸びる高さです。マス数で指定します。
  private static let surfHeight = 4
  /// 波が寄せて返す周期です。描き直し何回ぶんで一往復するかを表します。
  private static let surfPeriod: Double = 26
  /// 波打ち際の泡の濃さです。
  private static let surfOpacity: Double = 0.42

  /// 岸辺が始まる位置です。ここで海が終わります。
  private static let shoreRatio: Double = 0.76
  /// 面の境目を市松で馴染ませる行数です。
  private static let groundEdgeRows = 5
  /// 道路にひび割れが現れる割合です。
  private static let roadCrackChance: Double = 0.055
  /// 道路に色あせが現れる割合です。
  private static let roadFadeChance: Double = 0.045
  /// センターラインが剥がれている割合です。
  private static let roadLineWearChance: Double = 0.34
  /// バス停の支柱が錆びて欠けている割合です。
  private static let poleWearChance: Double = 0.16
  /// バス停の支柱の濃さです。白い柱として見えるところまで上げます。
  private static let busStopPoleOpacity: Double = 0.92
  /// 支柱の色あせた箇所の濃さです。抜けて見えない程度にとどめます。
  private static let busStopPoleWornOpacity: Double = 0.45
  /// バス停の足元に置く重石の高さです。セル数で指定します。
  private static let busStopBaseHeight = 4
  /// 重石の幅です。セル数で指定します。奇数にして柱を中心に置きます。
  private static let busStopBaseWidth = 9
  /// 重石の素地をどれだけ明るくするかです。アスファルトより明るい灰色にします。
  private static let busStopBaseLightening: Double = 0.24
  /// 重石の上面をさらに明るくする量です。光の当たる面として持ち上げます。
  private static let busStopBaseTopHighlight: Double = 0.13
  /// 上面として扱う段数です。細かい粒の数で指定します。
  private static let busStopBaseTopRows = 2
  /// 重石に散らす砂利の割合です。濃い粒と明るい粒に同じ割合で使います。
  private static let busStopBaseSpeckleChance: Double = 0.13
  /// 濃い砂利の濃さです。
  private static let busStopBaseSpeckleInk: Double = 0.16
  /// 明るい砂利の濃さです。
  private static let busStopBaseSpeckleLight: Double = 0.17
  /// 重石の底に敷く影の濃さです。地面に置かれていることを示します。
  private static let busStopBaseShadowOpacity: Double = 0.26
  /// 重石を描く粒の細かさです。1マスをいくつに割るかで指定します。
  private static let busStopBaseSubdivision = 4
  /// 重石の角を丸める半径です。細かい粒いくつぶんかで指定します。
  private static let busStopBaseCornerRadius = 6
  /// 道路が始まる位置です。
  private static let roadRatio: Double = 0.80
  /// 道路のセンターラインを引く位置です。
  private static let roadLineRatio: Double = 0.90
  /// 道路の外側線を引く位置です。路面の上端から何セル下かで指定します。
  /// 砂浜と路面の境目に沿わせ、道路の縁がどこかを示します。
  private static let roadEdgeLineOffset = 2
  /// 外側線が剥がれている割合です。
  /// 実線として続いて見える必要があるため、センターラインより低くします。
  private static let roadEdgeLineWearChance: Double = 0.14
  /// センターラインの一本の長さです。セル数で指定します。
  private static let roadDashLength = 7
  /// センターラインの間隔です。セル数で指定します。
  private static let roadDashGap = 6

  /// バス停を立てる横位置です。
  private static let busStopRatio: Double = 0.13
  /// 対岸の陸地の、いちばん低いところの高さです。セルの数で数えます。
  private static let distantShoreBaseHeight = 1
  /// 対岸に建つものの、最も高いところの高さです。
  /// 遠くにあるものなので、低く抑えるほうが距離が出ます。
  private static let distantShoreMaxHeight = 4
  /// 建物が現れる割合です。これを超えた列だけ高くなります。
  private static let distantBuildingChance: Double = 0.80
  /// 対岸の色を、空の色からどれだけ暗くするかです。
  private static let distantShoreDarkening: Double = 0.55
  /// 対岸に灯りがともる割合です。夜だけ現れます。
  private static let distantLightChance: Double = 0.86
  /// 対岸の灯りの色です。
  private static let distantLightColor = Color(red: 1.0, green: 0.898, blue: 0.647)
  /// 街灯を吊る電柱です。`utilityPoleRatios` の何本目かで指定します。
  ///
  /// 傘は支柱の左へ伸びるので、照らしたいものより右の電柱を選びます。
  /// 1本目はバス停を照らし、2本目は道路の先を照らします。
  private static let lightedPoleIndices: Set<Int> = [0, 1]
  /// 街灯を吊る高さです。水平線から上へ何セルかで指定します。
  ///
  /// 路面から数えると、画面の高さによっては灯りが対岸の街と重なります。
  /// 対岸の建物は水平線から最大4セルなので、そこより確実に上へ出る高さを
  /// 水平線を基準に取り、どの画面でも街に紛れないようにします。
  private static let streetLightAboveHorizon = 7
  /// 街灯と電柱の腕木のあいだに空けるセル数です。
  /// 近づきすぎると腕木と見分けがつかなくなります。
  private static let streetLightArmClearance = 3
  /// 街灯の傘の幅です。セル数で指定します。
  private static let streetLightHeadWidth = 7
  /// 街灯の光だまりが路面に広がる幅です。セル数で指定します。
  private static let streetLightGlowWidth = 32
  /// 光だまりが手前へ伸びる深さです。セル数で指定します。
  private static let streetLightGlowDepth = 9
  /// 風が最も強いとみなす速さです。これ以上は同じ扱いにします。
  private static let strongWindSpeed: Double = 15
  /// 風が最も強いときに、雨や雪が横へ流れる量です。落ちた距離に対する割合です。
  private static let precipitationSlant: Double = 0.7
  /// 風が最も強いときに、白波が立ちやすくなる度合いです。
  private static let windWhitecapBoost: Double = 0.18
  /// 雲を空の色で染める強さです。
  private static let cloudTintStrength: Double = 0.42
  /// 電柱を立てる横位置です。等間隔に並べます。
  /// 電線のたるみは、この間隔がそのまま画面の外へ続くものとして描きます。
  private static let utilityPoleRatios: [Double] = [0.26, 0.96]
  /// 電柱の高さです。セル数で指定します。街灯より高くします。
  private static let utilityPoleHeight = 72
  /// 電柱の腕木の幅です。セル数で指定します。
  private static let utilityPoleArmWidth = 9
  /// 電柱の太さです。マス数で指定します。
  private static let utilityPoleWidth = 2
  /// 電線が垂れ下がる深さです。セル数で指定します。
  private static let powerLineSag = 4
  /// 電線の本数です。
  private static let powerLineCount = 3
  /// 電線どうしの間隔です。マス数で指定します。
  private static let powerLineSpacing = 3
  /// 電柱の濃さです。空に対して影になる程度にします。
  private static let utilityPoleInkOpacity: Double = 0.55
  /// 電線の濃さです。電柱より細い線なので、薄めにして柵に見えないようにします。
  private static let powerLineInkOpacity: Double = 0.42
  /// 積もった雪の濃さです。降り続けても路面が完全には埋まらない濃さにします。
  private static let snowCoverOpacity: Double = 0.44
  /// 積雪をひとかたまりとして扱う大きさです。マス数で指定します。
  private static let snowPatchCells = 3
  /// 手前の路面で雪がどれだけ減るかです。踏み固められて消えていく分です。
  private static let snowClearedRatio: Double = 0.45
  /// 濡れた路面で、街灯の光がどれだけ強く映るかです。
  private static let wetRoadGlowBoost: Double = 1.9
  /// 点灯している街灯の、灯りの濃さの下限です。薄暮でも点いていると分かる強さにします。
  private static let streetLightBulbFloor: Double = 0.55
  /// 光だまりを道路の手前端からどれだけ奥へずらすかです。セル数で指定します。
  /// 道路の縁に貼りつくと手前に寄って見えるため、少し奥に落とします。
  private static let streetLightGlowLift = 5
  /// 光だまりの最も明るいところの濃さです。
  private static let streetLightGlowOpacity: Double = 0.16
  /// 光の筋の最も明るいところの濃さです。
  /// 空気に散った光なので、路面の光だまりより淡くします。
  private static let streetLightBeamOpacity: Double = 0.09
  /// 光だまりの粒を、風景の何分の1の大きさで描くかです。
  /// 細かいほど減衰が滑らかになります。
  private static let streetLightGlowSubdivision = 2
  /// 街灯の光の色です。
  private static let streetLightColor = Color(red: 1.0, green: 0.925, blue: 0.741)
  /// 雲が最も多いときに増やす数です。雲量に応じてこの数まで増えます。
  private static let extraCloudCount = 5
  /// 風速1メートルあたり、雲が1秒でどれだけ流れるかです。画面幅に対する割合です。
  private static let cloudDriftPerWind: Double = 0.0016
  /// 雪が1秒間に落ちるマス数です。雨よりゆっくり舞います。
  private static let snowSpeedPerSecond: Double = 26
  /// 雪が横に揺れる幅です。マス数で指定します。
  private static let snowSwayCells: Double = 3
  /// 雪の色です。
  private static let snowColor = Color(red: 0.97, green: 0.98, blue: 1.0)
  /// 霧の濃さです。
  private static let fogOpacity: Double = 0.30
  /// 霧がかかる高さの範囲です。水平線を中心に上下へ広がります。
  private static let fogBand: Double = 0.22
  /// 雷が光る周期です。この間隔ごとに一度光ります。
  private static let lightningPeriod: Double = 11
  /// 雷の光っている時間です。
  private static let lightningDuration: Double = 0.22
  /// 潮の満ち引きで波打ち際が動く幅です。セル数で指定します。
  /// 砂浜の高さは約9セルしかないため、大きく振ると満潮時に砂浜が消えます。
  private static let tideRangeCells = 2
  /// 潮が一巡する時間です。実際の潮汐に合わせて約12.4時間にします。
  private static let tidePeriodHours: Double = 12.4
  /// 船が現れる周期です。この間隔ごとに一度だけ通ります。
  private static let shipPeriod: Double = 190
  /// 船が水平線を渡りきるまでの時間です。
  private static let shipDuration: Double = 70
  /// 船体の長さです。セル数で指定します。
  private static let shipHullWidth = 6
  /// 船の濃さです。明るい海面の上でも影として見えるところまで落とします。
  private static let shipDarkening: Double = 0.5

  // MARK: 通り過ぎるもの

  /// 昼の生き物や飛行機雲を出す、空の暗さの上限です。
  private static let daytimeNightnessLimit: Double = 0.3
  /// カモメと飛行機が現れる周期です。
  /// 同じ高さで重ならないよう、周期をそろえて交互に出します。
  private static let flightPeriod: Double = 160
  /// カモメの群れが空を渡りきるまでの時間です。
  private static let gullDuration: Double = 44
  /// 群れの並びです。先頭からの(横, 縦)のずれをセル数で指定します。
  private static let gullFormation: [(dx: Int, dy: Int)] = [(0, 0), (-12, 1), (-22, 0)]
  /// 群れの先頭が飛ぶ高さです。画面高さに対する割合です。
  /// Dynamic Islandの下から見出しの上までの、空がはっきり見えるところに収めます。
  private static let gullHeightRatio: Double = 0.068
  /// カモメの羽の先の色です。淡い空でも形が分かるよう暗くします。
  private static let gullWingTipColor = Color(red: 0.24, green: 0.28, blue: 0.34)

  /// 周期の始まりから飛行機が現れるまでの時間です。カモメが渡りきったあとにします。
  private static let planeStart: Double = 80
  /// 飛行機と飛行機雲が空を渡りきるまでの時間です。
  private static let planeDuration: Double = 60
  /// 飛行機が飛び始める高さです。画面高さに対する割合です。
  private static let planeHeightRatio: Double = 0.075
  /// 画面を渡るあいだに飛行機が昇る高さです。画面高さに対する割合です。
  private static let planeClimbRatio: Double = 0.05
  /// 飛行機雲の長さです。セル数で指定します。
  private static let contrailLength = 48
  /// 飛行機雲の、機体に近いところの濃さです。
  private static let contrailOpacity: Double = 0.72
  /// 夜の飛行機で瞬く灯りの色です。
  private static let planeBeaconColor = Color(red: 0.86, green: 0.20, blue: 0.16)
  /// 飛行機が雲に隠れて見えなくなる雲量です。
  private static let planeCloudLimit: Double = 0.8

  /// バス停の標識の一辺です。セル数で指定します。
  private static let signSize = 11
  /// バス停の支柱の高さです。セル数で指定します。
  private static let poleHeight = 14
  /// バス停の支柱の太さです。セル数で指定します。
  private static let poleWidth = 1

  /// 薄く描く雲の濃さです。普通の雲に対する割合で持ちます。
  private static let faintCloudOpacity: Double = 0.6

  // MARK: 季節のモチーフ

  /// 街路樹を立てる横位置です。2本の電柱のあいだに立てます。
  private static let streetTreeRatio: Double = 0.60
  /// 街路樹の幹の高さです。セル数で指定します。
  private static let streetTreeTrunkHeight = 9
  /// 街路樹の枝です。幹の先端を基準にした(横, 縦)のセル位置です。
  /// 葉を落とした冬に、この枝がそのまま見えます。
  private static let streetTreeBranches: [(dx: Int, dy: Int)] = [
    (0, -1), (1, -2), (1, -3), (0, -4), (1, -5), (1, -6),
    (-1, -1), (-2, -2), (-3, -2), (-4, -3), (-5, -4),
    (2, -1), (3, -2), (4, -2), (5, -3), (6, -4),
    (-2, -4), (-3, -5), (3, -4), (4, -5), (0, -7)
  ]
  /// 街路樹の葉の形です。幹の先端を基準にした円の(中心の横, 中心の縦, 半径)です。
  private static let streetTreeCrown: [(dx: Int, dy: Int, radius: Int)] = [
    (1, -4, 5),
    (-3, -2, 4),
    (5, -2, 4)
  ]
  /// イルミネーションを灯す割合です。葉の形の内側のマスのうち、この割合に灯ります。
  private static let illuminationChance: Double = 0.14
  /// イルミネーションの色です。
  private static let illuminationColor = Color(red: 1.0, green: 0.90, blue: 0.62)
  /// 花びらの色です。
  private static let petalColor = Color(red: 1.0, green: 0.84, blue: 0.89)
  /// 花びらが舞う範囲の上端です。画面高さに対する割合です。
  private static let petalTopRatio: Double = 0.30
  /// 春霞を広げる範囲です。水平線から上下へ、画面高さに対する割合で指定します。
  private static let hazeBand: Double = 0.08
  /// 花火が一度上がってから次が上がるまでの、描き直しの回数です。
  private static let fireworksCycleTicks = 10
  /// 花火が開いてから消えるまでの、描き直しの回数です。
  private static let fireworksBurstTicks = 7
  /// 背景を止めているときに見せる、花火の開き具合です。
  private static let fireworksStillPhase = 4
  /// 花火の光の粒の数です。
  private static let fireworkSparks = 12
  /// 花火の色です。上がるたびに順に変えます。
  private static let fireworkColors = [
    Color(red: 1.0, green: 0.55, blue: 0.45),
    Color(red: 1.0, green: 0.86, blue: 0.45),
    Color(red: 0.62, green: 0.92, blue: 0.70),
    Color(red: 0.78, green: 0.70, blue: 1.0)
  ]
  /// 赤とんぼの体の色です。
  private static let dragonflyColor = Color(red: 0.82, green: 0.20, blue: 0.14)
  /// 赤とんぼの羽の色です。
  private static let dragonflyWingColor = Color(red: 0.95, green: 0.95, blue: 1.0)
  /// 霜の色です。
  private static let frostColor = Color(red: 0.92, green: 0.96, blue: 1.0)
  /// 冬の澄んだ空気で、対岸の街をどれだけ濃く見せるかです。
  private static let distantClarityDarkening: Double = 0.12

  /// 雲を置く位置と大きさです。位置は画面に対する比率、大きさはセルの倍率です。
  private static let cloudLayout: [(x: Double, y: Double, scale: Int)] = [
    (0.06, 0.09, 4),
    (0.63, 0.05, 6),
    (0.36, 0.21, 4)
  ]

  /// 雲量が多いときに足す雲です。空が埋まるように配置します。
  private static let extraCloudLayout: [(x: Double, y: Double, scale: Int)] = [
    (0.82, 0.16, 5),
    (0.20, 0.30, 5),
    (0.50, 0.34, 4),
    (0.00, 0.19, 6),
    (0.70, 0.27, 4)
  ]

  var body: some View {
    ZStack {
      staticLayer
      animatedLayer
      shootingStarLayer
      rainLayer
    }
    .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
      .receive(on: DispatchQueue.main)) { _ in
      isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
    }
    .onChange(of: scenePhase, initial: true) { _, phase in
      if phase == .active {
        isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
      }
    }
  }

  private func drawingInterval(_ interval: TimeInterval) -> TimeInterval {
    isLowPowerModeEnabled ? interval * Self.lowPowerIntervalMultiplier : interval
  }

  /// 時刻が変わるまで描き直す必要のない層です。
  /// 走査量の多い空と路面はここに置き、動く層では触りません。
  private var staticLayer: some View {
    Canvas { context, size in
      drawSkyBase(in: &context, size: size)
      drawCelestialBody(in: &context, size: size)
      // 対岸は太陽や月より手前です。水平線に沈む様子を隠して奥行きを作ります。
      drawDistantShore(in: &context, size: size)
      drawGround(in: &context, size: size)
    }
  }

  /// 一定間隔で描き直す層です。
  /// 海面と、その上に重なる岸辺の水打ち際・バス停までをまとめて描きます。
  ///
  /// 「視差効果を減らす」設定がオンのときは描き直しをやめ、静止した一枚にします。
  /// 風景そのものは残したまま、絶え間なく動くことによる負担だけを取り除きます。
  @ViewBuilder
  private var animatedLayer: some View {
    if isStill {
      Canvas { context, size in
        drawSeaScene(in: &context, size: size, tick: Self.stillTick)
      }
    } else {
      TimelineView(.periodic(from: Self.animationEpoch, by: Self.animationInterval)) { timeline in
        let tick = Int(timeline.date.timeIntervalSinceReferenceDate / Self.animationInterval)

        Canvas { context, size in
          drawSeaScene(in: &context, size: size, tick: tick)
        }
      }
    }
  }

  /// 海と岸辺の一場面を描きます。動かす場合も止める場合も、同じ絵を使います。
  private func drawSeaScene(in context: inout GraphicsContext, size: CGSize, tick: Int) {
    // 飛行機は雲の向こう、カモメは雲の手前を飛びます。
    drawPlane(in: &context, size: size, tick: tick)
    // 雲は風で流れるので、静止した層ではなくここで描きます。
    drawClouds(in: &context, size: size, tick: tick)
    drawGulls(in: &context, size: size, tick: tick)
    drawWater(in: &context, size: size, tick: tick)
    drawSwell(in: &context, size: size, tick: tick)
    drawReflectionPath(in: &context, size: size, tick: tick)
    drawStars(in: &context, size: size, tick: tick / Self.twinkleTicks)
    drawShoreEdge(in: &context, size: size)
    drawSurf(in: &context, size: size, tick: tick)
    drawShip(in: &context, size: size, elapsed: Double(tick) * Self.animationInterval)
    // 花火は対岸の街の上、春霞は水平線のあたりに重ねます。
    drawFireworks(in: &context, size: size, tick: tick)
    drawSpringHaze(in: &context, size: size)
    // 街路樹、街灯、バス停は海より手前です。静止した層に描くと、
    // 支柱の上半分が海に覆われて見えなくなります。
    drawStreetTree(in: &context, size: size, tick: tick)
    drawUtilityPoles(in: &context, size: size)
    drawStreetLights(in: &context, size: size)
    drawBusStop(in: &context, size: size)
    drawRoadGlare(in: &context, size: size)
    // 霜と積もった雪は地面の上、霧の下に重ねます。
    drawFrost(in: &context, size: size)
    drawSnowCover(in: &context, size: size)
    // 霧は風景のいちばん最後に重ね、遠くのものほど霞ませます。
    drawFog(in: &context, size: size)
    // 舞う花びらと飛ぶ赤とんぼは、いちばん手前です。
    drawPetals(in: &context, size: size, tick: tick)
    drawDragonflies(in: &context, size: size, tick: tick)
  }

  /// いまの配色に添える、季節のモチーフです。
  private var motifs: SeasonalMotifs {
    SeasonalMotifs(palette: sky)
  }

  /// 潮の満ち引きを含めた、海と砂浜の境目の行です。
  /// 海・砂浜・泡・光の道のすべてがこの行を基準にします。
  /// 一部だけ潮位を反映すると、泡だけが砂浜の上へ取り残されます。
  private func tidalShoreRow(rowCount: Int) -> Int {
    min(max(Int(Self.shoreRatio * Double(rowCount)) + tideOffsetCells, 0), rowCount)
  }

  /// 潮の満ち引きを含めた、海と砂浜の境目の縦位置です。
  private func tidalShoreY(size: CGSize) -> CGFloat {
    snapped(CGFloat(Self.shoreRatio) * size.height)
      + CGFloat(tideOffsetCells) * Self.cellSize
  }

  /// 潮の満ち引きによる、波打ち際のずれです。
  ///
  /// 満潮のときは波が陸へ寄り、干潮のときは沖へ引きます。
  /// 約12.4時間で一巡するので、朝と夕で海際の位置が変わります。
  private var tideOffsetCells: Int {
    let phase = sin(sky.hour / Self.tidePeriodHours * 2 * .pi)
    return Int(phase * Double(Self.tideRangeCells))
  }

  /// 水平線を渡る船です。まれにしか通りません。
  private func drawShip(in context: inout GraphicsContext, size: CGSize, elapsed: Double) {
    let phase = elapsed.truncatingRemainder(dividingBy: Self.shipPeriod)
    guard phase < Self.shipDuration else { return }

    let cell = Self.cellSize
    let rowCount = max(Int(ceil(size.height / cell)), 1)
    let horizonRow = Int(Self.horizonRatio * Double(rowCount))
    let progress = phase / Self.shipDuration
    let column = Int((1 - progress) * size.width / cell)

    var path = Path()
    // 船体です。水平線のすぐ下、海の上に浮かべます。
    //
    // 水平線より上は対岸の街の影と同じ帯なので、そこに置くと影の中に紛れます。
    // 海側へ1マス下ろし、明るい海面に対する影として見えるようにします。
    for offset in 0..<Self.shipHullWidth {
      path.addRect(
        CGRect(
          x: CGFloat(column + offset) * cell,
          y: CGFloat(horizonRow + 1) * cell,
          width: cell,
          height: cell
        )
      )
    }
    // 船橋です。船体の中ほどに1段だけ載せます。
    path.addRect(
      CGRect(
        x: CGFloat(column + Self.shipHullWidth / 2 - 1) * cell,
        y: CGFloat(horizonRow) * cell,
        width: cell * 2,
        height: cell
      )
    )

    context.fill(path, with: .color(sky.skyBottom))
    context.fill(path, with: .color(Color.black.opacity(Self.shipDarkening)))
  }

  // MARK: - 通り過ぎるもの

  /// 海辺を飛ぶカモメの群れです。昼の、雨や雪の降っていないときにだけ現れます。
  private func drawGulls(in context: inout GraphicsContext, size: CGSize, tick: Int) {
    guard sky.nightness < Self.daytimeNightnessLimit, isFlyingWeather else { return }

    let elapsed = Double(tick) * Self.animationInterval
    let phase = elapsed.truncatingRemainder(dividingBy: Self.flightPeriod)
    guard phase < Self.gullDuration else { return }

    let columnCount = Int(ceil(size.width / Self.cellSize))
    // 群れの端から端までが画面の外へ抜けるよう、群れの長さだけ余分に進みます。
    let margin = 4 - (Self.gullFormation.map(\.dx).min() ?? 0)
    let travelled = Int(phase / Self.gullDuration * Double(columnCount + margin + 4)) - 4
    // 現れるたびに、飛ぶ向きを変えます。
    let isHeadingRight = Int(elapsed / Self.flightPeriod) % 2 == 0
    let baseRow = Int(Self.gullHeightRatio * size.height / Self.cellSize)

    var wings = Path()
    var tips = Path()
    for (index, position) in Self.gullFormation.enumerated() {
      let distance = travelled + position.dx
      let column = isHeadingRight ? distance : columnCount - distance
      let sway = sin(phase * 0.7 + Double(index) * 1.9) * 0.9
      let row = baseRow + position.dy + Int(sway.rounded())

      // 羽を上げる、広げる、下げる、広げるの4コマを繰り返します。
      let wingLift = [-1, 0, 1, 0][(tick + index) % 4]
      wings.addRect(cellRect(column: column - 1, row: row, width: 3, height: 1))
      for side in [-1, 1] {
        wings.addRect(cellRect(column: column + side * 2, row: row + wingLift))
        tips.addRect(cellRect(column: column + side * 3, row: row + wingLift * 2))
      }
    }
    context.fill(wings, with: .color(.white.opacity(0.95)))
    context.fill(tips, with: .color(Self.gullWingTipColor.opacity(0.8)))
  }

  /// 空高くを渡る飛行機です。昼は飛行機雲を引き、夜は灯りだけが瞬きます。
  private func drawPlane(in context: inout GraphicsContext, size: CGSize, tick: Int) {
    guard isFlyingWeather, weather.cloudCover < Self.planeCloudLimit else { return }

    let elapsed = Double(tick) * Self.animationInterval
    let phase = elapsed.truncatingRemainder(dividingBy: Self.flightPeriod) - Self.planeStart
    guard phase >= 0, phase < Self.planeDuration else { return }

    let columnCount = Int(ceil(size.width / Self.cellSize))
    let travel = Double(columnCount + Self.contrailLength + 10)
    let nose = Int(phase / Self.planeDuration * travel) - 5

    /// その列を飛ぶときの高さです。機体と飛行機雲で同じ道筋を使います。
    func row(atColumn column: Int) -> Int {
      let progress = Double(column) / Double(max(columnCount, 1))
      let ratio = Self.planeHeightRatio - Self.planeClimbRatio * progress
      return Int(ratio * size.height / Self.cellSize)
    }

    let planeRow = row(atColumn: nose)

    guard sky.nightness < Self.daytimeNightnessLimit else {
      // 夜は機体が見えないので、白い灯りと、瞬く赤い灯りだけを描きます。
      context.fill(Path(cellRect(column: nose, row: planeRow)), with: .color(.white.opacity(0.85)))
      if tick.isMultiple(of: 3) {
        context.fill(
          Path(cellRect(column: nose - 3, row: planeRow)),
          with: .color(Self.planeBeaconColor)
        )
      }
      return
    }

    for offset in 0..<Self.contrailLength {
      let column = nose - 6 - offset
      guard column >= 0, column < columnCount else { continue }
      let fade = 1 - Double(offset) / Double(Self.contrailLength)
      // 後ろへ行くほど、太く淡く散らします。
      context.fill(
        Path(cellRect(column: column, row: row(atColumn: column), width: 1, height: offset < 14 ? 1 : 2)),
        with: .color(.white.opacity(Self.contrailOpacity * fade))
      )
    }

    let fuselage = Path { path in
      path.addRect(cellRect(column: nose - 4, row: planeRow, width: 9, height: 1))
      path.addRect(cellRect(column: nose - 4, row: planeRow - 1, width: 2, height: 1))
      path.addRect(cellRect(column: nose - 4, row: planeRow - 2))
    }
    let wing = Path { path in
      path.addRect(cellRect(column: nose - 1, row: planeRow + 1, width: 2, height: 1))
      path.addRect(cellRect(column: nose - 2, row: planeRow + 2, width: 2, height: 1))
    }
    context.fill(fuselage, with: .color(.white))
    context.fill(wing, with: .color(Self.gullWingTipColor.opacity(0.75)))
  }

  /// カモメや飛行機が見える空模様かどうかです。
  private var isFlyingWeather: Bool {
    weather.precipitation == .none && !weather.isFoggy && !weather.hasThunder
  }

  /// 濡れた路面で光がどれだけ強く映るかです。
  /// 雨の夜は路面が鏡のようになり、街灯の光が伸びて明るく映ります。
  private var wetRoadFactor: Double {
    weather.isRaining ? Self.wetRoadGlowBoost : 1
  }

  /// 風の強さを0から1で表した値です。各要素の揺れ方をここに合わせます。
  private var windStrength: Double {
    min(weather.windSpeed / Self.strongWindSpeed, 1)
  }

  /// 街灯が点いているかどうかです。点灯と消灯はその日の日の出・日の入りに合わせます。
  private var isStreetLightOn: Bool {
    sky.isStreetLightOn
  }

  /// 点灯している街灯の、灯り部分の濃さです。
  private var streetLightBulbOpacity: Double {
    Self.streetLightBulbFloor + (1 - Self.streetLightBulbFloor) * sky.nightness
  }
  /// 街灯から路面へ広がる光の筋です。
  ///
  /// 灯りと路面の光だまりだけでは、光が届いている空間が見えません。
  /// 灯りを頂点に、路面へ向かって末広がりの筋を薄く敷きます。
  /// 空気に散った光なので、路面の光だまりよりさらに淡くします。
  private func drawStreetLightBeam(
    in context: inout GraphicsContext,
    size: CGSize,
    headRow: Int,
    roadRow: Int,
    centerColumn: Int
  ) {
    guard roadRow > headRow else { return }

    let cell = Self.cellSize
    let subdivision = Self.streetLightGlowSubdivision
    let beamCell = cell / CGFloat(subdivision)
    let centerX = CGFloat(centerColumn) * cell
    let topY = CGFloat(headRow + 1) * cell
    // 筋の着地点も光だまりに合わせて奥へずらします。
    let rowSteps = (roadRow - Self.streetLightGlowLift - headRow - 1) * subdivision
    guard rowSteps > 0 else { return }

    // 路面に着くときの広がりは、光だまりの幅に合わせます。
    let bottomHalfWidth = Double(Self.streetLightGlowWidth / 2 * subdivision)

    for step in 0..<rowSteps {
      let progress = Double(step) / Double(rowSteps)
      let y = topY + CGFloat(step) * beamCell
      guard y < size.height else { continue }

      // 灯りの真下ほど細く、路面に近づくほど広がります。
      let halfWidth = max(bottomHalfWidth * progress, 1)
      // 遠ざかるほど弱まります。
      let verticalFade = 1 - progress

      var rowPath = Path()
      for offset in -Int(halfWidth)...Int(halfWidth) {
        let horizontal = Double(abs(offset)) / halfWidth
        let intensity = max((1 - horizontal * horizontal) * verticalFade, 0)
        guard intensity > 0.03 else { continue }
        guard pseudoRandom(offset &* 29 &+ step &* 181 &+ centerColumn &* 11 &+ 7) < intensity else { continue }

        rowPath.addRect(
          CGRect(
            x: centerX + CGFloat(offset) * beamCell,
            y: y,
            width: beamCell,
            height: beamCell
          )
        )
      }

      context.fill(
        rowPath,
        with: .color(
          Self.streetLightColor.opacity(sky.nightness * Self.streetLightBeamOpacity * verticalFade)
        )
      )
    }
  }

  /// 道路沿いの電柱と電線です。
  ///
  /// 画面を横切る線が入ると構図が締まり、空と地面が結びつきます。
  private func drawUtilityPoles(in context: inout GraphicsContext, size: CGSize) {
    let cell = Self.cellSize
    let rowCount = max(Int(ceil(size.height / cell)), 1)
    let baseRow = Int(Self.roadRatio * Double(rowCount))
    let color = sky.skyBottom

    var path = Path()
    var wirePath = Path()
    var columns: [Int] = []

    for ratio in Self.utilityPoleRatios {
      let column = Int(ratio * size.width / cell)
      columns.append(column)

      // 支柱です。1マスだと空に溶けてしまうので、2マスの幅で立てます。
      for row in (baseRow - Self.utilityPoleHeight)..<baseRow where row >= 0 {
        path.addRect(
          CGRect(
            x: CGFloat(column) * cell,
            y: CGFloat(row) * cell,
            width: cell * CGFloat(Self.utilityPoleWidth),
            height: cell
          )
        )
      }

      // 腕木です。上下に2本渡します。
      for armOffset in [0, 4] {
        let armRow = baseRow - Self.utilityPoleHeight + armOffset
        guard armRow >= 0 else { continue }
        for offset in -(Self.utilityPoleArmWidth / 2)...(Self.utilityPoleArmWidth / 2) {
          path.addRect(
            CGRect(
              x: CGFloat(column + offset) * cell,
              y: CGFloat(armRow) * cell,
              width: cell,
              height: cell
            )
          )
        }
      }
    }

    // 電線です。電柱のあいだを、たるませながら渡します。
    let topRow = baseRow - Self.utilityPoleHeight
    columns.sort()
    for lineIndex in 0..<Self.powerLineCount {
      let lineRow = topRow + lineIndex * Self.powerLineSpacing
      guard lineRow >= 0 else { continue }

      var previousRow: Int?
      for column in 0..<max(Int(ceil(size.width / cell)), 1) {
        // 最も近い2本の電柱のあいだで、たるみを放物線で作ります。
        let row = lineRow + powerLineSag(atColumn: column, poles: columns)
        guard row >= 0, row < rowCount else { continue }

        // 隣の列と高さが変わるときは、そのあいだも埋めます。
        // 1マスずつ置くだけでは、たるみが階段状に途切れて見えます。
        let from = min(previousRow ?? row, row)
        let to = max(previousRow ?? row, row)
        for filled in from...to where filled >= 0 && filled < rowCount {
          wirePath.addRect(
            CGRect(x: CGFloat(column) * cell, y: CGFloat(filled) * cell, width: cell, height: cell)
          )
        }
        previousRow = row
      }
    }

    // 電線は電柱より細いので、同じ濃さで塗ると柵のように見えます。薄く落とします。
    context.fill(wirePath, with: .color(color))
    context.fill(wirePath, with: .color(Color.black.opacity(Self.powerLineInkOpacity)))
    context.fill(path, with: .color(color))
    context.fill(path, with: .color(Color.black.opacity(Self.utilityPoleInkOpacity)))
  }

  /// その列で電線がどれだけ垂れ下がるかです。
  ///
  /// 電線は電柱の腕木に留まっているので、電柱の位置では垂れ下がりが0になり、
  /// 電柱と電柱のちょうど中間で最も垂れます。画面の外にも電柱が続いているものとして、
  /// 両端の外側にも同じ間隔で仮の電柱を置き、端まで同じ形で垂らします。
  private func powerLineSag(atColumn column: Int, poles: [Int]) -> Int {
    guard let first = poles.first, poles.count >= 2 else { return 0 }

    // 電柱は等間隔に並んでいるので、隣り合う2本の間隔をそのまま周期に使います。
    let span = Double(poles[1] - first)
    guard span > 0 else { return 0 }
    // 最も近い電柱からの距離を、電柱の間隔に対する割合で求めます。
    let distance = (Double(column) - Double(first)) / span
    let local = distance - distance.rounded(.down)
    // 0と1で0、0.5で1になる山なりの曲線です。
    let position = 1 - abs(local - 0.5) * 2

    return Int(position * Double(Self.powerLineSag))
  }

  /// 砂浜と道路に積もった雪です。
  ///
  /// 降っているだけでは地面が変わらず、雪の日らしくなりません。
  /// 一面を白く塗ると平坦になるので、まだらに置いて路面を透けさせます。
  private func drawSnowCover(in context: inout GraphicsContext, size: CGSize) {
    guard let intensity = weather.snowIntensity else { return }

    let cell = Self.cellSize
    let columnCount = max(Int(ceil(size.width / cell)), 1)
    let rowCount = max(Int(ceil(size.height / cell)), 1)
    let startRow = tidalShoreRow(rowCount: rowCount)
    guard startRow < rowCount else { return }

    // 強い雪ほど濃く積もります。
    let baseCoverage = Self.snowDensity(for: intensity) / 1.4
    let patch = Self.snowPatchCells

    var path = Path()
    for row in startRow..<rowCount {
      // 手前ほど踏まれて雪が減ります。奥は面が詰まって見えるぶん白く残ります。
      let depth = Double(row - startRow) / Double(max(rowCount - startRow, 1))
      let coverage = baseCoverage * (1 - depth * Self.snowClearedRatio)

      for column in 0..<columnCount {
        // 1マスごとに散らすと砂嵐に見えるので、数マスをひとかたまりにして斑に積もらせます。
        let block = (row / patch) &* 4_099 &+ (column / patch) &* 17 &+ 53
        guard pseudoRandom(block) < coverage else { continue }
        path.addRect(
          CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
        )
      }
    }

    context.fill(path, with: .color(Self.snowColor.opacity(Self.snowCoverOpacity)))
  }

  /// 水平線のあたりにかかる霧です。遠くの景色を白く霞ませます。
  private func drawFog(in context: inout GraphicsContext, size: CGSize) {
    guard weather.isFoggy else { return }

    let cell = Self.cellSize
    let rowCount = max(Int(ceil(size.height / cell)), 1)
    let centerRow = Int(Self.horizonRatio * Double(rowCount))
    let band = Int(Self.fogBand * Double(rowCount))

    for offset in -band...band {
      let row = centerRow + offset
      guard row >= 0, row < rowCount else { continue }

      // 水平線から離れるほど薄くします。
      let distance = Double(abs(offset)) / Double(band)
      let opacity = Self.fogOpacity * (1 - distance)
      guard opacity > 0.01 else { continue }

      context.fill(
        Path(CGRect(x: 0, y: CGFloat(row) * cell, width: size.width, height: cell)),
        with: .color(Color.white.opacity(opacity))
      )
    }
  }

  /// 流れ星だけを描く層です。星が見える時間帯にだけ動かします。
  ///
  /// 流れ星は動きそのものが中身なので、
  /// 「視差効果を減らす」設定がオンのときは出しません。
  @ViewBuilder
  private var shootingStarLayer: some View {
    if !isStill, sky.nightness > Self.starVisibilityThreshold {
      TimelineView(.periodic(from: Self.animationEpoch, by: drawingInterval(Self.shootingStarInterval))) { timeline in
        let elapsed = timeline.date.timeIntervalSinceReferenceDate

        Canvas { context, size in
          drawShootingStar(in: &context, size: size, elapsed: elapsed)
        }
      }
      // 電力モードが変わった時点で描画スケジュールを組み直します。
      .id(isLowPowerModeEnabled)
    }
  }

  // MARK: - 流れ星

  /// 一定の周期で流れ星を1つ走らせます。
  /// 周期のうちごく短いあいだだけ現れ、残りの時間は何も描きません。
  private func drawShootingStar(
    in context: inout GraphicsContext,
    size: CGSize,
    elapsed: TimeInterval
  ) {
    let cycle = (elapsed / Self.shootingStarPeriod).rounded(.down)
    let timeInCycle = elapsed - cycle * Self.shootingStarPeriod

    guard timeInCycle < Self.shootingStarDuration else { return }

    let progress = timeInCycle / Self.shootingStarDuration
    let seed = Int(cycle)

    // 出現位置と向きは周期ごとに変わります。
    let startX = 0.08 + pseudoRandom(seed &* 13 &+ 1) * 0.84
    let startY = 0.04 + pseudoRandom(seed &* 13 &+ 2) * 0.22
    // 左下へ流れるか右下へ流れるかを決めます。
    let direction: Double = pseudoRandom(seed &* 13 &+ 3) < 0.5 ? -1 : 1
    // 斜めの傾きです。水平に近すぎない範囲で変えます。
    let slope = 0.45 + pseudoRandom(seed &* 13 &+ 4) * 0.35

    let travel = progress * Self.shootingStarTravel * Double(size.width)
    let headX = Double(size.width) * startX + travel * direction
    let headY = Double(size.height) * startY + travel * slope

    // 現れる瞬間と消える間際は淡くします。
    let fade = min(progress / 0.2, min((1 - progress) / 0.35, 1))

    var headPath = Path()
    var tailPath = Path()

    for segment in 0..<Self.shootingStarTail {
      let distance = Double(segment) * Double(Self.cellSize)
      let x = snapped(CGFloat(headX - distance * direction))
      let y = snapped(CGFloat(headY - distance * slope))

      let rect = CGRect(x: x, y: y, width: Self.cellSize, height: Self.cellSize)

      // 先端の数マスだけを明るく、残りを尾として薄く描きます。
      if segment < 3 {
        headPath.addRect(rect)
      } else {
        tailPath.addRect(rect)
      }
    }

    context.fill(
      tailPath,
      with: .color(Self.shootingStarColor.opacity(Self.shootingStarTailOpacity * fade))
    )
    context.fill(
      headPath,
      with: .color(Self.shootingStarColor.opacity(Self.shootingStarHeadOpacity * fade))
    )
  }

  /// 雨粒だけを描く層です。落下は速いので、海面より短い間隔で描き直します。
  ///
  /// 「視差効果を減らす」設定がオンでも雨は消しません。
  /// 雨が降っていること自体が伝えたい情報なので、落とさずに静止させます。
  @ViewBuilder
  private var rainLayer: some View {
    if weather.isRaining || weather.isSnowing || weather.hasThunder {
      if isStill {
        Canvas { context, size in
          drawPrecipitation(in: &context, size: size, frame: Self.stillTick, elapsed: 0)
        }
      } else {
        TimelineView(.periodic(from: Self.animationEpoch, by: drawingInterval(Self.rainInterval))) { timeline in
          let elapsed = timeline.date.timeIntervalSinceReferenceDate
          let frame = Int(elapsed / Self.rainInterval)

          Canvas { context, size in
            drawPrecipitation(in: &context, size: size, frame: frame, elapsed: elapsed)
          }
        }
        .id(isLowPowerModeEnabled)
      }
    }
  }

  // MARK: - 雨

  /// 降っているものと雷をまとめて描きます。
  private func drawPrecipitation(
    in context: inout GraphicsContext,
    size: CGSize,
    frame: Int,
    elapsed: Double
  ) {
    drawLightning(in: &context, size: size, elapsed: elapsed)
    if weather.isSnowing {
      drawSnow(in: &context, size: size, frame: frame)
    } else {
      drawRain(in: &context, size: size, frame: frame)
    }
  }

  /// 雷の光です。ときどき空全体が一瞬白みます。
  private func drawLightning(in context: inout GraphicsContext, size: CGSize, elapsed: Double) {
    guard weather.hasThunder, elapsed > 0 else { return }

    let phase = elapsed.truncatingRemainder(dividingBy: Self.lightningPeriod)
    guard phase < Self.lightningDuration else { return }

    // 光り始めが最も明るく、すぐに引きます。
    let strength = 1 - phase / Self.lightningDuration
    context.fill(
      Path(CGRect(origin: .zero, size: size)),
      with: .color(Color.white.opacity(strength * 0.5))
    )
  }

  /// 雪の量です。強さごとに、画面の列数に対する割合で決めます。
  private static func snowDensity(for intensity: RainIntensity) -> Double {
    switch intensity {
    case .light:
      return 0.5
    case .moderate:
      return 0.9
    case .heavy:
      return 1.4
    }
  }

  /// 雪を降らせます。雨より遅く、横に揺れながら落ちます。
  private func drawSnow(in context: inout GraphicsContext, size: CGSize, frame: Int) {
    guard let intensity = weather.snowIntensity else { return }

    let cell = Self.cellSize
    let columnCount = max(Int(ceil(size.width / cell)), 1)
    let rowCount = max(Int(ceil(size.height / cell)), 1)
    let dropCount = Int(Double(columnCount) * Self.snowDensity(for: intensity))
    let elapsed = Double(frame) * Self.rainInterval

    var path = Path()
    for index in 0..<dropCount {
      let column = Int(pseudoRandom(index * 3 + 1) * Double(columnCount))
      let speed = 0.6 + pseudoRandom(index * 5 + 2) * 0.8
      let travel = elapsed * Self.snowSpeedPerSecond * speed
      let row = Int(travel + pseudoRandom(index * 7 + 3) * Double(rowCount)) % rowCount
      // 風に流されて斜めに降ります。落ちた距離に比例して横へずれます。
      let slant = Double(row) * windStrength * Self.precipitationSlant
      // 横揺れは粒ごとに位相をずらし、同じ動きに見えないようにします。
      let sway = sin(elapsed * 1.6 + pseudoRandom(index * 11 + 5) * 6.28) * Self.snowSwayCells
      var x = (Double(column) + sway + slant)
        .truncatingRemainder(dividingBy: Double(columnCount))
      // 横揺れで左端より外へ出た粒は、右端から入り直させます。
      // 余りは割られる側の符号を引き継ぐので、負のままだと画面外に消えてしまいます。
      if x < 0 { x += Double(columnCount) }

      path.addRect(
        CGRect(x: CGFloat(x) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
      )
    }

    context.fill(path, with: .color(Self.snowColor.opacity(0.82)))
  }

  /// 雨粒を真下へ降らせます。粒はそれぞれ決まった速さで落ち、画面の下端まで来ると上へ戻ります。
  private func drawRain(in context: inout GraphicsContext, size: CGSize, frame: Int) {
    guard let intensity = weather.rainIntensity else { return }

    let columnCount = max(Int(ceil(size.width / Self.cellSize)), 1)
    let rowCount = max(Int(ceil(size.height / Self.cellSize)), 1)
    let cycleRows = rowCount + Self.rainDropLength
    let dropCount = Self.dropCount(for: intensity)

    var path = Path()

    for index in 0..<dropCount {
      // 粒ごとに速さを変え、同じ間隔で落ちているように見えないようにします。
      let speed = Self.rainSpeedPerSecond
        * Self.rainInterval
        * (0.75 + pseudoRandom(index &* 7 &+ 2) * 0.5)
      let phase = pseudoRandom(index &* 7 &+ 3) * Double(cycleRows)
      let travelled = (Double(frame) * speed + phase)
        .truncatingRemainder(dividingBy: Double(cycleRows))
      let headRow = Int(travelled) - Self.rainDropLength
      let baseColumn = Int(pseudoRandom(index &* 7 &+ 1) * Double(columnCount))

      // 風で流された粒が右の画面外へ抜けきると、左下に雨のない三角形が残ります。
      // 先頭が画面幅を何回ぶん越えたかを求め、その量だけ左へ戻して反対側から降らせます。
      // 戻す量は1粒のなかで共通にするので、斜めの線は途中で切れません。
      let span = Double(columnCount)
      let headSlant = Double(max(headRow, 0)) * windStrength * Self.precipitationSlant
      let wrapShift = ((Double(baseColumn) + headSlant) / span).rounded(.down) * span

      for segment in 0..<Self.rainDropLength {
        let row = headRow + segment
        guard row >= 0, row < rowCount else { continue }

        // 風に流されて斜めに降ります。落ちた距離に比例して横へずれます。
        let slant = Double(row) * windStrength * Self.precipitationSlant
        path.addRect(
          CGRect(
            x: CGFloat(Double(baseColumn) + slant - wrapShift) * Self.cellSize,
            y: CGFloat(row) * Self.cellSize,
            width: Self.cellSize,
            height: Self.cellSize
          )
        )
      }
    }

    context.fill(path, with: .color(Self.rainColor.opacity(weather.rainStrokeOpacity)))
  }

  /// 雨の強さごとの粒の数です。
  private static func dropCount(for intensity: RainIntensity) -> Int {
    switch intensity {
    case .light:
      return 45
    case .moderate:
      return 90
    case .heavy:
      return 150
    }
  }

  // MARK: - 空

  /// 空を数色だけで塗ります。
  /// 色の境目はベイヤーディザの市松模様でつなぎ、限られた色数のまま階調を表現します。
  /// 画面全体を空の色で埋め、海面は動く層があとから重ねます。
  private func drawSkyBase(in context: inout GraphicsContext, size: CGSize) {
    let colors = sky.quantizedSkyColors(steps: Self.skyColorSteps, weather: weather)
    let columnCount = max(Int(ceil(size.width / Self.cellSize)), 1)
    let rowCount = max(Int(ceil(size.height / Self.cellSize)), 1)

    // 同じ色が横に続く範囲を1つの矩形にまとめ、塗りの回数を色数だけに抑えます。
    var paths = [Path](repeating: Path(), count: colors.count)

    for row in 0..<rowCount {
      let verticalRatio = Double(row) / Double(max(rowCount - 1, 1))
      var runStartColumn = 0
      var runColorIndex = quantizedIndex(ratio: verticalRatio, row: row, column: 0)

      for column in 1...columnCount {
        // 行末では必ず区切るため、範囲外には色番号として-1を割り当てます。
        let colorIndex = column < columnCount
          ? quantizedIndex(ratio: verticalRatio, row: row, column: column)
          : -1

        guard colorIndex != runColorIndex else { continue }

        paths[runColorIndex].addRect(
          CGRect(
            x: CGFloat(runStartColumn) * Self.cellSize,
            y: CGFloat(row) * Self.cellSize,
            width: CGFloat(column - runStartColumn) * Self.cellSize,
            height: Self.cellSize
          )
        )
        runStartColumn = column
        runColorIndex = colorIndex
      }
    }

    for (index, color) in colors.enumerated() {
      context.fill(paths[index], with: .color(color))
    }
  }

  /// 海面を描きます。水平線を鏡として空を映し、映る位置は時間とともに波打ちます。
  private func drawWater(in context: inout GraphicsContext, size: CGSize, tick: Int) {
    let colors = sky.quantizedWaterColors(steps: Self.skyColorSteps, weather: weather)
    let columnCount = max(Int(ceil(size.width / Self.cellSize)), 1)
    let rowCount = max(Int(ceil(size.height / Self.cellSize)), 1)
    let startRow = max(Int(Self.horizonRatio * Double(rowCount)), 0)
    let endRow = tidalShoreRow(rowCount: rowCount)

    guard startRow < endRow else { return }

    // 波の位相です。時間とともに進み、映り込み全体が上下に揺れます。
    let phase = Double(tick) * Self.waveSpeed
    // 水平線の直下を暗くする範囲の行数です。
    let shadeRows = max(Int(Self.horizonShadeBand * Double(rowCount)), 1)
    var paths = [Path](repeating: Path(), count: colors.count)

    for row in startRow..<endRow {
      let rawRatio = Double(row) / Double(max(rowCount - 1, 1))
      let depth = rawRatio - Self.horizonRatio
      let waveOffset = sin(Double(row) * Self.waveFrequency + phase)
      let mirroredRatio = max(Self.horizonRatio - depth + waveOffset * Self.waveAmplitude, 0)

      // 水平線に近いほど沈ませ、遠くの海が暗く見えるようにします。
      let horizonDistance = Double(row - startRow) / Double(shadeRows)
      let shade = horizonDistance < 1 ? 1 - horizonDistance : 0

      // 波の山では明るく、谷では暗く見えるよう、選ぶ色をずらします。
      let brightnessShift = Int((waveOffset * Self.waveBrightness).rounded())
        - Int((shade * Self.horizonShadeDepth).rounded())

      var runStartColumn = 0
      var runColorIndex = waterColorIndex(
        row: row,
        column: 0,
        mirroredRatio: mirroredRatio,
        brightnessShift: brightnessShift
      )

      for column in 1...columnCount {
        // 行末では必ず区切るため、範囲外には使わない番号を割り当てます。
        let colorIndex = column < columnCount
          ? waterColorIndex(
              row: row,
              column: column,
              mirroredRatio: mirroredRatio,
              brightnessShift: brightnessShift
            )
          : -1

        guard colorIndex != runColorIndex else { continue }

        paths[runColorIndex].addRect(
          CGRect(
            x: CGFloat(runStartColumn) * Self.cellSize,
            y: CGFloat(row) * Self.cellSize,
            width: CGFloat(column - runStartColumn) * Self.cellSize,
            height: Self.cellSize
          )
        )

        runStartColumn = column
        runColorIndex = colorIndex
      }
    }

    for (index, color) in colors.enumerated() {
      context.fill(paths[index], with: .color(color))
    }
  }

  /// 岸辺の水打ち際です。海面の上に重ねる必要があるため、動く層で描きます。
  private func drawShoreEdge(in context: inout GraphicsContext, size: CGSize) {
    let shoreTop = tidalShoreY(size: size)
    drawDitheredEdge(in: &context, size: size, top: shoreTop, color: sky.shore)
  }

  /// そのマスに塗る海面の色番号を返します。
  private func waterColorIndex(
    row: Int,
    column: Int,
    mirroredRatio: Double,
    brightnessShift: Int
  ) -> Int {
    let baseIndex = quantizedIndex(ratio: mirroredRatio, row: row, column: column)
    return min(max(baseIndex + brightnessShift, 0), Self.skyColorSteps - 1)
  }

  /// 縦位置に対応する色を、量子化した何番目の色にするかを決めます。
  /// 隣り合う2色のどちらを塗るかは、ディザマトリクスのしきい値で分けます。
  private func quantizedIndex(ratio: Double, row: Int, column: Int) -> Int {
    let scaled = ratio * Double(Self.skyColorSteps - 1)
    let lowerIndex = min(Int(scaled), Self.skyColorSteps - 1)
    let fraction = scaled - Double(lowerIndex)
    let threshold = (Double(Self.ditherMatrix[row % 4][column % 4]) + 0.5) / 16

    return fraction > threshold ? min(lowerIndex + 1, Self.skyColorSteps - 1) : lowerIndex
  }

  // MARK: - 海面

  /// 沖から岸へ寄せる波を描きます。
  ///
  /// 横へ流すと川に見えてしまうため、波は縦方向に進めます。
  /// 深さから位相を作り、その山にあたる行だけへ横筋を置くことで、
  /// 波の帯が水平線から手前へ移動していきます。
  private func drawSwell(in context: inout GraphicsContext, size: CGSize, tick: Int) {
    let columnCount = max(Int(ceil(size.width / Self.cellSize)), 1)
    let allRowCount = max(Int(ceil(size.height / Self.cellSize)), 1)
    let horizonRow = Int(Self.horizonRatio * Double(allRowCount))
    // 岸辺から下は道路になるため、水面はそこまでを描きます。
    let rowCount = tidalShoreRow(rowCount: allRowCount)

    guard horizonRow + 1 < rowCount else { return }

    var ripplePath = Path()
    var crestPath = Path()

    for row in (horizonRow + 1)..<rowCount {
      let depth = Double(row - horizonRow) / Double(max(rowCount - horizonRow, 1))
      // 手前ほど波の間隔が広がるよう、深さを非線形に扱います。
      let progress = pow(depth, 0.7)
      let phase = progress * Self.swellFrequency - Double(tick) * Self.swellSpeed
      let crestHeight = sin(phase * 2 * .pi)

      // 列ごとのずれを足しても波が届かない行は、まとめて飛ばします。
      guard crestHeight > Self.swellThreshold - Self.swellWaveDepth * 2 * .pi else { continue }

      // 遠くの波ほど細かく、手前ほど筋がはっきり見えます。
      let chance = Self.swellChance * (0.35 + depth)
      // 波ごとに模様が変わるよう、何番目の波かを種に混ぜます。
      let waveIndex = Int(phase.rounded(.down))

      for column in 0..<columnCount {
        // 列ごとに位相をずらし、波の筋が一直線に揃わないようにします。
        let columnPhase = sin(Double(column) * Self.swellWaviness) * Self.swellWaveDepth
        let localHeight = sin((phase + columnPhase) * 2 * .pi)

        guard localHeight > Self.swellThreshold else { continue }

        // 頂点付近だけが白波になります。
        // 風が強いほどしきい値を下げ、白波が立ちやすくします。
        let isWhitecap = localHeight
          > Self.whitecapThreshold - windStrength * Self.windWhitecapBoost

        guard pseudoRandom(row &* 104_729 &+ column &+ waveIndex &* 7_919) < chance else {
          continue
        }

        let length = 2 + Int(pseudoRandom(row &* 53 &+ column &* 29) * 4)
        let rect = CGRect(
          x: CGFloat(column) * Self.cellSize,
          y: CGFloat(row) * Self.cellSize,
          width: CGFloat(length) * Self.cellSize,
          height: Self.cellSize
        )

        if isWhitecap {
          crestPath.addRect(rect)
        } else {
          ripplePath.addRect(rect)
        }
      }
    }

    context.fill(ripplePath, with: .color(sky.celestialTint.opacity(Self.rippleOpacity)))
    context.fill(crestPath, with: .color(Color.white.opacity(Self.whitecapOpacity)))
  }

  /// 太陽・月の真下に、手前ほど広がってまばらになる光の道を描きます。
  /// 粒の一部は描き直しのたびに入れ替わり、水面がゆらめいて見えます。
  private func drawReflectionPath(
    in context: inout GraphicsContext,
    size: CGSize,
    tick: Int
  ) {
    // 新月の夜は月そのものが見えないので、海に落ちる光の道も出しません。
    let strength = reflectionStrength
    guard strength > 0.02 else { return }

    let columnCount = max(Int(ceil(size.width / Self.cellSize)), 1)
    let allRowCount = max(Int(ceil(size.height / Self.cellSize)), 1)
    let horizonRow = Int(Self.horizonRatio * Double(allRowCount))
    let waterEndRow = tidalShoreRow(rowCount: allRowCount)

    guard horizonRow < waterEndRow else { return }

    let centerColumn = Int(Double(columnCount) * sky.celestialProgress)
    let bodyRadius = Double(celestialRadiusInCells())
    var path = Path()

    for row in horizonRow..<waterEndRow {
      let depth = Double(row - horizonRow) / Double(max(waterEndRow - horizonRow, 1))
      // 手前に来るほど光は横に広がり、粒はまばらになります。
      let halfWidth = max(bodyRadius * (1 + depth * Self.reflectionSpread), 1)
      let density = pow(1 - depth, 0.9) * Self.reflectionDensity

      for offset in -Int(halfWidth)...Int(halfWidth) {
        let column = centerColumn + offset
        guard column >= 0, column < columnCount else { continue }

        // 中心から離れるほど粒が現れにくくなります。
        let edgeFade = pow(1 - abs(Double(offset)) / halfWidth, 0.7)
        let chance = density * edgeFade

        // 一部の粒は留まり、残りが入れ替わることで、水面の一部だけが揺れます。
        let isStable = pseudoRandom(row &* 7_919 &+ column)
          < chance * Self.reflectionStableRatio
        let isFlickering = pseudoRandom(row &* 7_919 &+ column &+ tick &* 104_729)
          < chance * (1 - Self.reflectionStableRatio)

        guard isStable || isFlickering else { continue }

        path.addRect(
          CGRect(
            x: CGFloat(column) * Self.cellSize,
            y: CGFloat(row) * Self.cellSize,
            width: Self.cellSize,
            height: Self.cellSize
          )
        )
      }
    }

    // 月が細いほど、道も淡くなります。
    context.fill(
      path,
      // 秋の澄んだ月夜は、月明かりを強めます。
      with: .color(
        sky.celestialTint.opacity(min(Self.reflectionOpacity * strength * (1 + motifs.moonlightBoost), 1))
      )
    )
  }

  /// 波打ち際に白い泡を寄せます。周期的に前後して、寄せては返す動きになります。
  private func drawSurf(in context: inout GraphicsContext, size: CGSize, tick: Int) {
    let columnCount = max(Int(ceil(size.width / Self.cellSize)), 1)
    let rowCount = max(Int(ceil(size.height / Self.cellSize)), 1)
    // 潮の満ち引きで、波打ち際そのものの位置が上下します。
    let shoreRow = tidalShoreRow(rowCount: rowCount)

    // 寄せ引きの位相です。1のときが最も沖へ引き、0のときが最も岸へ寄せた状態です。
    let phase = (sin(Double(tick) / Self.surfPeriod * 2 * .pi) + 1) / 2
    var path = Path()

    for offset in 0..<Self.surfHeight {
      let row = shoreRow - offset - 1
      guard row >= 0, row < rowCount else { continue }

      // 岸に近い行ほど泡が残りやすく、沖へ行くほど波が引くと消えます。
      let coverage = phase * (1 - Double(offset) / Double(Self.surfHeight))

      for column in 0..<columnCount {
        guard pseudoRandom(row &* 8_191 &+ column &+ Int(phase * 7) &* 131) < coverage else {
          continue
        }

        path.addRect(
          CGRect(
            x: CGFloat(column) * Self.cellSize,
            y: CGFloat(row) * Self.cellSize,
            width: Self.cellSize,
            height: Self.cellSize
          )
        )
      }
    }

    context.fill(path, with: .color(Color.white.opacity(Self.surfOpacity)))
  }

  // MARK: - 地上

  /// 海の手前に岸辺と道路を敷きます。
  private func drawGround(in context: inout GraphicsContext, size: CGSize) {
    let shoreTop = tidalShoreY(size: size)
    let roadTop = snapped(CGFloat(Self.roadRatio) * size.height)

    context.fill(
      Path(CGRect(x: 0, y: shoreTop, width: size.width, height: roadTop - shoreTop)),
      with: .color(sky.shore)
    )

    context.fill(
      Path(CGRect(x: 0, y: roadTop, width: size.width, height: size.height - roadTop)),
      with: .color(sky.road)
    )
    drawDitheredEdge(in: &context, size: size, top: roadTop, color: sky.road)

    drawRoadWear(in: &context, size: size, roadTop: roadTop)
    drawRoadEdgeLine(in: &context, size: size, roadTop: roadTop)
    drawRoadCenterLine(in: &context, size: size)
  }

  /// 道路の海側に引く外側線です。
  ///
  /// 砂浜と路面が地続きに見えてしまうため、境目に沿って白線を1本敷きます。
  /// センターラインと違って途切れない実線ですが、
  /// 同じように所々剥がれさせて、引いたばかりの線に見えないようにします。
  private func drawRoadEdgeLine(
    in context: inout GraphicsContext,
    size: CGSize,
    roadTop: CGFloat
  ) {
    let cell = Self.cellSize
    let columnCount = max(Int(ceil(size.width / cell)), 1)
    let lineTop = roadTop + CGFloat(Self.roadEdgeLineOffset) * cell
    guard lineTop < size.height else { return }

    var path = Path()
    for column in 0..<columnCount {
      guard pseudoRandom(column &* 5_437 &+ 71) > Self.roadEdgeLineWearChance else { continue }
      path.addRect(
        CGRect(x: CGFloat(column) * cell, y: lineTop, width: cell, height: cell)
      )
    }

    context.fill(path, with: .color(sky.roadLine.opacity(0.62)))
  }

  /// 道路の表面に、ひび割れと色あせを表す粒を散らします。
  private func drawRoadWear(
    in context: inout GraphicsContext,
    size: CGSize,
    roadTop: CGFloat
  ) {
    let columnCount = max(Int(ceil(size.width / Self.cellSize)), 1)
    let rowCount = max(Int(ceil(size.height / Self.cellSize)), 1)
    let startRow = max(Int(roadTop / Self.cellSize), 0)

    var crackPath = Path()
    var fadePath = Path()

    for row in startRow..<rowCount {
      for column in 0..<columnCount {
        let value = pseudoRandom(row &* 6151 &+ column &* 97)
        let rect = CGRect(
          x: CGFloat(column) * Self.cellSize,
          y: CGFloat(row) * Self.cellSize,
          width: Self.cellSize,
          height: Self.cellSize
        )

        if value < Self.roadCrackChance {
          crackPath.addRect(rect)
        } else if value > 1 - Self.roadFadeChance {
          fadePath.addRect(rect)
        }
      }
    }

    context.fill(crackPath, with: .color(Color.black.opacity(0.13)))
    context.fill(fadePath, with: .color(sky.roadLine.opacity(0.10)))
  }

  /// 面の上端を市松で削り、境目が直線に見えないようにします。
  private func drawDitheredEdge(
    in context: inout GraphicsContext,
    size: CGSize,
    top: CGFloat,
    color: Color
  ) {
    let columnCount = max(Int(ceil(size.width / Self.cellSize)), 1)
    let topRow = Int(top / Self.cellSize)
    var path = Path()

    for offset in 0..<Self.groundEdgeRows {
      // 上の行ほど面が現れにくく、下の行ほど埋まっていきます。
      let coverage = Double(offset + 1) / Double(Self.groundEdgeRows + 1)
      let row = topRow - Self.groundEdgeRows + offset
      guard row >= 0 else { continue }

      for column in 0..<columnCount {
        let threshold = (Double(Self.ditherMatrix[row % 4][column % 4]) + 0.5) / 16
        guard threshold < coverage else { continue }

        path.addRect(
          CGRect(
            x: CGFloat(column) * Self.cellSize,
            y: CGFloat(row) * Self.cellSize,
            width: Self.cellSize,
            height: Self.cellSize
          )
        )
      }
    }

    context.fill(path, with: .color(color))
  }

  /// 道路の中央に破線を引きます。
  private func drawRoadCenterLine(in context: inout GraphicsContext, size: CGSize) {
    let lineTop = snapped(CGFloat(Self.roadLineRatio) * size.height)
    let columnCount = max(Int(ceil(size.width / Self.cellSize)), 1)
    let stride = Self.roadDashLength + Self.roadDashGap

    var path = Path()
    var column = 0

    while column < columnCount {
      // 1マスずつ描き、経年で剥がれた箇所を抜いていきます。
      for offset in 0..<Self.roadDashLength {
        let lineColumn = column + offset
        guard lineColumn < columnCount else { break }
        guard pseudoRandom(lineColumn &* 3389) > Self.roadLineWearChance else { continue }

        path.addRect(
          CGRect(
            x: CGFloat(lineColumn) * Self.cellSize,
            y: lineTop,
            width: Self.cellSize,
            height: Self.cellSize
          )
        )
      }
      column += stride
    }

    context.fill(path, with: .color(sky.roadLine.opacity(0.5)))
  }

  /// 道路のわきにバス停を1本立てます。
  private func drawBusStop(in context: inout GraphicsContext, size: CGSize) {
    let cell = Self.cellSize
    let baseY = snapped(CGFloat(Self.roadRatio) * size.height)
    let signWidth = CGFloat(Self.signSize) * cell
    let poleTop = baseY - CGFloat(Self.poleHeight) * cell
    let signLeft = snapped(CGFloat(Self.busStopRatio) * size.width)
    let poleLeft = signLeft + (signWidth - CGFloat(Self.poleWidth) * cell) / 2

    // 支柱です。実際のバス停と同じ白い柱にし、道路の白線と同じ色を使います。
    //
    // 1マス幅なので、剥げた箇所を抜いてしまうと柱が途切れて見えます。
    // 抜くかわりに薄くして、続いたまま色あせているように見せます。
    var polePath = Path()
    var poleWornPath = Path()
    for offset in 0..<Self.poleHeight {
      let rect = CGRect(
        x: snapped(poleLeft),
        y: poleTop + CGFloat(offset) * cell,
        width: CGFloat(Self.poleWidth) * cell,
        height: cell
      )

      if pseudoRandom(offset &* 7717 &+ 13) > Self.poleWearChance {
        polePath.addRect(rect)
      } else {
        poleWornPath.addRect(rect)
      }
    }
    context.fill(polePath, with: .color(sky.roadLine.opacity(Self.busStopPoleOpacity)))
    context.fill(poleWornPath, with: .color(sky.roadLine.opacity(Self.busStopPoleWornOpacity)))

    drawBusStopBase(in: &context, poleLeft: snapped(poleLeft), baseY: baseY)

    // 標識の板です。ドットで組んだ丸い板にします。
    let signRadius = Self.signSize / 2
    let signOrigin = CGPoint(x: signLeft, y: poleTop - signWidth)
    let signCenter = CGPoint(
      x: signOrigin.x + CGFloat(signRadius) * cell,
      y: signOrigin.y + CGFloat(signRadius) * cell
    )

    drawPixelDisc(
      in: &context,
      centerX: signCenter.x,
      centerY: signCenter.y,
      radiusInCells: signRadius,
      color: sky.signboard,
      opacity: 1
    )

    // 板のふちです。外周1マスだけを暗く縁取ります。
    drawPixelDisc(
      in: &context,
      centerX: signCenter.x,
      centerY: signCenter.y,
      radiusInCells: signRadius,
      innerRadiusInCells: signRadius - 1,
      color: sky.signboardInk,
      opacity: 0.85
    )

    drawSignWeathering(in: &context, origin: signOrigin, radiusInCells: signRadius)

    // 板の中身は具体的な絵にせず、案内が書かれていることを示す横線2本だけにします。
    var mark = Path()
    mark.addRect(
      CGRect(x: signOrigin.x + 3 * cell, y: signOrigin.y + 4 * cell, width: 5 * cell, height: cell)
    )
    mark.addRect(
      CGRect(x: signOrigin.x + 3 * cell, y: signOrigin.y + 6 * cell, width: 5 * cell, height: cell)
    )
    context.fill(mark, with: .color(sky.signboardInk.opacity(0.78)))
  }

  /// バス停の足元に置く重石です。
  ///
  /// 柱だけだと地面から生えているように見えます。
  /// 持ち運べる標識と同じように、足元へ台形の重石を置いて据わりをよくします。
  private func drawBusStopBase(
    in context: inout GraphicsContext,
    poleLeft: CGFloat,
    baseY: CGFloat
  ) {
    let cell = Self.cellSize
    let left = poleLeft - CGFloat(Self.busStopBaseWidth / 2) * cell
    let top = baseY - CGFloat(Self.busStopBaseHeight) * cell

    // 石だけは風景より細かい粒で描きます。
    // 風景と同じ粗さのままだと、角の丸みが段になって出てしまうためです。
    let subdivision = Self.busStopBaseSubdivision
    let unit = cell / CGFloat(subdivision)
    let columnCount = Self.busStopBaseWidth * subdivision
    let rowCount = Self.busStopBaseHeight * subdivision
    // 地面と接する部分です。ここだけ暗くして、置かれているように見せます。
    let shadowRow = rowCount - subdivision

    var path = Path()
    var topPath = Path()
    var coarseSpeckPath = Path()
    var fineSpeckPath = Path()
    var shadowPath = Path()

    for row in 0..<rowCount {
      for column in 0..<columnCount {
        guard isInsideRoundedBase(
          column: column,
          row: row,
          columnCount: columnCount,
          rowCount: rowCount
        ) else { continue }

        let rect = CGRect(
          x: left + CGFloat(column) * unit,
          y: top + CGFloat(row) * unit,
          width: unit,
          height: unit
        )
        path.addRect(rect)

        // 上を向いた面です。光が当たるぶん明るくします。
        if row < Self.busStopBaseTopRows {
          topPath.addRect(rect)
        }
        // 地面と接する部分です。ここだけ暗くして、置かれているように見せます。
        if row >= shadowRow {
          shadowPath.addRect(rect)
        }

        // 混ぜ込まれた砂利です。濃い粒と明るい粒を散らし、
        // 塗った面ではなく打ち込んだ面に見せます。
        let noise = pseudoRandom(row &* 8_837 &+ column &* 149 &+ 17)
        if noise < Self.busStopBaseSpeckleChance {
          coarseSpeckPath.addRect(rect)
        } else if noise > 1 - Self.busStopBaseSpeckleChance {
          fineSpeckPath.addRect(rect)
        }
      }
    }

    // 素地はアスファルトを明るくして作ります。
    // 白線の色をそのまま使うと、塗装したような平らな白い面になってしまいます。
    context.fill(path, with: .color(sky.road))
    context.fill(path, with: .color(Color.white.opacity(Self.busStopBaseLightening)))
    context.fill(topPath, with: .color(Color.white.opacity(Self.busStopBaseTopHighlight)))
    context.fill(coarseSpeckPath, with: .color(Color.black.opacity(Self.busStopBaseSpeckleInk)))
    context.fill(fineSpeckPath, with: .color(Color.white.opacity(Self.busStopBaseSpeckleLight)))
    context.fill(shadowPath, with: .color(Color.black.opacity(Self.busStopBaseShadowOpacity)))
  }

  /// その粒が、角を丸めた石の内側にあるかどうかです。
  ///
  /// 四隅だけを円で削り、それ以外は四角のまま残します。
  private func isInsideRoundedBase(
    column: Int,
    row: Int,
    columnCount: Int,
    rowCount: Int
  ) -> Bool {
    let radius = Double(Self.busStopBaseCornerRadius)
    guard radius > 0 else { return true }

    // 粒の中心で判定します。
    let x = Double(column) + 0.5
    let y = Double(row) + 0.5

    // 角の円の中心からどれだけ離れているかです。辺の上では0になります。
    let horizontal = max(radius - x, x - (Double(columnCount) - radius), 0)
    let vertical = max(radius - y, y - (Double(rowCount) - radius), 0)

    return horizontal * horizontal + vertical * vertical <= radius * radius
  }

  /// 標識の板に色あせの粒を散らし、長く風雨にさらされた面にします。
  /// 丸い板からはみ出さないよう、円の内側だけを対象にします。
  private func drawSignWeathering(
    in context: inout GraphicsContext,
    origin: CGPoint,
    radiusInCells: Int
  ) {
    let cell = Self.cellSize
    let squaredLimit = radiusInCells * radiusInCells
    var path = Path()

    for row in 0..<Self.signSize {
      for column in 0..<Self.signSize {
        let verticalDistance = row - radiusInCells
        let horizontalDistance = column - radiusInCells
        let squaredDistance = verticalDistance * verticalDistance
          + horizontalDistance * horizontalDistance

        guard squaredDistance <= squaredLimit else { continue }
        guard pseudoRandom(row &* 1301 &+ column &* 71) < 0.12 else { continue }

        path.addRect(
          CGRect(
            x: origin.x + CGFloat(column) * cell,
            y: origin.y + CGFloat(row) * cell,
            width: cell,
            height: cell
          )
        )
      }
    }

    context.fill(path, with: .color(Color.black.opacity(0.14)))
  }

  // MARK: - 星

  /// 夜空に星を散らします。位置は毎回同じで、一部の星だけが瞬きます。
  /// - Parameter tick: 瞬きの周期番号です。これが変わるたびに、瞬く星の組み合わせが入れ替わります。
  private func drawStars(in context: inout GraphicsContext, size: CGSize, tick: Int) {
    let visibility = sky.nightness
    guard visibility > Self.starVisibilityThreshold else { return }

    var faintPath = Path()
    var whitePath = Path()
    var bluePath = Path()
    var warmPath = Path()

    for index in 0..<Self.starCount {
      let horizontal = pseudoRandom(index &* 4 &+ 1)
      // 指数を掛けてゆるやかに上空へ寄せ、文字が並ぶ画面下部には星を置きません。
      let vertical = Self.starFieldTopInset
        + pow(pseudoRandom(index &* 4 &+ 2), 1.8)
        * (Self.starFieldRatio - Self.starFieldTopInset)
      let brightness = pseudoRandom(index &* 4 &+ 3)

      // 瞬いている間だけ星を消し、ドット絵らしい明滅にします。
      let isBlinking = pseudoRandom(index &* 977 &+ tick) > 0.9
      guard !isBlinking else { continue }

      // 空気の澄み具合に応じて、暗い星から隠れます。明るい星は季節を問わず見えます。
      // 夜空の色は変えずに、冬の澄んだ夜と春のかすんだ夜を見分けられるようにします。
      let isFaint = brightness <= Self.brightStarThreshold
      guard !isFaint || pseudoRandom(index &* 31 &+ 17) < sky.starClarity else { continue }

      let originX = snapped(CGFloat(horizontal) * size.width)
      let originY = snapped(CGFloat(vertical) * size.height)

      // 大半を非常に暗い星にし、明るい星をごく少数に絞ることで、
      // 均一な粒が降っているようには見えない奥行きを作ります。
      // 大きさは変えず、色と濃さだけで明るさの差を表します。
      if brightness > 0.992 {
        appendCell(to: &warmPath, x: originX, y: originY)
      } else if brightness > Self.brightStarThreshold {
        appendCell(to: &whitePath, x: originX, y: originY)
      } else if brightness > 0.80 {
        appendCell(to: &bluePath, x: originX, y: originY)
      } else {
        appendCell(to: &faintPath, x: originX, y: originY)
      }
    }

    context.fill(faintPath, with: .color(Self.faintStarColor.opacity(visibility * 0.26)))
    context.fill(bluePath, with: .color(Self.blueStarColor.opacity(visibility * 0.48)))
    context.fill(whitePath, with: .color(Self.brightStarColor.opacity(visibility * 0.88)))
    context.fill(warmPath, with: .color(Self.warmStarColor.opacity(visibility * 0.92)))
  }

  /// 1マスの星です。
  private func appendCell(to path: inout Path, x: CGFloat, y: CGFloat) {
    path.addRect(CGRect(x: x, y: y, width: Self.cellSize, height: Self.cellSize))
  }

  // MARK: - 雲

  /// 昼の空にドット絵の雲を置きます。夜が近づくにつれて薄くなります。
  private func drawClouds(in context: inout GraphicsContext, size: CGSize, tick: Int) {
    let visibility = 1 - sky.nightness
    guard visibility > 0.05 else { return }

    // 風で流れた距離です。時間と風速から求めるので、風が強いほど速く流れます。
    let elapsed = Double(tick) * Self.animationInterval
    let drift = elapsed * weather.windSpeed * Self.cloudDriftPerWind

    var path = Path()
    var faintPath = Path()

    // 晴れた日の雲は季節で形を変えます。
    let blend = sky.day.seasonBlend
    var pieces: [(x: Double, y: Double, piece: SeasonalCloudStyle.Piece)] = []
    for (slot, cloud) in Self.cloudLayout.enumerated() {
      let style = SeasonalCloudStyle(slot: slot, slotCount: Self.cloudLayout.count, blend: blend)
      for piece in style.pieces(forSlot: slot, baseScale: cloud.scale) {
        pieces.append((cloud.x + piece.offsetX, cloud.y + piece.offsetY, piece))
      }
    }
    // 雲量が多いほど、雲の数を増やします。曇りの雲は季節を問わず同じ形です。
    let extra = Int((weather.cloudCover * Double(Self.extraCloudCount)).rounded())
    for cloud in Self.extraCloudLayout.prefix(extra) {
      let piece = SeasonalCloudStyle.Piece(
        offsetX: 0,
        offsetY: 0,
        scale: cloud.scale,
        rows: SeasonalCloudStyle.softRows,
        isFaint: false
      )
      pieces.append((cloud.x, cloud.y, piece))
    }

    for (x, y, piece) in pieces {
      let unit = Self.cellSize * CGFloat(piece.scale)
      // 画面の外へ出たら反対側から戻します。
      let driftedX = (x + drift).truncatingRemainder(dividingBy: 1.4) - 0.2
      let baseX = snapped(CGFloat(driftedX) * size.width)
      let baseY = piece.bottomRatio.map {
        snapped(CGFloat($0) * size.height) - CGFloat(piece.rows.count) * unit
      } ?? snapped(CGFloat(y) * size.height)

      for (rowIndex, row) in piece.rows.enumerated() {
        let rect = CGRect(
          x: baseX + CGFloat(row.offsetX) * unit,
          y: baseY + CGFloat(rowIndex) * unit,
          width: CGFloat(row.width) * unit,
          height: unit
        )
        if piece.isFaint {
          faintPath.addRect(rect)
        } else {
          path.addRect(rect)
        }
      }
    }

    // 雲が多いほど厚く見せます。
    let thickness = 0.38 + weather.cloudCover * 0.34
    for (cloudPath, opacity) in [(path, 1.0), (faintPath, Self.faintCloudOpacity)] {
      let strength = visibility * thickness * opacity
      context.fill(cloudPath, with: .color(Color.white.opacity(strength)))
      // 白のままでは夕焼けの空から浮くので、水平線の色で染めます。
      // 昼は淡い青なので白のまま、夕方は橙に寄ります。
      context.fill(
        cloudPath,
        with: .color(sky.skyBottom.opacity(strength * Self.cloudTintStrength))
      )
    }
  }

  // MARK: - 季節のモチーフ

  /// 道路沿いの街路樹です。春は桜、夏は青葉、秋は紅葉が茂り、冬は葉を落とした枝になります。
  ///
  /// 季節が移るあいだは葉の粒をまばらにし、芽吹きや散り際を表します。
  /// 冬の夜は、葉のない枝にイルミネーションを灯します。
  private func drawStreetTree(in context: inout GraphicsContext, size: CGSize, tick: Int) {
    let cell = Self.cellSize
    let rowCount = max(Int(ceil(size.height / cell)), 1)
    let baseRow = Int(Self.roadRatio * Double(rowCount))
    let trunkColumn = Int(Self.streetTreeRatio * size.width / cell)
    let crownRow = baseRow - Self.streetTreeTrunkHeight

    // 幹は2マスの太さで立て、先端から枝を伸ばします。
    var trunkPath = Path()
    for row in crownRow..<baseRow {
      for offset in 0..<2 {
        trunkPath.addRect(cellRect(column: trunkColumn + offset, row: row))
      }
    }
    for branch in Self.streetTreeBranches {
      trunkPath.addRect(cellRect(column: trunkColumn + branch.dx, row: crownRow + branch.dy))
    }
    context.fill(trunkPath, with: .color(sky.treeTrunk))

    let crownCells = streetTreeCrownCells(trunkColumn: trunkColumn, crownRow: crownRow)

    let density = sky.foliageDensity
    if density > 0.01 {
      var leafPath = Path()
      var highlightPath = Path()
      for (column, row) in crownCells {
        // 茂り具合が低いほど、葉の粒がまばらになります。
        guard pseudoRandom(row &* 211 &+ column &* 17 &+ 5) < density else { continue }
        let rect = cellRect(column: column, row: row)
        // 左上から光が当たる面を明るくし、丸みを出します。
        let isLit = column - trunkColumn < 0 && row - crownRow < -3
          && Self.ditherMatrix[(row % 4 + 4) % 4][(column % 4 + 4) % 4] < 8
        if isLit {
          highlightPath.addRect(rect)
        } else {
          leafPath.addRect(rect)
        }
      }
      context.fill(leafPath, with: .color(sky.foliage))
      context.fill(highlightPath, with: .color(sky.foliageHighlight))
    }

    let illumination = motifs.illumination
    guard illumination > 0.01 else { return }
    var lightPath = Path()
    for (index, cell) in crownCells.enumerated() {
      guard pseudoRandom(index &* 13 &+ 7) < Self.illuminationChance else { continue }
      // 一部の灯りだけがゆっくり瞬きます。
      guard pseudoRandom(index &* 31 &+ tick / 3) > 0.15 else { continue }
      lightPath.addRect(cellRect(column: cell.column, row: cell.row))
    }
    context.fill(lightPath, with: .color(Self.illuminationColor.opacity(illumination)))
  }

  /// 街路樹の葉が茂るマスです。いくつかの円を重ねた形にします。
  private func streetTreeCrownCells(trunkColumn: Int, crownRow: Int) -> [(column: Int, row: Int)] {
    var cells: [(column: Int, row: Int)] = []
    let minimumColumn = Self.streetTreeCrown.map { $0.dx - $0.radius }.min() ?? 0
    let maximumColumn = Self.streetTreeCrown.map { $0.dx + $0.radius }.max() ?? 0
    let minimumRow = Self.streetTreeCrown.map { $0.dy - $0.radius }.min() ?? 0
    let maximumRow = Self.streetTreeCrown.map { $0.dy + $0.radius }.max() ?? 0

    for dy in minimumRow...maximumRow {
      for dx in minimumColumn...maximumColumn {
        let isInside = Self.streetTreeCrown.contains { circle in
          let x = dx - circle.dx
          let y = dy - circle.dy
          return Double(x * x + y * y) <= Self.squaredDiscLimit(forRadius: circle.radius)
        }
        guard isInside else { continue }
        cells.append((trunkColumn + dx, crownRow + dy))
      }
    }
    return cells
  }

  /// 春に舞う桜の花びらです。風に乗って、斜めにゆっくり落ちていきます。
  private func drawPetals(in context: inout GraphicsContext, size: CGSize, tick: Int) {
    let count = motifs.petalCount
    guard count > 0 else { return }

    let cell = Self.cellSize
    let columnCount = Double(max(Int(ceil(size.width / cell)), 1))
    let rowCount = Double(max(Int(ceil(size.height / cell)), 1))
    let top = rowCount * Self.petalTopRatio
    let span = rowCount * Self.roadRatio - top
    guard span > 0 else { return }

    var path = Path()
    for index in 0..<count {
      // 花びらごとに速さと揺れ方を変え、同じ動きに見えないようにします。
      let speed = 0.6 + pseudoRandom(index &* 7 &+ 1) * 0.6
      let travel = Double(tick) * speed + pseudoRandom(index &* 7 &+ 2) * span
      let row = top + travel.truncatingRemainder(dividingBy: span)
      let sway = sin(Double(tick) * 0.35 + Double(index)) * 2
      var column = (pseudoRandom(index &* 7 &+ 3) * columnCount - travel * 0.5 + sway)
        .truncatingRemainder(dividingBy: columnCount)
      // 左端より外へ流れた花びらは、右端から入り直させます。
      if column < 0 { column += columnCount }

      path.addRect(cellRect(column: Int(column), row: Int(row)))
    }
    context.fill(path, with: .color(Self.petalColor.opacity(0.9)))
  }

  /// 春霞です。水平線のあたりを白くかすませ、遠くの街をぼかします。
  private func drawSpringHaze(in context: inout GraphicsContext, size: CGSize) {
    let strength = motifs.haze
    guard strength > 0.005 else { return }

    let cell = Self.cellSize
    let rowCount = max(Int(ceil(size.height / cell)), 1)
    let horizonRow = Int(Self.horizonRatio * Double(rowCount))
    let band = max(Int(Self.hazeBand * Double(rowCount)), 1)

    for offset in -band...band {
      let row = horizonRow + offset
      guard row >= 0, row < rowCount else { continue }
      // 水平線で最も濃く、離れるほど薄くします。
      let opacity = strength * (1 - Double(abs(offset)) / Double(band))
      guard opacity > 0.005 else { continue }
      context.fill(
        Path(CGRect(x: 0, y: CGFloat(row) * cell, width: size.width, height: cell)),
        with: .color(Color.white.opacity(opacity))
      )
    }
  }

  /// 夏の強い日差しが、道路の奥に白く照り返す様子です。
  private func drawRoadGlare(in context: inout GraphicsContext, size: CGSize) {
    let strength = motifs.roadGlare
    guard strength > 0.01 else { return }

    let cell = Self.cellSize
    let columnCount = max(Int(ceil(size.width / cell)), 1)
    let rowCount = max(Int(ceil(size.height / cell)), 1)
    let roadRow = Int(Self.roadRatio * Double(rowCount))

    var path = Path()
    // 照り返しは道路の奥ほど強く見えるので、奥の数行だけに散らします。
    for row in (roadRow + 1)...(roadRow + 4) where row < rowCount {
      for column in 0..<columnCount {
        guard pseudoRandom(row &* 389 &+ column &* 47 &+ 11) < 0.35 else { continue }
        path.addRect(cellRect(column: column, row: row))
      }
    }
    context.fill(path, with: .color(Color.white.opacity(strength)))
  }

  /// 夏の夜、対岸で上がる遠くの花火です。
  ///
  /// 一度に1つだけ、小さく開いては消えます。
  /// 背景を止めているときは、開いた途中の一瞬を描きます。
  private func drawFireworks(in context: inout GraphicsContext, size: CGSize, tick: Int) {
    guard motifs.showsFireworks, !weather.isRaining else { return }

    let cycle = tick / Self.fireworksCycleTicks
    let phase = isStill ? Self.fireworksStillPhase : tick % Self.fireworksCycleTicks
    guard phase < Self.fireworksBurstTicks else { return }

    let cell = Self.cellSize
    let columnCount = Double(max(Int(ceil(size.width / cell)), 1))
    let rowCount = max(Int(ceil(size.height / cell)), 1)
    let horizonRow = Int(Self.horizonRatio * Double(rowCount))
    // 上がる位置は毎回変えます。対岸の建物より上で開きます。
    let centerColumn = Int((0.2 + pseudoRandom(cycle &* 17 &+ 3) * 0.6) * columnCount)
    let centerRow = horizonRow - 12 - Int(pseudoRandom(cycle &* 17 &+ 5) * 6)
    let radius = Double(1 + phase)
    // 開ききってから、ゆっくり消えます。
    let fade = phase < 4 ? 1 : 1 - Double(phase - 3) / 4

    var path = Path()
    for spark in 0..<Self.fireworkSparks {
      let angle = 2 * Double.pi * Double(spark) / Double(Self.fireworkSparks)
      let column = centerColumn + Int((cos(angle) * radius).rounded())
      let row = centerRow + Int((sin(angle) * radius).rounded())
      path.addRect(cellRect(column: column, row: row))
    }
    let color = Self.fireworkColors[cycle % Self.fireworkColors.count]
    context.fill(path, with: .color(color.opacity(0.85 * fade)))
  }

  /// 秋の昼、海辺を飛ぶ赤とんぼです。水平線の少し上を、ゆらゆらと行き来します。
  private func drawDragonflies(in context: inout GraphicsContext, size: CGSize, tick: Int) {
    let count = motifs.dragonflyCount
    guard count > 0 else { return }

    let cell = Self.cellSize
    let elapsed = Double(tick) * Self.animationInterval
    var bodyPath = Path()
    var wingPath = Path()

    for index in 0..<count {
      let baseX = 0.15 + pseudoRandom(index &* 11 &+ 1) * 0.7
      let baseY = 0.40 + pseudoRandom(index &* 11 &+ 2) * 0.12
      let x = baseX + sin(elapsed * 0.6 + Double(index) * 2) * 0.08
      let y = baseY + sin(elapsed * 1.3 + Double(index)) * 0.02
      let column = Int(x * size.width / cell)
      let row = Int(y * size.height / cell)

      // 胴は3マス、羽は胴の上下に1マスずつです。描き直すたびに羽を上下させます。
      for offset in 0..<3 {
        bodyPath.addRect(cellRect(column: column + offset, row: row))
      }
      let wingRow = (tick + index) % 2 == 0 ? row - 1 : row + 1
      wingPath.addRect(cellRect(column: column + 1, row: wingRow))
    }
    context.fill(wingPath, with: .color(Self.dragonflyWingColor.opacity(0.55)))
    context.fill(bodyPath, with: .color(Self.dragonflyColor))
  }

  /// 冬の朝、砂浜と道路に降りる霜です。日の出のあと、少しずつ解けていきます。
  private func drawFrost(in context: inout GraphicsContext, size: CGSize) {
    let strength = motifs.frost
    guard strength > 0.01 else { return }

    let cell = Self.cellSize
    let columnCount = max(Int(ceil(size.width / cell)), 1)
    let rowCount = max(Int(ceil(size.height / cell)), 1)
    let startRow = tidalShoreRow(rowCount: rowCount)
    guard startRow < rowCount else { return }

    var path = Path()
    for row in startRow..<rowCount {
      for column in 0..<columnCount {
        guard pseudoRandom(row &* 7_703 &+ column &* 59 &+ 3) < 0.07 else { continue }
        path.addRect(cellRect(column: column, row: row))
      }
    }
    context.fill(path, with: .color(Self.frostColor.opacity(0.35 * strength)))
  }

  /// 指定したマスの矩形です。
  private func cellRect(column: Int, row: Int, width: Int = 1, height: Int = 1) -> CGRect {
    CGRect(
      x: CGFloat(column) * Self.cellSize,
      y: CGFloat(row) * Self.cellSize,
      width: CGFloat(width) * Self.cellSize,
      height: CGFloat(height) * Self.cellSize
    )
  }

  // MARK: - 遠景と近景

  /// 水平線の向こうに見える対岸です。
  ///
  /// 空と海だけでは画面の奥が抜けてしまうため、遠くの陸地と建物の影を置きます。
  /// 色は空の色を暗くして作るので、時刻が変わっても風景から浮きません。
  private func drawDistantShore(in context: inout GraphicsContext, size: CGSize) {
    let cell = Self.cellSize
    let columnCount = max(Int(ceil(size.width / cell)), 1)
    let rowCount = max(Int(ceil(size.height / cell)), 1)
    let horizonRow = Int(Self.horizonRatio * Double(rowCount))

    var path = Path()
    for column in 0..<columnCount {
      let height = distantShoreHeight(atColumn: column)
      let topRow = max(horizonRow - height, 0)

      for row in topRow..<horizonRow {
        path.addRect(
          CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
        )
      }
    }

    // 空の色を暗くして作るので、時刻が変わっても風景から浮きません。
    context.fill(path, with: .color(sky.skyBottom))
    // 冬の澄んだ空気では、対岸の影が濃く、くっきり見えます。
    let darkening = Self.distantShoreDarkening + motifs.distantClarity * Self.distantClarityDarkening
    context.fill(path, with: .color(Color.black.opacity(darkening)))

    drawDistantLights(in: &context, size: size, horizonRow: horizonRow, columnCount: columnCount)
  }

  /// 対岸にともる灯りです。夜だけ現れ、海の向こうに街があることを示します。
  private func drawDistantLights(
    in context: inout GraphicsContext,
    size: CGSize,
    horizonRow: Int,
    columnCount: Int
  ) {
    guard sky.nightness > Self.starVisibilityThreshold else { return }

    let cell = Self.cellSize
    var path = Path()
    for column in 0..<columnCount {
      let height = distantShoreHeight(atColumn: column)
      guard height > Self.distantShoreBaseHeight + 1 else { continue }
      guard pseudoRandom(column * 53 + 29) > Self.distantLightChance else { continue }

      // 建物の高さの範囲で、窓の位置をひとつ決めます。
      let offset = 1 + Int(pseudoRandom(column * 61 + 7) * Double(height - 2))
      let row = horizonRow - offset
      guard row >= 0 else { continue }

      path.addRect(
        CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
      )
    }

    context.fill(
      path,
      with: .color(Self.distantLightColor.opacity(sky.nightness))
    )
  }

  /// 電柱に取り付けた街灯です。夜だけ点灯し、路面に光だまりを落とします。
  ///
  /// 支柱は電柱として描いてあるので、ここでは腕木と灯りだけを足します。
  private func drawStreetLights(in context: inout GraphicsContext, size: CGSize) {
    for (index, ratio) in Self.utilityPoleRatios.enumerated()
    where Self.lightedPoleIndices.contains(index) {
      drawStreetLight(in: &context, size: size, horizontalRatio: ratio)
    }
  }

  private func drawStreetLight(
    in context: inout GraphicsContext,
    size: CGSize,
    horizontalRatio: Double
  ) {
    let cell = Self.cellSize
    let rowCount = max(Int(ceil(size.height / cell)), 1)
    let roadRow = Int(Self.roadRatio * Double(rowCount))
    let baseColumn = Int(horizontalRatio * size.width / cell)

    // 腕木です。電柱の支柱から片側へ伸ばします。
    // 高さは水平線を基準に取り、電柱の腕木に近づきすぎないところで止めます。
    let horizonRow = Int(Self.horizonRatio * Double(rowCount))
    let lowestArmRow = roadRow - Self.utilityPoleHeight + 4
    let headRow = max(
      horizonRow - Self.streetLightAboveHorizon,
      lowestArmRow + Self.streetLightArmClearance
    )
    var armPath = Path()
    for offset in 0..<Self.streetLightHeadWidth {
      armPath.addRect(
        CGRect(
          x: CGFloat(baseColumn - offset) * cell,
          y: CGFloat(headRow) * cell,
          width: cell,
          height: cell
        )
      )
    }

    // 腕木の先に吊る灯りの外側です。消えているときはここだけが見えます。
    armPath.addRect(
      CGRect(
        x: CGFloat(baseColumn - Self.streetLightHeadWidth + 1) * cell,
        y: CGFloat(headRow + 1) * cell,
        width: cell * 2,
        height: cell
      )
    )

    // 電柱と同じ色で塗り、別々の柱ではなく1本の電柱に見えるようにします。
    context.fill(armPath, with: .color(sky.skyBottom))
    context.fill(armPath, with: .color(Color.black.opacity(Self.utilityPoleInkOpacity)))

    guard isStreetLightOn else { return }

    // 灯り本体と、路面に落ちる光だまりです。
    var glowPath = Path()
    glowPath.addRect(
      CGRect(
        x: CGFloat(baseColumn - Self.streetLightHeadWidth + 1) * cell,
        y: CGFloat(headRow + 1) * cell,
        width: cell * 2,
        height: cell
      )
    )
    // 灯りそのものは、空の暗さに正比例させると薄暮でほとんど見えません。
    // 点いていることが分かる下限を設け、そこから夜に向けて強くします。
    context.fill(glowPath, with: .color(Self.streetLightColor.opacity(streetLightBulbOpacity)))

    // 光だまりは、濃さを一律にすると縁がくっきり切れて貼り紙のように見えます。
    // 中心から楕円状に弱め、粒の密度と濃さの両方を落として滲ませます。
    drawStreetLightBeam(
      in: &context,
      size: size,
      headRow: headRow,
      roadRow: roadRow,
      centerColumn: baseColumn - Self.streetLightHeadWidth + 1
    )

    // 光だまりだけは半分の大きさの粒で描きます。
    // 風景と同じ粗さだと段が目立つため、ここだけ細かくして滑らかに落とします。
    let glowCell = cell / CGFloat(Self.streetLightGlowSubdivision)
    let subdivision = Self.streetLightGlowSubdivision
    let poolCenterX = CGFloat(baseColumn - Self.streetLightHeadWidth + 1) * cell
    // 道路の手前端ではなく、少し奥から光が当たるようにします。
    let poolTopY = CGFloat(roadRow - Self.streetLightGlowLift) * cell
    let halfWidth = Double(Self.streetLightGlowWidth / 2 * subdivision)
    let depth = Double(Self.streetLightGlowDepth * subdivision)

    for rowOffset in 0..<(Self.streetLightGlowDepth * subdivision) {
      let y = poolTopY + CGFloat(rowOffset) * glowCell
      guard y < size.height else { continue }

      var rowPath = Path()
      // 縦は光だまりの中ほどが最も広くなるようにします。
      // 上端がいちばん広いと、切り取った長方形のように見えてしまいます。
      let vertical = (Double(rowOffset) - depth / 2) / (depth / 2)

      let halfSpan = Self.streetLightGlowWidth / 2 * subdivision
      for offset in -halfSpan...halfSpan {
        let horizontal = Double(abs(offset)) / halfWidth
        // 楕円の内側だけを塗ります。中心が最も明るく、縁へ向かってなだらかに消えます。
        let intensity = max(1 - horizontal * horizontal - vertical * vertical, 0)
        guard intensity > 0.02 else { continue }
        // 粒の密度も明るさに従わせ、縁ほどまばらにします。
        guard pseudoRandom(offset &* 13 &+ rowOffset &* 137 &+ baseColumn &* 7 &+ 91) < intensity else { continue }

        rowPath.addRect(
          CGRect(
            x: poolCenterX + CGFloat(offset) * glowCell,
            y: y,
            width: glowCell,
            height: glowCell
          )
        )
      }

      // 濃さも中ほどで最も強くします。密度と濃さの両方を落とすことで縁が滲みます。
      let rowStrength = max(1 - vertical * vertical, 0)
      context.fill(
        rowPath,
        with: .color(
          Self.streetLightColor.opacity(
            sky.nightness * Self.streetLightGlowOpacity * rowStrength * wetRoadFactor
          )
        )
      )
    }
  }

  /// 対岸のある列の高さです。ほとんどは低い陸地で、ときどき建物が立ちます。
  private func distantShoreHeight(atColumn column: Int) -> Int {
    let noise = pseudoRandom(column * 7 + 13)
    guard noise > Self.distantBuildingChance else {
      // 低い陸地です。1セルだけ起伏をつけます。
      return Self.distantShoreBaseHeight + (pseudoRandom(column * 31 + 5) > 0.6 ? 1 : 0)
    }

    let extra = pseudoRandom(column * 17 + 3)
    let span = Self.distantShoreMaxHeight - Self.distantShoreBaseHeight
    return Self.distantShoreBaseHeight + Int(extra * Double(span)) + 1
  }

  // MARK: - 太陽と月

  /// 太陽または月です。時刻に応じて弧を描くように移動します。
  /// 昼は大きな太陽、夜は小さな月へと、大きさが連続的に切り替わります。
  private func drawCelestialBody(in context: inout GraphicsContext, size: CGSize) {
    // 高度0のときに水平線上へ、高度1のときに天頂へ来ます。
    let verticalRatio = Self.horizonRatio
      - (Self.horizonRatio - Self.zenithRatio) * sky.celestialAltitude
    let centerX = snapped(CGFloat(sky.celestialProgress) * size.width)
    let centerY = snapped(CGFloat(verticalRatio) * size.height)

    drawPixelDisc(
      in: &context,
      centerX: centerX,
      centerY: centerY,
      radiusInCells: celestialRadiusInCells(),
      color: sky.celestialTint,
      opacity: 0.92 * weather.celestialVisibility,
      // 日が沈んでいるあいだは月として扱い、実際の日付の満ち欠けで欠かします。
      moonPhase: sky.isSunUp ? nil : MoonPhase.phase(at: AppDate.now())
    )
  }

  /// いまの時刻に対応する太陽・月の半径をセル数で返します。
  /// 海面に落ちる光の幅も、この半径を基準にします。
  ///
  /// 太陽と月は、日の出と日の入りで軌道ごと入れ替わります。
  /// 空の暗さで大きさを混ぜると、日の入り前の太陽が縮んだり、
  /// 日の入り直後に昇る月が太陽の大きさで描かれたりするため、どちらか一方の大きさにします。
  private func celestialRadiusInCells() -> Int {
    sky.isSunUp ? Self.sunRadiusCells : Self.moonRadiusCells
  }

  /// セルを敷き詰めて円を描きます。
  /// `innerRadiusInCells` を指定すると、その内側を抜いた輪になります。
  private func drawPixelDisc(
    in context: inout GraphicsContext,
    centerX: CGFloat,
    centerY: CGFloat,
    radiusInCells: Int,
    innerRadiusInCells: Int = 0,
    color: Color,
    opacity: Double,
    moonPhase: Double? = nil
  ) {
    guard radiusInCells > 0 else { return }

    var path = Path()
    // 半径の半分を足して判定を緩めます。
    // ちょうど半径の二乗で切ると、上下左右に1マスだけ角が飛び出た形になります。
    let squaredLimit = Self.squaredDiscLimit(forRadius: radiusInCells)
    // 内側の半径が0のときは中心のマスまで塗ります。
    let squaredInnerLimit = innerRadiusInCells > 0
      ? Self.squaredDiscLimit(forRadius: innerRadiusInCells)
      : -1

    for row in -radiusInCells...radiusInCells {
      for column in -radiusInCells...radiusInCells {
        let squaredDistance = Double(row * row + column * column)
        guard squaredDistance <= squaredLimit,
              squaredDistance > squaredInnerLimit else { continue }
        if let moonPhase,
           !Self.isLitByMoonPhase(
             column: column,
             row: row,
             radiusInCells: radiusInCells,
             phase: moonPhase
           ) {
          continue
        }
        path.addRect(
          CGRect(
            x: centerX + CGFloat(column) * Self.cellSize,
            y: centerY + CGFloat(row) * Self.cellSize,
            width: Self.cellSize,
            height: Self.cellSize
          )
        )
      }
    }

    context.fill(path, with: .color(color.opacity(opacity)))
  }

  // MARK: - 補助

  /// 海に落ちる光の道の強さです。
  ///
  /// 昼は太陽なので満ち欠けに関係なく満ちた強さで、
  /// 夜へ近づくほど月の照らされている割合に従います。
  /// 新月では月が見えないため、光の道も消えます。
  private var reflectionStrength: Double {
    let illuminated = (1 - cos(2 * .pi * MoonPhase.phase(at: AppDate.now()))) / 2
    return (1 - sky.nightness * (1 - illuminated)) * weather.celestialVisibility
  }

  /// 月のそのマスが照らされているかどうかです。
  ///
  /// 明暗の境目は、円を横切る楕円になります。
  /// その行の円の半幅に位相の余弦を掛けた位置が境目で、
  /// 新月へ向かう側か満月へ向かう側かで、どちら側が光るかが入れ替わります。
  private static func isLitByMoonPhase(
    column: Int,
    row: Int,
    radiusInCells: Int,
    phase: Double
  ) -> Bool {
    let radius = Double(radiusInCells)
    let halfWidth = (radius * radius - Double(row * row)).squareRoot()
    let terminator = cos(2 * .pi * phase) * halfWidth
    return phase < 0.5
      ? Double(column) > terminator
      : Double(column) < -terminator
  }

  /// ドットで円を描くときの、中心からの距離の二乗のしきい値です。
  /// 半径の二乗そのままでは角が飛び出るため、半径の半分だけ緩めます。
  private static func squaredDiscLimit(forRadius radius: Int) -> Double {
    Double(radius * radius) + Double(radius) / 2
  }

  /// 座標をセルの境界に合わせます。これによりすべての要素が同じ格子に乗ります。
  private func snapped(_ value: CGFloat) -> CGFloat {
    (value / Self.cellSize).rounded(.down) * Self.cellSize
  }

  /// 同じ種からは常に同じ値を返す擬似乱数です。
  /// 星や雲の配置を画面更新のたびに変えないために使います。
  private func pseudoRandom(_ seed: Int) -> Double {
    var value = UInt64(bitPattern: Int64(seed)) &+ 0x9E37_79B9_7F4A_7C15
    value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
    value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
    value = value ^ (value >> 31)
    return Double(value % 1_000_000) / 1_000_000
  }
}

#Preview("朝") {
  SkyBackground().environment(\.sky, SkyPalette.at(hour: 7))
}

#Preview("昼") {
  SkyBackground().environment(\.sky, SkyPalette.at(hour: 12))
}

#Preview("夕方") {
  SkyBackground().environment(\.sky, SkyPalette.at(hour: 17.5))
}

#Preview("夜") {
  SkyBackground().environment(\.sky, SkyPalette.at(hour: 22))
}

#Preview("季節×時間帯") {
  // 同じ時刻で季節だけを変えた背景を並べ、季節ごとの違いを見比べます。
  let hours: [(hour: Double, label: String)] = [
    (7, "7:00"),
    (12, "12:00"),
    (17.5, "17:30"),
    (22, "22:00")
  ]

  return Grid(horizontalSpacing: 4, verticalSpacing: 4) {
    GridRow {
      Color.clear.frame(width: 1, height: 1)
      ForEach(hours, id: \.hour) { item in
        Text(verbatim: item.label).font(.caption2.monospacedDigit())
      }
    }
    ForEach(Season.allCases, id: \.self) { season in
      GridRow {
        Text(verbatim: "\(season)").font(.caption2)
        ForEach(hours, id: \.hour) { item in
          SkyCanvas()
            .environment(\.sky, SkyPalette.at(hour: item.hour, season: season))
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
      }
    }
  }
  .padding(8)
}
