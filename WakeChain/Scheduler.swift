import Foundation
import SwiftUI
import AlarmKit
import ActivityKit
import Observation

nonisolated struct WakeMetadata: AlarmMetadata {}

/// 负责把设置变成系统闹钟（AlarmKit）
@MainActor
@Observable
final class Scheduler {
    var scheduledCount = 0
    var authDenied = false
    var lastError: String?

    @ObservationIgnored private let manager = AlarmManager.shared
    @ObservationIgnored private var running = false
    @ObservationIgnored private var pending = false
    @ObservationIgnored private var testIDs: Set<UUID> = []

    /// 按当前设置重新排闹钟。连续调用会自动合并，不会排重复。
    func requestRearm() {
        if running { pending = true; return }
        running = true
        Task {
            repeat {
                pending = false
                await rearm()
            } while pending
            running = false
        }
    }

    /// 1 分钟后响一次测试闹钟
    func scheduleTest() {
        Task {
            guard await ensureAuthorized() else { return }
            let id = UUID()
            testIDs.insert(id)
            do {
                try await scheduleAlarm(id: id, at: Date().addingTimeInterval(60),
                                        title: "测试闹钟：能听到就说明没问题")
                lastError = nil
            } catch {
                lastError = "测试闹钟设置失败：\(error.localizedDescription)"
            }
        }
    }

    private func ensureAuthorized() async -> Bool {
        switch manager.authorizationState {
        case .authorized:
            authDenied = false
            return true
        case .notDetermined:
            let state = try? await manager.requestAuthorization()
            authDenied = (state != .authorized)
            return state == .authorized
        default:
            authDenied = true
            return false
        }
    }

    private func rearm() async {
        // 先清掉这个 App 之前排的所有闹钟（测试闹钟除外），包括正在响的那个
        let existing = (try? manager.alarms) ?? []
        for alarm in existing where !testIDs.contains(alarm.id) {
            try? manager.stop(id: alarm.id)   // 正在响的先停掉（没在响会报错，忽略）
            try? manager.cancel(id: alarm.id)
        }
        scheduledCount = 0

        let settings = WakeSettings.load()
        guard settings.isReady else { lastError = nil; return }
        guard await ensureAuthorized() else { return }

        let now = Date()
        var n = 0
        do {
            for chain in settings.upcomingChains(after: now) {
                let total = chain.times.count
                for (i, time) in chain.times.enumerated() where time > now.addingTimeInterval(5) {
                    try await scheduleAlarm(id: UUID(), at: time,
                                            title: "起床！去扫码才能停（\(i + 1)/\(total)）")
                    n += 1
                }
            }
            lastError = nil
        } catch {
            lastError = "有闹钟没排上：\(error.localizedDescription)"
        }
        scheduledCount = n
    }

    private func scheduleAlarm(id: UUID, at date: Date, title: String) async throws {
        let stopButton = AlarmButton(text: "停止", textColor: .white, systemImageName: "stop.circle")
        let alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title),
                                            stopButton: stopButton)
        let attributes = AlarmAttributes<WakeMetadata>(
            presentation: AlarmPresentation(alert: alert),
            metadata: WakeMetadata(),
            tintColor: .orange
        )
        let configuration = AlarmManager.AlarmConfiguration<WakeMetadata>(
            schedule: .fixed(date),
            attributes: attributes,
            sound: .default
        )
        _ = try await manager.schedule(id: id, configuration: configuration)
    }
}
