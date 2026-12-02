import Foundation

/// UserDefaults 里用到的键
enum Keys {
    static let hour = "hour"
    static let minute = "minute"
    static let interval = "interval"
    static let count = "count"
    static let weekdays = "weekdays"
    static let enabled = "enabled"
    static let code = "code"
    static let dismissedStart = "dismissedStart"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            hour: 7,
            minute: 30,
            interval: 2,
            count: 15,
            weekdays: "1234567",
            enabled: false,
            code: "",
            dismissedStart: 0.0,
        ])
    }
}

/// 一轮闹钟：从起床时间开始，每隔 interval 分钟响一次，一共 count 次
struct Chain {
    let start: Date
    let times: [Date]
    var end: Date { times.last ?? start }
}

struct WakeSettings {
    var hour: Int
    var minute: Int
    var interval: Int        // 分钟
    var count: Int
    var weekdays: Set<Int>   // Calendar 的 weekday：1=周日，2=周一 … 7=周六
    var enabled: Bool
    var code: String         // 登记的二维码/条形码内容
    var dismissedStart: Double // 已经扫码关掉的那一轮的开始时间

    static func load() -> WakeSettings {
        let d = UserDefaults.standard
        return WakeSettings(
            hour: d.integer(forKey: Keys.hour),
            minute: d.integer(forKey: Keys.minute),
            interval: d.integer(forKey: Keys.interval),
            count: d.integer(forKey: Keys.count),
            weekdays: parseWeekdays(d.string(forKey: Keys.weekdays) ?? ""),
            enabled: d.bool(forKey: Keys.enabled),
            code: d.string(forKey: Keys.code) ?? "",
            dismissedStart: d.double(forKey: Keys.dismissedStart)
        )
    }

    static func parseWeekdays(_ raw: String) -> Set<Int> {
        Set(raw.compactMap { Int(String($0)) }.filter { (1...7).contains($0) })
    }

    var isReady: Bool { enabled && !code.isEmpty && !weekdays.isEmpty }

    /// 还没结束、也没被扫码关掉的几轮闹钟，按时间排序
    func upcomingChains(after now: Date = Date(), limit: Int = 3) -> [Chain] {
        guard count > 0, interval > 0 else { return [] }
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        var result: [Chain] = []
        for offset in -1...14 {
            guard let day = cal.date(byAdding: .day, value: offset, to: today),
                  weekdays.contains(cal.component(.weekday, from: day)),
                  let start = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day)
            else { continue }
            if abs(start.timeIntervalSince1970 - dismissedStart) < 1 { continue }
            let times = (0..<count).map { start.addingTimeInterval(TimeInterval($0 * interval * 60)) }
            guard let last = times.last, last > now else { continue }
            result.append(Chain(start: start, times: times))
            if result.count >= limit { break }
        }
        return result
    }

    /// 从起床前 1 小时到这一轮结束，App 处于锁定状态：不能改设置，只能扫码
    func activeChain(at now: Date = Date()) -> Chain? {
        guard isReady else { return nil }
        return upcomingChains(after: now).first { now >= $0.start.addingTimeInterval(-3600) }
    }
}
