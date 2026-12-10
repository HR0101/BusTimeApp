import Foundation

struct TimetableTripReport: Identifiable, Equatable, Sendable {
  struct SummaryLine: Identifiable {
    let id: String
    let text: String
  }

  let id = UUID()
  let routeID: String?
  let routeName: String
  let tripStops: String?
  let serviceDate: String
  let departure: String
  let arrival: String

  init(routeID: String? = nil, routeName: String, serviceDate: Date, bus: Bus) {
    let dateFormat = Date.ISO8601FormatStyle(timeZone: AppCalendar.timeZone).year().month().day()
    self.routeID = routeID
    self.routeName = routeName
    self.tripStops = bus.stopSummary == routeName ? nil : bus.stopSummary
    self.serviceDate = dateFormat.format(serviceDate)
    self.departure = bus.departure
    self.arrival = bus.arrival
  }

  var summary: [SummaryLine] {
    var lines = [SummaryLine(id: "route", text: L10n.Report.route(routeName))]
    if let tripStops {
      lines.append(SummaryLine(id: "stops", text: L10n.Report.tripStops(tripStops)))
    }
    lines += [
      SummaryLine(id: "service-date", text: L10n.Report.serviceDate(serviceDate)),
      SummaryLine(id: "times", text: L10n.Report.tripTimes(departure, arrival))
    ]
    return lines
  }

  var summaryLines: [String] { summary.map { $0.text } }

  var payload: InquiryTripPayload {
    InquiryTripPayload(
      routeID: routeID,
      routeName: routeName,
      tripStops: tripStops,
      serviceDate: serviceDate,
      departureTime: departure.count == 4 ? "0" + departure : departure,
      arrivalTime: arrival.count == 4 ? "0" + arrival : arrival
    )
  }
}

enum InquiryCategory: String, CaseIterable, Identifiable, Codable, Sendable {
  case timetableError = "timetable_error"
  case bug = "bug"
  case feedback = "feedback"
  case other = "other"

  var id: Self { self }

  var title: String {
    switch self {
    case .timetableError:
      return L10n.Inquiry.categoryTimetableError
    case .bug:
      return L10n.Inquiry.categoryBug
    case .feedback:
      return L10n.Inquiry.categoryFeedback
    case .other:
      return L10n.Inquiry.categoryOther
    }
  }
}

struct InquiryTripPayload: Encodable, Equatable, Sendable {
  let routeID: String?
  let routeName: String
  let tripStops: String?
  let serviceDate: String
  let departureTime: String
  let arrivalTime: String

  enum CodingKeys: String, CodingKey {
    case routeID = "route_id"
    case routeName = "route_name"
    case tripStops = "trip_stops"
    case serviceDate = "service_date"
    case departureTime = "departure_time"
    case arrivalTime = "arrival_time"
  }
}

struct InquirySubmission: Encodable, Equatable, Sendable {
  let category: InquiryCategory
  let message: String
  let trip: InquiryTripPayload?
  let appVersion: String?
  let locale: String?
  let idempotencyKey = UUID()

  enum CodingKeys: String, CodingKey {
    case category
    case message
    case trip
    case appVersion = "app_version"
    case locale
  }
}

struct InquiryReceipt: Decodable, Equatable, Sendable {
  let id: String
  let status: String
  let createdAt: String

  enum CodingKeys: String, CodingKey {
    case id
    case status
    case createdAt = "created_at"
  }
}

enum InquirySubmissionError: Error, Equatable, LocalizedError {
  case notConfigured
  case offline
  case rateLimited
  case invalidInput
  case serverError
  case networkError

  var errorDescription: String? {
    switch self {
    case .notConfigured:
      return L10n.Inquiry.errorNotConfigured
    case .offline:
      return L10n.Inquiry.errorOffline
    case .rateLimited:
      return L10n.Inquiry.errorRateLimited
    case .invalidInput:
      return L10n.Inquiry.errorInvalidInput
    case .serverError, .networkError:
      return L10n.Inquiry.errorServer
    }
  }
}

protocol InquirySubmitting: Sendable {
  func submit(_ submission: InquirySubmission) async throws -> InquiryReceipt
}

enum InquiryServiceFactory {
  static func makeDefault(session: URLSession = .shared) -> any InquirySubmitting {
    #if DEBUG
    if let mode = DebugInquiryService.fromLaunchArguments() {
      return mode
    }
    #endif
    return CloudflareInquiryService.configured(session: session) ?? UnconfiguredInquiryService()
  }

  static func currentAppVersion(bundle: Bundle = .main) -> String? {
    let short = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let build = (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String)?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let raw: String?
    switch (short, build) {
    case let (s?, b?) where !s.isEmpty && !b.isEmpty:
      raw = "\(s) (\(b))"
    case let (s?, _) where !s.isEmpty:
      raw = s
    case let (_, b?) where !b.isEmpty:
      raw = b
    default:
      raw = nil
    }
    guard let raw else { return nil }
    let cleaned = raw.replacingOccurrences(of: "\n", with: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleaned.isEmpty else { return nil }
    return String(cleaned.prefix(40))
  }

  static func currentLocaleIdentifier(locale: Locale = .current) -> String? {
    let raw = Locale.preferredLanguages.first ?? locale.identifier
    let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
    let scalars = raw.unicodeScalars.filter { allowed.contains($0) }
    let sanitized = String(String(scalars).prefix(20))
    return sanitized.isEmpty ? nil : sanitized
  }
}

struct UnconfiguredInquiryService: InquirySubmitting {
  func submit(_ submission: InquirySubmission) async throws -> InquiryReceipt {
    throw InquirySubmissionError.notConfigured
  }
}

struct CloudflareInquiryService: InquirySubmitting {
  let baseURL: URL
  private let session: URLSession

  init(baseURL: URL, session: URLSession = .shared) {
    self.baseURL = baseURL
    self.session = session
  }

  static func configured(
    bundle: Bundle = .main,
    arguments: [String] = ProcessInfo.processInfo.arguments,
    session: URLSession = .shared
  ) -> CloudflareInquiryService? {
    guard let url = endpointURL(bundle: bundle, arguments: arguments) else { return nil }
    return CloudflareInquiryService(baseURL: url, session: session)
  }

  static func endpointURL(
    bundle: Bundle = .main,
    arguments: [String] = ProcessInfo.processInfo.arguments
  ) -> URL? {
    var endpoint = (bundle.object(forInfoDictionaryKey: "InquiryAPIBaseURL") as? String)
      ?? (bundle.object(forInfoDictionaryKey: "TimetableAPIBaseURL") as? String)
    #if DEBUG
    for key in ["InquiryAPIBaseURL", "TimetableAPIBaseURL"] {
      if let index = arguments.firstIndex(of: key), arguments.indices.contains(index + 1) {
        endpoint = arguments[index + 1]
        break
      }
    }
    #endif
    guard let endpoint, let url = URL(string: endpoint), let host = url.host else { return nil }
    #if DEBUG
    let allowedLocal = url.scheme == "http" && ["localhost", "127.0.0.1"].contains(host)
    guard url.scheme == "https" || allowedLocal else { return nil }
    #else
    guard url.scheme == "https" else { return nil }
    #endif
    return url
  }

  func submit(_ submission: InquirySubmission) async throws -> InquiryReceipt {
    var request = URLRequest(
      url: baseURL.appendingPathComponent("inquiries"),
      cachePolicy: .reloadIgnoringLocalCacheData
    )
    request.httpMethod = "POST"
    request.timeoutInterval = 15
    request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue(submission.idempotencyKey.uuidString.lowercased(), forHTTPHeaderField: "Idempotency-Key")
    request.httpBody = try JSONEncoder().encode(submission)

    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request)
    } catch let urlError as URLError {
      AppLogger.inquiry.error("Inquiry transport failed: \(urlError.code.rawValue)")
      switch urlError.code {
      case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
        throw InquirySubmissionError.offline
      default:
        throw InquirySubmissionError.networkError
      }
    } catch {
      AppLogger.inquiry.error("Inquiry transport failed")
      throw InquirySubmissionError.networkError
    }

    guard let httpResponse = response as? HTTPURLResponse else {
      throw InquirySubmissionError.serverError
    }

    switch httpResponse.statusCode {
    case 200..<300:
      do {
        return try JSONDecoder().decode(InquiryReceipt.self, from: data)
      } catch {
        AppLogger.inquiry.error("Inquiry response decoding failed")
        throw InquirySubmissionError.serverError
      }
    case 429:
      throw InquirySubmissionError.rateLimited
    case 400, 409, 413, 415, 422:
      throw InquirySubmissionError.invalidInput
    default:
      AppLogger.inquiry.error("Inquiry HTTP status: \(httpResponse.statusCode)")
      throw InquirySubmissionError.serverError
    }
  }
}

#if DEBUG
struct DebugInquiryService: InquirySubmitting {
  enum Mode: String {
    case success
    case offline
    case rateLimit
    case serverError
  }

  let mode: Mode

  static func fromLaunchArguments(
    arguments: [String] = ProcessInfo.processInfo.arguments
  ) -> DebugInquiryService? {
    guard let index = arguments.firstIndex(of: "-UITestInquiryMode"),
          arguments.indices.contains(index + 1),
          let mode = Mode(rawValue: arguments[index + 1]) else {
      return nil
    }
    return DebugInquiryService(mode: mode)
  }

  func submit(_ submission: InquirySubmission) async throws -> InquiryReceipt {
    switch mode {
    case .success:
      return InquiryReceipt(
        id: "inq_uitest_0001",
        status: "received",
        createdAt: "2026-12-10T00:00:00Z"
      )
    case .offline:
      throw InquirySubmissionError.offline
    case .rateLimit:
      throw InquirySubmissionError.rateLimited
    case .serverError:
      throw InquirySubmissionError.serverError
    }
  }
}
#endif
