import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct TimetableTripReport: Identifiable {
  // 同じアドレスを BusTimeApp の公開プライバシーポリシーにも掲載しています。
  static let recipient = "hr0101.dev@gmail.com"

  let id = UUID()
  let text: String

  init(routeName: String, serviceDate: Date, bus: Bus) {
    let dateFormat = Date.ISO8601FormatStyle(timeZone: AppCalendar.timeZone).year().month().day()
    var lines = [L10n.Report.route(routeName)]
    if bus.stopSummary != routeName {
      lines.append(L10n.Report.tripStops(bus.stopSummary))
    }
    lines += [
      L10n.Report.serviceDate(dateFormat.format(serviceDate)),
      L10n.Report.tripTimes(bus.departure, bus.arrival),
      "",
      L10n.Report.details,
      ""
    ]
    text = lines.joined(separator: "\n")
  }

  func emailURL(with body: String) -> URL? {
    let emailBody = body.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
      .replacingOccurrences(of: "\n", with: "\r\n")
    var components = URLComponents()
    components.scheme = "mailto"
    components.path = Self.recipient
    components.queryItems = [
      URLQueryItem(name: "subject", value: L10n.Report.subject),
      URLQueryItem(name: "body", value: emailBody)
    ]
    components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    return components.url
  }
}

struct TimetableTripReportView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @State private var draft: String
  @State private var mailUnavailable = false
  @State private var didCopy = false
  let report: TimetableTripReport

  init(report: TimetableTripReport) {
    self.report = report
    _draft = State(initialValue: report.text)
  }

  private var hasDraftText: Bool {
    !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          Text(L10n.Report.editPrompt)

          TextEditor(text: $draft)
            .font(.body)
            .frame(minHeight: 210)
            .padding(8)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityLabel(L10n.Report.editorLabel)

          Button {
            openMail()
          } label: {
            Label(L10n.Report.openMail, systemImage: "envelope")
              .frame(minHeight: SkyMetrics.minimumTapSize)
          }
          .disabled(!hasDraftText)

          if mailUnavailable {
            Text(L10n.Report.mailUnavailable(TimetableTripReport.recipient))
              .foregroundStyle(.secondary)
          }

          Button {
            UIPasteboard.general.setItems(
              [[UTType.utf8PlainText.identifier: draft]],
              options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(10 * 60)]
            )
            didCopy = true
            AccessibilityNotification.Announcement(L10n.Report.copied).post()
          } label: {
            Label(didCopy ? L10n.Report.copied : L10n.Report.copy,
                  systemImage: didCopy ? "checkmark" : "doc.on.doc")
              .frame(minHeight: SkyMetrics.minimumTapSize)
          }
          .disabled(!hasDraftText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
      }
      .onChange(of: draft) { didCopy = false }
      .navigationTitle(L10n.Report.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(L10n.Common.close) { dismiss() }
        }
      }
    }
  }

  private func openMail() {
    guard let url = report.emailURL(with: draft) else {
      showMailUnavailable()
      return
    }
    openURL(url) { accepted in
      if accepted {
        mailUnavailable = false
      } else {
        showMailUnavailable()
      }
    }
  }

  private func showMailUnavailable() {
    mailUnavailable = true
    AccessibilityNotification.Announcement(
      L10n.Report.mailUnavailable(TimetableTripReport.recipient)
    ).post()
  }
}
