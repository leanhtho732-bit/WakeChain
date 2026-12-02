import SwiftUI
import UIKit

enum ScanPurpose: Identifiable {
    case register, wake, test
    var id: Self { self }
    var prompt: String {
        switch self {
        case .register: "扫描要登记的码"
        case .wake: "扫码关闭闹钟"
        case .test: "试扫一下"
        }
    }
}

struct ContentView: View {
    @Environment(Scheduler.self) private var scheduler

    @AppStorage(Keys.hour) private var hour = 7
    @AppStorage(Keys.minute) private var minute = 30
    @AppStorage(Keys.interval) private var interval = 2
    @AppStorage(Keys.count) private var count = 15
    @AppStorage(Keys.weekdays) private var weekdaysRaw = "1234567"
    @AppStorage(Keys.enabled) private var enabled = false
    @AppStorage(Keys.code) private var code = ""
    @AppStorage(Keys.dismissedStart) private var dismissedStart = 0.0

    @State private var scan: ScanPurpose?
    @State private var pendingMessage: String?
    @State private var message: String?
    @State private var now = Date()

    private var settings: WakeSettings {
        WakeSettings(hour: hour, minute: minute, interval: interval, count: count,
                     weekdays: WakeSettings.parseWeekdays(weekdaysRaw), enabled: enabled,
                     code: code, dismissedStart: dismissedStart)
    }

    /// 任何设置一变，就重新排闹钟
    private var settingsKey: String {
        "\(hour)-\(minute)-\(interval)-\(count)-\(weekdaysRaw)-\(enabled)-\(code)-\(dismissedStart)"
    }

    var body: some View {
        NavigationStack {
            Group {
                if let chain = settings.activeChain(at: now) {
                    lockedView(chain)
                } else {
                    settingsForm
                }
            }
            .navigationTitle("起床链")
        }
        .sheet(item: $scan, onDismiss: {
            if let m = pendingMessage {
                message = m
                pendingMessage = nil
            }
        }) { purpose in
            ScannerSheet(prompt: purpose.prompt) { payload in
                handle(payload, for: purpose)
                scan = nil
            }
        }
        .alert("提示", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("好") { message = nil }
        } message: {
            Text(message ?? "")
        }
        .onChange(of: settingsKey) {
            scheduler.requestRearm()
        }
        .task {
            while !Task.isCancelled {
                now = Date()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    // MARK: - 锁定界面（起床前 1 小时到这一轮结束）

    private func lockedView(_ chain: Chain) -> some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "alarm.fill")
                .font(.system(size: 64))
                .foregroundStyle(.orange)
            Text("该起床了")
                .font(.largeTitle.bold())
            Text("\(timeString(chain.start)) 开始的这一轮还没结束。\n在床上关掉闹钟没用，去扫登记的那个码，才能全部停下。")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button {
                scan = .wake
            } label: {
                Label("去扫码", systemImage: "qrcode.viewfinder")
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity)
                    .padding()
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            Spacer()
        }
        .padding(32)
    }

    // MARK: - 设置界面

    private var settingsForm: some View {
        Form {
            Section {
                Toggle("开启起床链", isOn: $enabled)
                    .disabled(code.isEmpty)
                if code.isEmpty {
                    Text("先在下面登记一个解锁码，才能开启。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if enabled {
                    if let next = settings.upcomingChains(after: now).first {
                        Text("下一轮：\(dayString(next.start)) \(timeString(next.start)) 开始，最晚 \(timeString(next.end))")
                            .font(.footnote)
                    } else {
                        Text("没有选星期几，不会响。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                if scheduler.authDenied {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("没有闹钟权限，闹钟不会响。")
                            .foregroundStyle(.red)
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            Link("去设置里打开", destination: url)
                        }
                    }
                }
                if let err = scheduler.lastError {
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section("起床时间") {
                DatePicker("时间", selection: timeBinding, displayedComponents: .hourAndMinute)
                weekdayPicker
            }

            Section {
                Stepper("每隔 \(interval) 分钟响一次", value: $interval, in: 1...5)
                Stepper("一共响 \(count) 次", value: $count, in: 3...30)
            } header: {
                Text("闹钟链")
            } footer: {
                Text("一轮最长持续 \((count - 1) * interval) 分钟。在床上关掉任何一个都没用，下一个照样会响。")
            }

            Section {
                if code.isEmpty {
                    Button("登记解锁码") { scan = .register }
                } else {
                    LabeledContent("已登记", value: code.count > 24 ? String(code.prefix(24)) + "…" : code)
                    Button("试扫一下") { scan = .test }
                    Button("换一个码") { scan = .register }
                }
            } header: {
                Text("解锁码")
            } footer: {
                Text("把一个二维码或条形码放在离床远的地方（比如卫生间的牙膏、洗面奶），先在这里登记。早上只有扫到它，这一轮闹钟才会全部停下。")
            }

            Section {
                Button("1 分钟后响一次测试闹钟") {
                    scheduler.scheduleTest()
                    message = "已设好。锁上屏幕等 1 分钟，看看会不会响。"
                }
            } footer: {
                Text("刚开始用的时候，建议在系统“时钟”里留一个备用闹钟。")
            }
        }
    }

    private var weekdayPicker: some View {
        let order = [2, 3, 4, 5, 6, 7, 1]
        let names = ["一", "二", "三", "四", "五", "六", "日"]
        let selected = WakeSettings.parseWeekdays(weekdaysRaw)
        return HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                let day = order[i]
                let isOn = selected.contains(day)
                Button(names[i]) { toggleDay(day) }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(isOn ? Color.orange : Color.secondary.opacity(0.15), in: Circle())
                    .foregroundStyle(isOn ? Color.white : Color.primary)
            }
        }
    }

    // MARK: - 逻辑

    private func handle(_ payload: String, for purpose: ScanPurpose) {
        switch purpose {
        case .register:
            code = payload
            pendingMessage = "登记好了。以后早上扫这个码，就能关掉这一轮闹钟。"
        case .test:
            pendingMessage = (payload == code) ? "扫到了，就是登记的那个码 👍" : "扫到的不是登记的那个码。"
        case .wake:
            guard payload == code else {
                pendingMessage = "这不是登记的那个码，再找找。"
                return
            }
            if let chain = settings.activeChain(at: Date()) {
                // 记下这一轮已完成；设置变化会触发重新排闹钟，正在响的和剩下的都会被取消
                dismissedStart = chain.start.timeIntervalSince1970
                pendingMessage = "早上好！这一轮闹钟已经全部关掉了。"
            } else {
                pendingMessage = "现在没有需要关闭的闹钟。"
            }
            now = Date()
        }
    }

    private func toggleDay(_ day: Int) {
        var days = WakeSettings.parseWeekdays(weekdaysRaw)
        if days.contains(day) { days.remove(day) } else { days.insert(day) }
        weekdaysRaw = days.sorted().map(String.init).joined()
    }

    private var timeBinding: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
            },
            set: { newValue in
                let c = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                hour = c.hour ?? 7
                minute = c.minute ?? 30
            }
        )
    }

    private func timeString(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    private func dayString(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "今天" }
        if Calendar.current.isDateInTomorrow(date) { return "明天" }
        return date.formatted(.dateTime.month().day().weekday())
    }
}
