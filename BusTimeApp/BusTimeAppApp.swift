import BackgroundTasks
import SwiftUI

@main
struct BusTimeAppApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        AppTestSupport.resetPersistentStateIfNeeded()
        AppDiagnostics.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { BackgroundTimetableRefresh.schedule() }
        }
        .backgroundTask(.appRefresh(BackgroundTimetableRefresh.identifier)) {
            await BackgroundTimetableRefresh.run()
        }
    }
}

/// アプリを開かないあいだも時刻表を確認し、登録済みの通知を新しい時刻と運休日に合わせます。
///
/// 実行する時刻はiOSが決めます。Appのバックグラウンド更新がオフのときや、
/// アプリを強制終了したあとは、次に開くまで実行されません。
@MainActor
enum BackgroundTimetableRefresh {
    /// Info.plistの`BGTaskSchedulerPermittedIdentifiers`と同じ値にします。
    nonisolated static let identifier = "com.hara.BusTimeApp.timetable-refresh"

    /// 次の確認を予約します。合わせる通知がなければ、通信を増やさないよう予約を取り消します。
    static func schedule() {
        guard NotificationViewModel.shared.hasAlertsToMaintain else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date().addingTimeInterval(TimetableRepository.automaticRefreshInterval)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // シミュレータや、バックグラウンド更新がオフの端末では予約できません。
            AppLogger.timetable.info("Background refresh unavailable: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func run() async {
        schedule()
        guard let repository = TimetableRepository.shared else { return }
        await run(repository: repository, notifications: .shared)
    }

    static func run(
        repository: TimetableRepository, notifications: NotificationViewModel, now: Date = AppDate.now()
    ) async {
        guard notifications.hasAlertsToMaintain else { return }
        await withTaskCancellationHandler {
            // 停止する前に圏外だった記録が残っていても、確認を試します。
            await repository.setConnection(online: true)
            do {
                _ = try await repository.refreshWithOutcome(force: false)
                if await repository.info().didUpdate { SharedAppData.reloadWidgets() }
            } catch {
                AppLogger.timetable.error("Background refresh failed: \(String(describing: error), privacy: .private)")
            }
        } onCancel: {
            // 与えられた時間を使い切る前に、通信を止めて終わらせます。
            Task { await repository.cancelRefresh() }
        }
        // 変更がないときや通信に失敗したときも、保存済みの時刻表で続きの日付の通知を足します。
        await notifications.synchronize(with: await repository.currentSnapshots(), now: now)
    }
}
