import Foundation

/// 背景に描く空模様です。
///
/// 降っているもの・雲の量・霧・雷・風を別々に持ちます。
/// 「雨か晴れか」の2択では、曇りや雪や風を表せないためです。
struct SkyWeather: Codable, Equatable, Sendable {
  /// 降っているものです。
  enum Precipitation: Codable, Equatable, Sendable {
    case none
    case rain(RainIntensity)
    case snow(RainIntensity)
  }

  /// 降っているものです。
  var precipitation: Precipitation = .none
  /// 空を覆う雲の割合です。0が快晴、1が一面の曇りです。
  var cloudCover: Double = 0
  /// 霧が出ているかどうかです。
  var isFoggy: Bool = false
  /// 雷が鳴っているかどうかです。
  var hasThunder: Bool = false
  /// 風の強さです。毎秒何メートルかで持ちます。
  var windSpeed: Double = 0
  /// 次に雨が降り始めそうな時刻です。予報がないときや、以前の版が保存した天気ではnilです。
  var rainExpectedAt: Date? = nil

  /// 何も起きていない空です。
  static let clear = SkyWeather()

  /// 雨だけの空を作ります。
  static func rain(_ intensity: RainIntensity) -> SkyWeather {
    SkyWeather(precipitation: .rain(intensity), cloudCover: 0.9)
  }

  /// 雪だけの空を作ります。
  static func snow(_ intensity: RainIntensity) -> SkyWeather {
    SkyWeather(precipitation: .snow(intensity), cloudCover: 0.9)
  }

  /// 雲と降水によって空や天体が遮られる度合いです。
  var skyObscuration: Double {
    let precipitationCover: Double
    switch precipitation {
    case .none: precipitationCover = 0
    case .rain(.light), .snow(.light): precipitationCover = 0.55
    case .rain(.moderate), .snow(.moderate): precipitationCover = 0.8
    case .rain(.heavy), .snow(.heavy): precipitationCover = 1
    }
    return max(min(max(cloudCover, 0), 1), precipitationCover)
  }

  var celestialVisibility: Double {
    pow(1 - skyObscuration, 2)
  }

  /// まだ降っておらず、1時間以内に降り始めそうかどうかです。
  ///
  /// 予報は時刻で持ち、見るたびに判定します。取得時に「もうすぐ雨」と決めてしまうと、
  /// 通信できないあいだに古い案内が残り続けるためです。
  func expectsRain(at now: Date) -> Bool {
    guard precipitation == .none, let rainExpectedAt else { return false }
    let remaining = rainExpectedAt.timeIntervalSince(now)
    return remaining <= Self.rainNoticeLead && remaining > -Self.rainNoticeGrace
  }

  /// 雨が近いあいだだけ雲を増やした、背景用の空模様です。まだ降っていない雨は描きません。
  func anticipatingRain(at now: Date) -> SkyWeather {
    guard expectsRain(at: now) else { return self }
    var weather = self
    weather.cloudCover = max(cloudCover, Self.cloudCoverBeforeRain)
    return weather
  }

  /// 何秒前から雨を知らせるかです。
  private static let rainNoticeLead: TimeInterval = 60 * 60
  /// 予報の時刻を過ぎても、次の取得で降り始めが分かるまで案内を残す秒数です。
  private static let rainNoticeGrace: TimeInterval = 15 * 60
  /// 雨が近いときの雲の割合です。
  private static let cloudCoverBeforeRain: Double = 0.75

  var rainStrokeOpacity: Double {
    switch rainIntensity {
    case .light: return 0.5
    case .moderate: return 0.65
    case .heavy: return 0.8
    case nil: return 0
    }
  }

  var isRaining: Bool {
    if case .rain = precipitation { return true }
    return false
  }

  var rainIntensity: RainIntensity? {
    if case let .rain(intensity) = precipitation { return intensity }
    return nil
  }

  var isSnowing: Bool {
    if case .snow = precipitation { return true }
    return false
  }

  var snowIntensity: RainIntensity? {
    if case let .snow(intensity) = precipitation { return intensity }
    return nil
  }
}

/// 雨の強さです。降水量から3段階に分けます。
enum RainIntensity: Codable, Equatable, Sendable {
  case light
  case moderate
  case heavy

  /// 1時間あたりの降水量から強さを決めます。
  /// - Parameter millimeters: 直近1時間の降水量です。
  static func from(millimetersPerHour millimeters: Double) -> RainIntensity {
    if millimeters >= heavyThreshold {
      return .heavy
    }
    if millimeters >= moderateThreshold {
      return .moderate
    }
    return .light
  }

  /// 強い雨とみなす1時間あたりの降水量です。
  private static let heavyThreshold: Double = 4.0
  /// 並の雨とみなす1時間あたりの降水量です。
  private static let moderateThreshold: Double = 1.0
}

/// WMOの天気コードを解釈します。
/// コードの定義は Open-Meteo のドキュメントに準拠しています。
enum WeatherCodeInterpreter {
  /// 霧雨を表すコードです。
  private static let drizzleCodes: Set<Int> = [51, 53, 55, 56, 57]
  /// 雨を表すコードです。
  private static let rainCodes: Set<Int> = [61, 63, 65, 66, 67]
  /// にわか雨を表すコードです。
  private static let showerCodes: Set<Int> = [80, 81, 82]
  /// 雷雨を表すコードです。
  private static let thunderstormCodes: Set<Int> = [95, 96, 99]
  /// 雪を表すコードです。
  private static let snowCodes: Set<Int> = [71, 73, 75, 77, 85, 86]
  /// 霧を表すコードです。
  private static let fogCodes: Set<Int> = [45, 48]

  /// 天気コードが雨を表すかどうかを返します。
  /// 雪やあられは対象外とし、雨のときだけ背景を変えます。
  static func isRaining(code: Int) -> Bool {
    drizzleCodes.contains(code)
      || rainCodes.contains(code)
      || showerCodes.contains(code)
      || thunderstormCodes.contains(code)
  }

  /// 天気コードが雪を表すかどうかを返します。
  static func isSnowing(code: Int) -> Bool {
    snowCodes.contains(code)
  }

  /// 天気コードと観測値から空模様を組み立てます。
  /// - Parameters:
  ///   - code: WMOの天気コードです。
  ///   - precipitation: 直近1時間の降水量です。
  ///   - cloudCover: 空を覆う雲の割合です。百分率で渡します。
  ///   - windSpeed: 風の強さです。毎秒何メートルかで渡します。
  static func weather(
    code: Int,
    precipitation: Double,
    cloudCover: Double = 0,
    windSpeed: Double = 0
  ) -> SkyWeather {
    var weather = SkyWeather()
    weather.cloudCover = min(max(cloudCover / 100, 0), 1)
    weather.windSpeed = max(windSpeed, 0)
    weather.isFoggy = fogCodes.contains(code)
    weather.hasThunder = thunderstormCodes.contains(code)

    if isSnowing(code: code) {
      weather.precipitation = .snow(RainIntensity.from(millimetersPerHour: precipitation))
    } else if isRaining(code: code) {
      // 雷雨は降水量が少なくても強い雨として扱います。
      let intensity = thunderstormCodes.contains(code)
        ? RainIntensity.heavy
        : RainIntensity.from(millimetersPerHour: precipitation)
      weather.precipitation = .rain(intensity)
    }

    return weather
  }
}

/// これから降る雨の予報です。
enum RainForecast {
  /// 予報1つ分の長さです。
  static let slotDuration: TimeInterval = 15 * 60
  /// 傘の用意を勧める、1時間あたりの最小の降水量です。
  private static let noticeableRainPerHour: Double = 0.5

  /// 15分ごとの予報から、次に雨が降り始めそうな時刻を求めます。
  ///
  /// 各値は、その時刻までの15分間の降水量です。
  /// 海浜幕張では1時間ごとの予報を分けた値なので、降り始めの分までは分かりません。
  /// - Parameter observedAt: 現在の天気の時刻です。これより後の予報だけを使います。
  static func onset(
    times: [TimeInterval],
    precipitation: [Double?],
    codes: [Int?],
    observedAt: TimeInterval
  ) -> Date? {
    for (time, (amount, code)) in zip(times, zip(precipitation, codes)) where time > observedAt {
      guard let amount, let code, WeatherCodeInterpreter.isRaining(code: code) else { continue }
      let perHour = amount * (60 * 60 / slotDuration)
      if perHour >= noticeableRainPerHour {
        return Date(timeIntervalSince1970: time - slotDuration)
      }
    }
    return nil
  }
}

/// 天気の取得に失敗した理由です。
enum WeatherServiceError: LocalizedError, Equatable {
  case invalidURL
  case requestFailed
  case invalidResponse

  var errorDescription: String? {
    switch self {
    case .invalidURL:
      return L10n.Weather.invalidURL
    case .requestFailed:
      return L10n.Weather.requestFailed
    case .invalidResponse:
      return L10n.Weather.decodingFailed
    }
  }
}
