import SwiftUI
import AppKit
import UserNotifications
import OnTimeCore

// Native implementation of docs/design/design-wireframe.html. No web view, no UI-owned timer.
enum CountdownDesign {
    static let accent = Color(red: 0.03, green: 0.49, blue: 1)
    static let muted = Color.secondary
    static let line = Color.primary.opacity(0.07)
    // Explicit design colors in light mode; preserve native readable surfaces in dark mode.
    static let pageColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? .windowBackgroundColor
            : NSColor(srgbRed: 244.0 / 255, green: 245.0 / 255, blue: 248.0 / 255, alpha: 1)
    }
    static let field = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.06)
            : NSColor(srgbRed: 236.0 / 255, green: 239.0 / 255, blue: 244.0 / 255, alpha: 1)
    })
    static let page = Color(nsColor: pageColor)
    static let card = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .controlBackgroundColor : .white
    })
    static let quickWidth: CGFloat = 310
    static let windowMinWidth: CGFloat = 540
    static let windowWidth: CGFloat = windowMinWidth
}

enum SettingsPage: String, CaseIterable {
    case countdown, reminders, general
    var title: String {
        switch self {
        case .countdown: return "倒计时"
        case .reminders: return "提醒"
        case .general: return "通用"
        }
    }
    var symbol: String {
        switch self {
        case .countdown: return "timer"
        case .reminders: return "bell"
        case .general: return "gearshape"
        }
    }
}

/// Navigation only. Does not own countdown state.
final class SettingsNavigation: ObservableObject {
    @Published var page: SettingsPage = .countdown
}

struct CapsuleSurface: ViewModifier {
    let selected: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular.tint(selected ? CountdownDesign.accent.opacity(0.12) : .clear).interactive(), in: Capsule())
        } else {
            content.background(selected ? CountdownDesign.accent.opacity(0.10) : CountdownDesign.field, in: Capsule())
                .overlay(Capsule().strokeBorder(CountdownDesign.line, lineWidth: 0.5))
        }
    }
}

struct PillButtonStyle: ButtonStyle {
    var selected = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12))
            .foregroundStyle(selected ? CountdownDesign.accent : Color.primary)
            .padding(.horizontal, 13).padding(.vertical, 9)
            .contentShape(Capsule())
            .modifier(CapsuleSurface(selected: selected || configuration.isPressed))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

struct CountdownPrimaryStyle: ButtonStyle {
    var stopping = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 20).padding(.vertical, 11)
            .foregroundStyle(stopping ? Color(red: 0.65, green: 0.3, blue: 0.3) : .white)
            .background(stopping ? CountdownDesign.field : CountdownDesign.accent, in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.4)
            .contentShape(Capsule())
    }
}

struct CountdownStatusView: View {
    let state: CountdownState
    var capsule = false
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(state == .running ? Color(red: 0.13, green: 0.6, blue: 0.44) : Color.secondary).frame(width: 5, height: 5)
                .accessibilityHidden(true)
            Text(label).font(.system(size: 11)).foregroundStyle(state == .running ? Color(red: 0.13, green: 0.6, blue: 0.44) : Color.secondary)
        }
        .padding(.horizontal, capsule ? 11 : 0)
        .padding(.vertical, capsule ? 5 : 0)
        .background {
            if capsule {
                Capsule().fill(state == .running ? Color.green.opacity(0.08) : CountdownDesign.field)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
    private var label: String {
        switch state {
        case .idle: return "未开始"
        case .running: return "运行中"
        case .paused: return "已暂停"
        case .finished: return "已结束"
        }
    }
}

struct CountdownReadout: View {
    @ObservedObject var core: OnTimeCore
    var size: CGFloat = 43
    var daySize: CGFloat? = nil
    var tracking: CGFloat = -1.7
    // The core is the only source of remaining time, including the frozen idle snapshot.
    private var remaining: TimeRemaining { core.timeRemaining }
    var body: some View {
        Text(remaining.compactString.replacingOccurrences(of: "d ", with: "天 "))
            .font(.system(size: remaining.days > 0 ? (daySize ?? size * 0.75) : size, weight: .medium))
            .monospacedDigit().tracking(remaining.days > 0 ? -1.2 : tracking)
            .lineLimit(1).minimumScaleFactor(0.5)
            .accessibilityLabel("剩余 \(remaining.descriptiveString)")
            .accessibilityIdentifier("countdown-readout")
    }
}

struct CountdownActionButton: View {
    @ObservedObject var core: OnTimeCore
    let now: Date
    var fullWidth = false
    var body: some View {
        Button {
            if core.state == .running { core.stop() } else { core.start() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: core.state == .running ? "stop.fill" : "play.fill").font(.system(size: 11))
                Text(core.state == .running ? "停止倒计时" : "开始倒计时")
            }
            .frame(maxWidth: fullWidth ? .infinity : nil)
        }
        .buttonStyle(CountdownPrimaryStyle(stopping: core.state == .running))
        .accessibilityIdentifier("countdown-toggle")
        .disabled(core.state != .running && !core.repeatsDaily && core.targetDate <= now)
    }
}

struct DailyRepeatToggle: View {
    @ObservedObject var core: OnTimeCore
    var body: some View {
        Toggle("每天重复", isOn: Binding(get: { core.repeatsDaily }, set: { core.setRepeatsDaily($0) }))
            .labelsHidden().toggleStyle(.switch).controlSize(.small)
            .accessibilityIdentifier("daily-repeat-toggle")
            .help("开启后按每天固定时间自动续跑；停止倒计时会停止后续重复，关闭重复只影响下一天")
    }
}

struct SettingsView: View {
    @ObservedObject var core: OnTimeCore
    let onOpenSettings: (SettingsPage) -> Void

    var body: some View {
        // Refresh only past-deadline validation; digits always use the core's frozen/running value.
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("OnTime").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    CountdownStatusView(state: core.state)
                }
                CountdownReadout(core: core).padding(.top, 17)
                Text(core.state == .running ? "距离截止时间" : "选定截止时间，随时开始。")
                    .font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 6)
                Divider().padding(.top, 20).padding(.bottom, 15)
                Text(core.repeatsDaily ? "每天截止时间" : "截止时间")
                    .font(.system(size: 11)).foregroundStyle(.secondary).padding(.bottom, 8)
                DeadlinePicker(selection: deadline, compact: true, repeatsDaily: core.repeatsDaily,
                               dailySchedule: core.dailySchedule, onDailyTimeChange: { core.setDailyTime(hour: $0, minute: $1) })
                HStack {
                    Text("每天重复").font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    DailyRepeatToggle(core: core)
                }.padding(.top, 12)
                if let schedule = core.dailySchedule {
                    Text("每天 \(schedule.timeDescription)，开始一次后自动续跑")
                        .font(.system(size: 10)).foregroundStyle(.secondary).padding(.top, 6)
                }
                HStack {
                    Text(core.progressNotificationsEnabled ? core.frequency.summary : "定期提醒已关闭")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    Button("调整") { onOpenSettings(.reminders) }
                        .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("quick-reminders")
                }.padding(.top, 12)
                if !core.repeatsDaily && core.targetDate <= context.date && core.state != .finished {
                    Text("截止时间已过去，请重新选择。")
                        .font(.system(size: 11)).foregroundStyle(.orange).padding(.top, 8)
                }
                if let error = core.persistenceError {
                    Text(error).font(.system(size: 11)).foregroundStyle(.red).padding(.top, 8)
                }
                CountdownActionButton(core: core, now: context.date, fullWidth: true).padding(.top, 19)
                HStack {
                    Spacer()
                    Button { onOpenSettings(.countdown) } label: {
                        Label("详细设置…", systemImage: "gearshape").font(.system(size: 11))
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    Spacer()
                }.padding(.top, 14)
            }
            .padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 18)
        }
        .frame(width: CountdownDesign.quickWidth)
        .fixedSize(horizontal: false, vertical: true)
        .tint(CountdownDesign.accent)
    }

    private var deadline: Binding<Date> {
        Binding(get: { core.targetDate }, set: { core.setTarget(date: $0) })
    }
}

/// The same tabs can live in the native titlebar or a standalone component preview.
struct SettingsTabs: View {
    @ObservedObject var navigation: SettingsNavigation
    var body: some View {
        HStack(spacing: 2) {
            ForEach(SettingsPage.allCases, id: \.self) { page in
                Button { navigation.page = page } label: {
                    Label(page.title, systemImage: page.symbol)
                        .font(.system(size: 12))
                        .foregroundStyle(navigation.page == page ? Color.primary : .secondary)
                        .padding(.horizontal, 20).padding(.vertical, 8)
                        .background {
                            if navigation.page == page {
                                Capsule().fill(CountdownDesign.card).shadow(color: .black.opacity(0.04), radius: 3, y: 1)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(navigation.page == page ? .isSelected : [])
                .accessibilityIdentifier("settings-tab-\(page.rawValue)")
            }
        }
        .padding(3).background(CountdownDesign.field, in: Capsule())
        .fixedSize()
        .tint(CountdownDesign.accent)
    }
}

struct DetailedSettingsView: View {
    @ObservedObject var core: OnTimeCore
    @ObservedObject var navigation: SettingsNavigation
    @ObservedObject var loginItem: LoginItemController
    var showsHeader = true

    var body: some View {
        VStack(spacing: 0) {
            if showsHeader {
                SettingsTabs(navigation: navigation)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20).padding(.bottom, 18)
                    .background(CountdownDesign.page)
                Divider()
            }
            ScrollView {
                Group {
                    switch navigation.page {
                    case .countdown: CountdownSettingsPane(core: core)
                    case .reminders: ReminderSettingsPane(core: core)
                    case .general: GeneralSettingsPane(loginItem: loginItem)
                    }
                }
                .padding(.horizontal, 28).padding(.top, 26).padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollContentBackground(.hidden)
        }
        .frame(minWidth: CountdownDesign.windowMinWidth, minHeight: 460)
        .background(CountdownDesign.page.ignoresSafeArea())
        .tint(CountdownDesign.accent)
    }
}

struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 17)
            .background(CountdownDesign.card, in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(CountdownDesign.line, lineWidth: 0.8))
    }
}

struct SettingRow<Control: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let control: Control
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let subtitle {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control
        }.frame(minHeight: 65)
    }
}

struct SharedCoreNote: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "info.circle").font(.system(size: 15)).foregroundStyle(.secondary)
            Text("倒计时自动保存在本机，重启后按原截止时间继续。关闭面板不停止，修改时间两边同步。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(CountdownDesign.field, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Read-only centered summary; starting/stopping remains the primary action below the settings.
struct CountdownHero: View {
    @ObservedObject var core: OnTimeCore
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Text("当前倒计时")
                    .font(.system(size: 11, weight: .medium)).tracking(0.4)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("countdown-hero-title")
                CountdownStatusView(state: core.state, capsule: true)
                    .accessibilityIdentifier("countdown-hero-status")
            }
            .fixedSize()
            CountdownReadout(core: core, size: 50, daySize: 36, tracking: -2)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 8).padding(.bottom, 30)
    }
}

private struct CountdownSettingsPane: View {
    @ObservedObject var core: OnTimeCore
    var body: some View {
        // Refresh only past-deadline validation; digits always use the core's frozen/running value.
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 0) {
                CountdownHero(core: core)
                SettingsCard {
                    SettingRow(title: core.repeatsDaily ? "每天截止时间" : "截止时间",
                               subtitle: core.repeatsDaily ? "按本地时间每天重复，日期自动安排" : "选择具体日期和时间") {
                        DeadlinePicker(selection: Binding(get: { core.targetDate }, set: { core.setTarget(date: $0) }),
                                       repeatsDaily: core.repeatsDaily, dailySchedule: core.dailySchedule,
                                       onDailyTimeChange: { core.setDailyTime(hour: $0, minute: $1) })
                    }
                    Divider()
                    SettingRow(title: "每天重复", subtitle: core.dailySchedule.map {
                        "每天 \($0.timeDescription)，到点后自动继续下一天"
                    } ?? "开始一次后自动续跑，不用每天重新点击") {
                        DailyRepeatToggle(core: core)
                    }
                    Divider()
                    SettingRow(title: "剩余时间提醒", subtitle: core.progressNotificationsEnabled ? core.frequency.summary : "定期提醒已关闭") {
                        Toggle("剩余时间提醒", isOn: $core.progressNotificationsEnabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                }
                Text("\(core.repeatsDaily ? "下次截止于" : "截止于") \(DeadlineDateEditing.fullDescription(core.targetDate))")
                    .font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 10).padding(.leading, 4)
                if !core.repeatsDaily && core.targetDate <= context.date && core.state != .finished {
                    Text("目标时间已过去，选择未来时间后再开始。")
                        .font(.system(size: 11)).foregroundStyle(.orange).padding(.top, 8)
                }
                HStack {
                    Text("本地时区 · \(TimeZone.autoupdatingCurrent.identifier)")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    CountdownActionButton(core: core, now: context.date)
                }.padding(.top, 26)
                if let error = core.persistenceError {
                    Text(error).font(.system(size: 11)).foregroundStyle(.red).padding(.top, 10)
                }
                SharedCoreNote().padding(.top, 26)
            }
        }
    }
}

private struct ReminderSettingsPane: View {
    @ObservedObject var core: OnTimeCore
    private var canSend: Bool {
        core.notificationAuthorization == .authorized || core.notificationAuthorization == .provisional
    }
    private var permissionTitle: String {
        switch core.notificationAuthorization {
        case .notDetermined: return "尚未授权通知"
        case .denied: return "通知权限已关闭"
        case .authorized: return "已允许通知"
        case .provisional: return "已允许静默通知"
        @unknown default: return "请检查通知权限"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("通知与提醒").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).padding(.bottom, 14)
            SettingsCard {
                SettingRow(title: "定期提醒", subtitle: "告诉你还剩多少时间") {
                    Toggle("定期提醒", isOn: $core.progressNotificationsEnabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                Divider()
                SettingRow(title: "提醒频率") {
                    HStack(spacing: 8) {
                        if core.frequency == .smart { SmartFrequencyInfo() }
                        NativeFrequencyPicker(selection: $core.frequency, enabled: core.progressNotificationsEnabled)
                            .frame(width: 136, height: 31)
                    }
                }
                Divider()
                SettingRow(title: "到点通知") {
                    Toggle("到点通知", isOn: $core.completionNotificationEnabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                Divider()
                SettingRow(title: "提醒声音") {
                    Toggle("提醒声音", isOn: $core.notificationSoundEnabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }
            Text("设置立即生效。横幅与声音受 macOS 通知权限和专注模式控制。")
                .font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 14)
            HStack {
                Text(permissionTitle).font(.system(size: 10)).foregroundStyle(.secondary)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(CountdownDesign.field, in: Capsule())
                if core.notificationAuthorization == .notDetermined {
                    Button("允许通知") { core.requestNotificationPermission() }.buttonStyle(.plain).font(.system(size: 11))
                }
                Spacer()
                Button("测试提醒") { core.sendTestNotification() }
                    .buttonStyle(PillButtonStyle()).disabled(!canSend)
                    .help("发送一条真实系统通知，不会启动或修改当前倒计时")
            }.padding(.top, 26)
            if core.notificationAuthorization == .denied {
                Text("请在「系统设置 → 通知 → OnTime」中允许通知。")
                    .font(.system(size: 11)).foregroundStyle(.orange).padding(.top, 10)
            }
            if let error = core.notificationError {
                Text(error).font(.system(size: 11)).foregroundStyle(.red).padding(.top, 10)
            }
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "info.circle").font(.system(size: 15)).foregroundStyle(.secondary)
                Text("测试提醒使用当前声音设置，不影响倒计时。提醒偏好会自动保存在本机。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(CountdownDesign.field, in: RoundedRectangle(cornerRadius: 12)).padding(.top, 26)
        }
        .onAppear { core.refreshNotificationAuthorization() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            core.refreshNotificationAuthorization()
        }
    }
}

private struct GeneralSettingsPane: View {
    @ObservedObject var loginItem: LoginItemController
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("启动与运行").font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary).padding(.bottom, 14)
            SettingsCard {
                SettingRow(title: "登录时启动 OnTime", subtitle: "登录 Mac 后自动显示在菜单栏") {
                    Toggle("登录时启动 OnTime", isOn: Binding(
                        get: { loginItem.isRegistered }, set: { loginItem.setEnabled($0) }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .disabled(!loginItem.canToggle)
                        .accessibilityIdentifier("launch-at-login-toggle")
                        .help("由 macOS 登录项管理，不会启动新的倒计时或取消当前任务")
                }
            }
            HStack(spacing: 8) {
                Image(systemName: loginItem.status == .requiresApproval ? "exclamationmark.circle" : "info.circle")
                    .accessibilityHidden(true)
                Text(loginItem.statusDescription)
                    .accessibilityIdentifier("launch-at-login-status")
                Spacer(minLength: 8)
            }
            .font(.system(size: 11))
            .foregroundStyle(loginItem.status == .requiresApproval ? Color.orange : Color.secondary)
            .padding(.top, 12).padding(.leading, 4)
            if !loginItem.isInstalledApp {
                Text("请先运行 just release 安装到 /Applications，再从安装版设置登录启动，避免登录时启动临时构建副本。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
                    .accessibilityIdentifier("launch-at-login-install-note")
            }
            if let error = loginItem.errorMessage {
                Text(error).font(.system(size: 11)).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
                    .accessibilityIdentifier("launch-at-login-error")
            }
            Button(loginItem.status == .requiresApproval ? "前往系统设置允许…" : "管理系统登录项…") {
                loginItem.openSystemSettings()
            }
            .buttonStyle(PillButtonStyle()).padding(.top, 20)
            .accessibilityIdentifier("launch-at-login-system-settings")
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "info.circle").font(.system(size: 15)).foregroundStyle(.secondary)
                Text("这是登录用户后启动，不是在登录前运行。启动后自动恢复已保存的运行中倒计时；关闭此开关只影响下次登录，不会停止当前任务。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(CountdownDesign.field, in: RoundedRectangle(cornerRadius: 12)).padding(.top, 26)
        }
        .onAppear { loginItem.refreshStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refreshStatus()
        }
    }
}

/// A real macOS pop-up button: SwiftUI's borderless Menu discards our capsule label on macOS.
struct NativeFrequencyPicker: NSViewRepresentable {
    @Binding var selection: NotificationFrequency
    let enabled: Bool

    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }
    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.bezelStyle = .rounded
        button.controlSize = .regular
        button.font = .systemFont(ofSize: 12)
        button.isBordered = true
        button.target = context.coordinator
        button.action = #selector(Coordinator.select(_:))
        button.addItems(withTitles: NotificationFrequency.allCases.map(\.displayName))
        button.setAccessibilityIdentifier("frequency-menu")
        button.setAccessibilityLabel("提醒频率")
        button.cell?.setAccessibilityIdentifier("frequency-menu")
        button.cell?.setAccessibilityLabel("提醒频率")
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return button
    }
    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.selection = $selection
        button.selectItem(at: NotificationFrequency.allCases.firstIndex(of: selection)!)
        button.isEnabled = enabled
    }
    final class Coordinator: NSObject {
        var selection: Binding<NotificationFrequency>
        init(selection: Binding<NotificationFrequency>) { self.selection = selection }
        @objc func select(_ sender: NSPopUpButton) {
            guard NotificationFrequency.allCases.indices.contains(sender.indexOfSelectedItem) else { return }
            selection.wrappedValue = NotificationFrequency.allCases[sender.indexOfSelectedItem]
        }
    }
}

struct SmartFrequencyExplanation: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("临近截止，用颜色提醒").font(.system(size: 13, weight: .medium))
                Text("远期定期通知，最后 10 分钟只改变菜单栏文字颜色。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Divider()
            ForEach(Array(NotificationFrequency.smartRules.enumerated()), id: \.offset) { _, rule in
                HStack {
                    Text(rule.range)
                    Spacer()
                    Text(rule.frequency).foregroundStyle(rule.urgency == .normal
                        ? CountdownDesign.accent : Color(nsColor: MenuBarAppearance.textColor(for: rule.urgency)))
                }.font(.system(size: 11))
            }
            Divider()
            Text("颜色预警仅在运行中显示，不受提醒频率和通知开关影响。到点通知由独立开关控制。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }.padding(18).frame(width: 294)
    }
}

struct SmartFrequencyInfo: View {
    // Explicit DynamicProperty storage avoids the SDK's macro-based @State.
    private var presented = State<Bool>(initialValue: false)
    private var pinned = State<Bool>(initialValue: false)
    private var hovered = State<Bool>(initialValue: false)
    private var contentHovered = State<Bool>(initialValue: false)
    private var pendingClose = State<DispatchWorkItem?>(initialValue: nil)
    @FocusState private var focused: Bool

    init() {}

    var body: some View {
        Button {
            pinned.wrappedValue.toggle()
            presented.wrappedValue = pinned.wrappedValue
        } label: {
            Image(systemName: "info.circle").font(.system(size: 16))
                .foregroundStyle(presented.wrappedValue ? CountdownDesign.accent : Color.secondary)
                .frame(width: 24, height: 24).contentShape(Circle())
        }
        .buttonStyle(.plain).focused($focused)
        .accessibilityLabel("了解智能自适应提醒")
        .accessibilityIdentifier("smart-frequency-info")
        .help(NotificationFrequency.smartRules.map { "\($0.range)：\($0.frequency)" }.joined(separator: "；"))
        .onHover { inside in
            hovered.wrappedValue = inside
            if inside { show() } else { closeIfUnpinned() }
        }
        .onChange(of: focused) { value in
            if value { show() } else { closeIfUnpinned() }
        }
        .popover(isPresented: presented.projectedValue, arrowEdge: .bottom) {
            SmartFrequencyExplanation()
                .onHover { inside in
                    contentHovered.wrappedValue = inside
                    if inside { pendingClose.wrappedValue?.cancel() } else { closeIfUnpinned() }
                }
                .onExitCommand { pinned.wrappedValue = false; presented.wrappedValue = false }
        }
        .onChange(of: presented.wrappedValue) { value in
            if !value { pinned.wrappedValue = false; contentHovered.wrappedValue = false }
        }
        .onDisappear { pendingClose.wrappedValue?.cancel(); presented.wrappedValue = false }
    }

    private func show() {
        pendingClose.wrappedValue?.cancel()
        presented.wrappedValue = true
    }
    private func closeIfUnpinned() {
        pendingClose.wrappedValue?.cancel()
        let task = DispatchWorkItem {
            if !pinned.wrappedValue && !focused && !hovered.wrappedValue && !contentHovered.wrappedValue {
                presented.wrappedValue = false
            }
        }
        pendingClose.wrappedValue = task
        // A short bridge allows the pointer to cross from the i button into its popover.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: task)
    }
}

// MARK: - Deadline capsules and future calendar

struct DeadlinePicker: View {
    @Binding var selection: Date
    var compact = false
    var repeatsDaily = false
    var dailySchedule: DailyCountdownSchedule? = nil
    var onDailyTimeChange: ((Int, Int) -> Void)? = nil
    private var datePresented = State<Bool>(initialValue: false)
    private var timePresented = State<Bool>(initialValue: false)

    init(selection: Binding<Date>, compact: Bool = false, repeatsDaily: Bool = false,
         dailySchedule: DailyCountdownSchedule? = nil,
         onDailyTimeChange: ((Int, Int) -> Void)? = nil) {
        self._selection = selection
        self.compact = compact
        self.repeatsDaily = repeatsDaily
        self.dailySchedule = dailySchedule
        self.onDailyTimeChange = onDailyTimeChange
    }

    var body: some View {
        HStack(spacing: 8) {
            if repeatsDaily {
                Text("每天").font(.system(size: 12)).foregroundStyle(.secondary)
                    .frame(maxWidth: compact ? .infinity : nil, alignment: .leading)
            } else {
            Button {
                timePresented.wrappedValue = false
                datePresented.wrappedValue.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar").font(.system(size: 13)).foregroundStyle(.secondary)
                    Text(DeadlineDateEditing.shortDescription(selection)).lineLimit(1)
                }
                .frame(maxWidth: compact ? .infinity : nil)
            }
            .buttonStyle(PillButtonStyle(selected: datePresented.wrappedValue))
            .accessibilityLabel("选择截止日期，\(DeadlineDateEditing.shortDescription(selection))")
            .accessibilityIdentifier("deadline-date")
            .popover(isPresented: datePresented.projectedValue, arrowEdge: .bottom) {
                FutureCalendarView(selection: $selection) { datePresented.wrappedValue = false }
            }
            }
            Button {
                datePresented.wrappedValue = false
                timePresented.wrappedValue.toggle()
            } label: {
                HStack(spacing: 6) {
                    if !compact { Image(systemName: "clock").font(.system(size: 13)).foregroundStyle(.secondary) }
                    Text(dailySchedule?.timeDescription ?? DeadlineDateEditing.timeDescription(selection)).monospacedDigit()
                }.frame(minWidth: compact ? 39 : nil)
            }
            .buttonStyle(PillButtonStyle(selected: timePresented.wrappedValue))
            .accessibilityLabel("选择截止时间，\(DeadlineDateEditing.timeDescription(selection))")
            .accessibilityIdentifier("deadline-time")
            .popover(isPresented: timePresented.projectedValue, arrowEdge: .bottom) {
                DeadlineTimePopover(selection: $selection, onDismiss: { timePresented.wrappedValue = false },
                                    dailySchedule: dailySchedule, onDailyTimeChange: onDailyTimeChange)
            }
        }
        .fixedSize(horizontal: !compact, vertical: true)
        .onChange(of: repeatsDaily) { _ in datePresented.wrappedValue = false; timePresented.wrappedValue = false }
    }
}

struct FutureCalendarView: View {
    @Binding var selection: Date
    let onDismiss: () -> Void
    private var month = State<Date>(initialValue: Date())
    private var error = State<String?>(initialValue: nil)
    private var calendar: Calendar { DeadlineDateEditing.calendar }
    private var displayedMonth: Date { DeadlineDateEditing.monthStart(month.wrappedValue) }
    private var canGoBack: Bool { displayedMonth > DeadlineDateEditing.monthStart(Date()) }
    private var cells: [Date?] { DeadlineDateEditing.monthCells(displayedMonth) }

    init(selection: Binding<Date>, onDismiss: @escaping () -> Void) {
        self._selection = selection
        self.onDismiss = onDismiss
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Menu {
                    ForEach(0..<16, id: \.self) { offset in
                        let year = calendar.component(.year, from: Date()) + offset
                        Menu("\(String(year))年") {
                            ForEach(1...12, id: \.self) { value in
                                Button("\(value)月") { selectMonth(year: year, month: value) }
                                    .disabled(year == calendar.component(.year, from: Date()) && value < calendar.component(.month, from: Date()))
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("\(String(calendar.component(.year, from: displayedMonth)))年\(calendar.component(.month, from: displayedMonth))月")
                            .font(.system(size: 17, weight: .semibold))
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(CountdownDesign.accent)
                    }
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Spacer()
                HStack(spacing: 10) {
                    Button { moveMonth(-1) } label: { Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).frame(width: 24, height: 28) }
                        .disabled(!canGoBack).accessibilityLabel("上一个月")
                    Button { moveMonth(1) } label: { Image(systemName: "chevron.right").font(.system(size: 17, weight: .semibold)).frame(width: 24, height: 28) }
                        .accessibilityLabel("下一个月")
                }.buttonStyle(.plain)
            }.padding(.bottom, 16)
            HStack(spacing: 2) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { day in
                    Text(day).font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }.padding(.bottom, 7)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                ForEach(cells.indices, id: \.self) { index in
                    if let day = cells[index] {
                        dayButton(day)
                    } else {
                        Color.clear.frame(height: 36).accessibilityHidden(true)
                    }
                }
            }
            Divider().padding(.top, 13).padding(.bottom, 12)
            HStack(spacing: 4) {
                ForEach([0, 1, 7], id: \.self) { offset in
                    Button(offset == 0 ? "今天" : offset == 1 ? "明天" : "一周后") {
                        if let date = calendar.date(byAdding: .day, value: offset, to: Date()) { choose(date) }
                    }.font(.system(size: 11)).padding(.horizontal, 5).padding(.vertical, 4)
                }
                Spacer(minLength: 4)
                Button("完成", action: onDismiss).font(.system(size: 12, weight: .medium)).foregroundStyle(CountdownDesign.accent)
            }.buttonStyle(.plain)
            if let error = error.wrappedValue {
                Text(error).font(.system(size: 10)).foregroundStyle(.orange).padding(.top, 10)
            } else {
                Text("灰色为过去日期；选择日期后自动收起。")
                    .font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
            }
        }
        .padding(.horizontal, 19).padding(.top, 21).padding(.bottom, 15)
        .frame(width: 304)
        .onAppear { month.wrappedValue = selection }
        .onExitCommand(perform: onDismiss)
    }

    private func dayButton(_ day: Date) -> some View {
        let past = calendar.startOfDay(for: day) < calendar.startOfDay(for: Date())
        let selected = calendar.isDate(day, inSameDayAs: selection)
        let today = calendar.isDateInToday(day)
        return Button { choose(day) } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(.system(size: 16, weight: selected ? .semibold : .regular))
                .foregroundStyle(past ? Color.secondary.opacity(0.35) : selected || today ? CountdownDesign.accent : Color.primary)
                .frame(width: 36, height: 36)
                .background(selected ? CountdownDesign.accent.opacity(0.14) : .clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain).disabled(past)
        .accessibilityLabel(DeadlineDateEditing.dayDescription(day))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func moveMonth(_ direction: Int) {
        if let value = calendar.date(byAdding: .month, value: direction, to: displayedMonth) { month.wrappedValue = value }
    }
    private func selectMonth(year: Int, month value: Int) {
        if let date = calendar.date(from: DateComponents(year: year, month: value, day: 1)) { month.wrappedValue = date }
    }
    private func choose(_ day: Date) {
        guard let value = DeadlineDateEditing.futureDeadline(on: day, preserving: selection) else {
            error.wrappedValue = "这个日期没有可用的未来时间，请选择其他日期。"
            return
        }
        selection = value
        onDismiss()
    }
}

struct DeadlineTimePopover: View {
    @Binding var selection: Date
    let onDismiss: () -> Void
    var dailySchedule: DailyCountdownSchedule? = nil
    var onDailyTimeChange: ((Int, Int) -> Void)? = nil
    private var hour = State<String>(initialValue: "")
    private var minute = State<String>(initialValue: "")
    private var error = State<String?>(initialValue: nil)
    @FocusState private var focusedField: TimeField?
    private enum TimeField { case hour, minute }

    init(selection: Binding<Date>, onDismiss: @escaping () -> Void,
         dailySchedule: DailyCountdownSchedule? = nil,
         onDailyTimeChange: ((Int, Int) -> Void)? = nil) {
        self._selection = selection
        self.onDismiss = onDismiss
        self.dailySchedule = dailySchedule
        self.onDailyTimeChange = onDailyTimeChange
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("截止时间").font(.system(size: 13, weight: .medium))
                Spacer()
                Text("24 小时制").font(.system(size: 10)).foregroundStyle(.secondary)
            }.padding(.bottom, 16)
            HStack(spacing: 10) {
                timeField("小时", value: hour.projectedValue).focused($focusedField, equals: .hour)
                Text(":").font(.system(size: 27)).foregroundStyle(.secondary)
                timeField("分钟", value: minute.projectedValue).focused($focusedField, equals: .minute)
            }
            HStack(spacing: 65) {
                Text("小时"); Text("分钟")
            }.font(.system(size: 10)).foregroundStyle(.secondary).padding(.top, 7)
            HStack(spacing: 6) {
                ForEach([9, 12, 18], id: \.self) { value in
                    Button("\(String(format: "%02d", value)):00") {
                        hour.wrappedValue = String(format: "%02d", value)
                        minute.wrappedValue = "00"
                        _ = commit()
                    }
                    .font(.system(size: 11)).padding(.horizontal, 9).padding(.vertical, 5)
                    .background(CountdownDesign.field, in: Capsule())
                }
            }.buttonStyle(.plain).padding(.top, 17)
            if let error = error.wrappedValue {
                Text(error).font(.system(size: 11)).foregroundStyle(.orange).padding(.top, 12)
            }
            Divider().padding(.top, 17).padding(.bottom, 12)
            HStack {
                Spacer()
                Button("完成", action: apply).font(.system(size: 12, weight: .medium)).foregroundStyle(CountdownDesign.accent).buttonStyle(.plain)
                    .accessibilityIdentifier("deadline-time-done")
            }
        }
        .padding(20).frame(width: 252)
        .onAppear {
            hour.wrappedValue = String(format: "%02d", dailySchedule?.hour ?? DeadlineDateEditing.calendar.component(.hour, from: selection))
            minute.wrappedValue = String(format: "%02d", dailySchedule?.minute ?? DeadlineDateEditing.calendar.component(.minute, from: selection))
        }
        .onChange(of: focusedField) { _ in
            // Like the design draft, leaving a field commits valid input without closing the panel.
            _ = commit()
        }
        .onExitCommand(perform: onDismiss)
    }

    private func timeField(_ label: String, value: Binding<String>) -> some View {
        TextField(label, text: value)
            .textFieldStyle(.plain).multilineTextAlignment(.center)
            .font(.system(size: 30, weight: .medium)).monospacedDigit()
            .frame(width: 70, height: 58)
            .background(CountdownDesign.field, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(CountdownDesign.line, lineWidth: 0.8))
            .accessibilityLabel(label)
            .accessibilityIdentifier(label == "小时" ? "deadline-time-hour" : "deadline-time-minute")
            .onSubmit(apply)
    }
    private func apply() {
        if commit() { onDismiss() }
    }
    @discardableResult private func commit() -> Bool {
        guard let h = Int(hour.wrappedValue), let m = Int(minute.wrappedValue), (0...23).contains(h), (0...59).contains(m) else {
            error.wrappedValue = "请输入 00–23 小时、00–59 分钟。"; return false
        }
        if dailySchedule != nil, let onDailyTimeChange {
            onDailyTimeChange(h, m)
            hour.wrappedValue = String(format: "%02d", h)
            minute.wrappedValue = String(format: "%02d", m)
            error.wrappedValue = nil
            return true
        }
        let now = Date()
        guard let value = DeadlineDateEditing.settingTime(hour: h, minute: m, on: selection, after: now) else {
            error.wrappedValue = DeadlineDateEditing.settingTime(hour: h, minute: m, on: selection) == nil
                ? "该时区在这个日期不存在此时间，请重新选择。"
                : "截止时间已过去，请选择未来时间。"
            return false
        }
        if selection != value { selection = value }
        hour.wrappedValue = String(format: "%02d", h)
        minute.wrappedValue = String(format: "%02d", m)
        error.wrappedValue = nil
        return true
    }
}

/// All editing uses Gregorian local-calendar components, never 86400-second day offsets.
enum DeadlineDateEditing {
    static var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = .autoupdatingCurrent
        value.locale = Locale(identifier: "zh_CN")
        value.firstWeekday = 2
        return value
    }
    static func monthStart(_ date: Date, calendar: Calendar = calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)!.start
    }
    static func monthCells(_ date: Date, calendar: Calendar = calendar) -> [Date?] {
        let start = monthStart(date, calendar: calendar)
        let offset = (calendar.component(.weekday, from: start) - 2 + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: date)!.count
        let slots = ((offset + count + 6) / 7) * 7
        return (0..<slots).map { index in
            let day = index - offset
            guard day >= 0 && day < count else { return nil }
            return calendar.date(byAdding: .day, value: day, to: start)
        }
    }
    static func settingTime(hour: Int, minute: Int, on day: Date, after earliest: Date? = nil, calendar: Calendar = calendar) -> Date? {
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        // Enumerate both occurrences during fall-back; do not reject a future second occurrence.
        let candidates = [Calendar.RepeatedTimePolicy.first, .last].compactMap { policy -> Date? in
            guard let value = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day,
                                            matchingPolicy: .strict, repeatedTimePolicy: policy, direction: .forward),
                  calendar.isDate(value, inSameDayAs: day),
                  calendar.component(.hour, from: value) == hour,
                  calendar.component(.minute, from: value) == minute,
                  earliest.map({ value > $0 }) ?? true else { return nil }
            return value
        }
        let offset = calendar.timeZone.secondsFromGMT(for: day)
        // Editing an ambiguous time preserves the existing UTC offset when possible.
        return candidates.first { calendar.timeZone.secondsFromGMT(for: $0) == offset } ?? candidates.first
    }
    static func futureDeadline(on day: Date, preserving original: Date, now: Date = Date(), calendar: Calendar = calendar) -> Date? {
        guard calendar.startOfDay(for: day) >= calendar.startOfDay(for: now) else { return nil }
        if calendar.isDate(day, inSameDayAs: original), original > now { return original }
        let h = calendar.component(.hour, from: original), m = calendar.component(.minute, from: original)
        if let value = settingTime(hour: h, minute: m, on: day, after: now, calendar: calendar), value > now { return value }
        // Selecting today at a past time advances to the next available minute, without changing the day.
        if calendar.isDate(day, inSameDayAs: now),
           let next = calendar.nextDate(after: now, matching: DateComponents(second: 0), matchingPolicy: .nextTime),
           calendar.isDate(next, inSameDayAs: day) { return next }
        return nil
    }
    static func replacingDay(in original: Date, with day: Date, calendar: Calendar = calendar) -> Date {
        settingTime(hour: calendar.component(.hour, from: original), minute: calendar.component(.minute, from: original), on: day, calendar: calendar) ?? original
    }
    static func replacingTime(in original: Date, with time: Date, calendar: Calendar = calendar) -> Date {
        settingTime(hour: calendar.component(.hour, from: time), minute: calendar.component(.minute, from: time), on: original, calendar: calendar) ?? original
    }
    static func shortDescription(_ date: Date) -> String {
        let parts = calendar.dateComponents([.month, .day, .weekday, .year], from: date)
        let weekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let year = parts.year == calendar.component(.year, from: Date()) ? "" : "\(String(parts.year!))年"
        return "\(year)\(parts.month!)月\(parts.day!)日 \(weekdays[parts.weekday! - 1])"
    }
    static func timeDescription(_ date: Date) -> String {
        String(format: "%02d:%02d", calendar.component(.hour, from: date), calendar.component(.minute, from: date))
    }
    static func dayDescription(_ date: Date) -> String {
        let p = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        let weekdays = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"]
        return "\(String(p.year!))年\(p.month!)月\(p.day!)日 \(weekdays[p.weekday! - 1])"
    }
    static func fullDescription(_ date: Date) -> String { "\(dayDescription(date)) \(timeDescription(date))" }
}
