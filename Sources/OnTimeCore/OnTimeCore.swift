//
//  OnTimeCore.swift
//  OnTime
//
//  The single source of truth. All UI components observe this.
//

import Foundation
import Combine
import UserNotifications

public enum CountdownState: String, Codable, Equatable {
    case idle
    case running
    case paused
    case finished
}

public struct TimeRemaining: Equatable {
    public let totalSeconds: TimeInterval
    public let days: Int
    public let hours: Int
    public let minutes: Int
    public let seconds: Int

    public var isZero: Bool { totalSeconds <= 0 }

    /// Compact string for menu bar: "2d 03:14:33" or "03:14:33"
    public var compactString: String {
        if days > 0 {
            return String(format: "%dd %02d:%02d:%02d", days, hours, minutes, seconds)
        }
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }

    /// Human-readable description for notifications
    public var descriptiveString: String {
        if days > 0 {
            return "\(days)天 \(hours)小时 \(minutes)分 \(seconds)秒"
        }
        if hours > 0 {
            return "\(hours)小时 \(minutes)分 \(seconds)秒"
        }
        if minutes > 0 {
            return "\(minutes)分 \(seconds)秒"
        }
        return "\(seconds)秒"
    }

    public static func from(_ interval: TimeInterval) -> TimeRemaining {
        let clamped = max(0, interval)
        // A positive fractional second must not look like the deadline has finished.
        let total = Int(ceil(clamped))
        let d = total / 86400
        let h = (total % 86400) / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return TimeRemaining(totalSeconds: clamped, days: d, hours: h, minutes: m, seconds: s)
    }
}

/// Visual urgency is independent of notification preferences and only applies while running.
public enum CountdownUrgency: Equatable {
    case normal, warning, critical

    public static let warningThreshold: TimeInterval = 600
    public static let criticalThreshold: TimeInterval = 60

    public static func level(state: CountdownState, remaining: TimeInterval) -> CountdownUrgency {
        guard state == .running, remaining > 0 else { return .normal }
        if remaining <= criticalThreshold { return .critical }
        if remaining <= warningThreshold { return .warning }
        return .normal
    }

    public var accessibilityDescription: String {
        switch self {
        case .normal: return ""
        case .warning: return "即将到点"
        case .critical: return "最后一分钟"
        }
    }
}

/// Notification frequency strategy — adaptive based on how much time is left.
public enum NotificationFrequency: String, CaseIterable, Codable {
    case smart       // far → hourly, 1h → every 5min, last 10min → visual warning only
    case everyMinute
    case every5Minutes
    case every15Minutes
    case everyHour

    public var displayName: String {
        switch self {
        case .smart:          return "智能自适应"
        case .everyMinute:    return "每分钟"
        case .every5Minutes:  return "每 5 分钟"
        case .every15Minutes: return "每 15 分钟"
        case .everyHour:      return "每小时"
        }
    }

    public struct SmartRule {
        public let upperBound: TimeInterval
        public let interval: TimeInterval? // nil means visual feedback without recurring notifications
        public let range: String
        public let frequency: String
        public var urgency: CountdownUrgency = .normal
    }
    // Both the scheduler and the i explanation use this one rule table.
    public static let smartRules: [SmartRule] = [
        SmartRule(upperBound: .infinity, interval: 3600, range: "超过 1 小时", frequency: "每小时"),
        SmartRule(upperBound: 3600, interval: 300, range: "10 分钟 < 剩余 ≤ 1 小时", frequency: "每 5 分钟"),
        SmartRule(upperBound: CountdownUrgency.warningThreshold, interval: nil,
                  range: "1 分钟 < 剩余 ≤ 10 分钟", frequency: "菜单栏橙色预警", urgency: .warning),
        SmartRule(upperBound: CountdownUrgency.criticalThreshold, interval: nil,
                  range: "最后 60 秒", frequency: "菜单栏红色预警", urgency: .critical)
    ]
    public func interval(for remaining: TimeInterval) -> TimeInterval? {
        switch self {
        case .smart: return Self.smartRules.reversed().first { remaining <= $0.upperBound }!.interval
        case .everyMinute: return 60
        case .every5Minutes: return 300
        case .every15Minutes: return 900
        case .everyHour: return 3600
        }
    }
    public var summary: String {
        self == .smart ? "最后 10 分钟仅用菜单栏颜色预警" : "\(displayName)提醒一次"
    }
}

/// Wall-clock time, not a 24-hour duration. Keep the intended time across daylight-saving changes.
public struct DailyCountdownSchedule: Codable, Equatable {
    public let hour: Int
    public let minute: Int
    public let second: Int

    public init(date: Date, calendar: Calendar) {
        hour = calendar.component(.hour, from: date)
        minute = calendar.component(.minute, from: date)
        second = calendar.component(.second, from: date)
    }

    public init(hour: Int, minute: Int, second: Int = 0) {
        self.hour = hour; self.minute = minute; self.second = second
    }

    public var isValid: Bool { (0..<24).contains(hour) && (0..<60).contains(minute) && (0..<60).contains(second) }
    public var timeDescription: String { String(format: "%02d:%02d", hour, minute) }

    public func nextDate(after date: Date, calendar: Calendar, completedDate: Date? = nil) -> Date? {
        guard isValid else { return nil }
        var reference = date
        if let completedDate,
           let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: completedDate)) {
            // Only once per local day, even when a fall-back clock repeats the same hour twice.
            reference = max(reference, nextDay.addingTimeInterval(-1))
        }
        return calendar.nextDate(after: reference, matching: DateComponents(hour: hour, minute: minute, second: second),
                                 matchingPolicy: .nextTimePreservingSmallerComponents, repeatedTimePolicy: .first)
    }
}

/// Versioned local record for the one current reminder task (or its idle draft).
/// A running task restores from the absolute deadline; idle snapshots do not advance while closed.
struct SavedCountdownTask: Codable {
    let version: Int
    let id: UUID?
    let targetDate: Date
    let state: CountdownState
    let frozenRemaining: TimeInterval
    let savedAt: Date
    var completionNotificationPending: Bool? = nil
    var dailySchedule: DailyCountdownSchedule? = nil
    var lastCompletedDailyDate: Date? = nil
}

public final class OnTimeCore: ObservableObject {

    // MARK: - Published state

    @Published public private(set) var state: CountdownState = .idle
    @Published public private(set) var targetDate: Date = Date().addingTimeInterval(3600) // default: 1 hour from now
    @Published public private(set) var taskID: UUID?
    @Published public private(set) var dailySchedule: DailyCountdownSchedule?
    public var repeatsDaily: Bool { dailySchedule != nil }
    @Published public private(set) var persistenceError: String?
    @Published public var frequency: NotificationFrequency = .smart
    @Published public private(set) var timeRemaining: TimeRemaining = TimeRemaining.from(3600)
    @Published public var progressNotificationsEnabled = true
    @Published public var completionNotificationEnabled = true
    @Published public var notificationSoundEnabled = true
    @Published public private(set) var notificationAuthorization: UNAuthorizationStatus = .notDetermined
    @Published public private(set) var notificationError: String?

    // MARK: - Private

    // Lets regression checks observe requests without delivering any real system notifications.
    var testingNotificationRequest: ((UNNotificationRequest) -> Void)?
    func testingTick() { updateTimeRemaining() }
    func testingSetAuthorization(_ status: UNAuthorizationStatus) {
        notificationAuthorization = status
        deliverPendingCompletionNotification()
    }

    private var tickTimer: Cancellable?
    private var lastNotificationBucket: Int?
    private var completionNotificationPending = false
    private var lastCompletedDailyDate: Date?
    private var hasTaskCheckpoint = false
    private var preferenceSubscriptions = Set<AnyCancellable>()
    private let notificationCenter: UNUserNotificationCenter?
    private let defaults: UserDefaults
    private let now: () -> Date
    private let currentCalendar: () -> Calendar
    static let taskStorageKey = "countdown.currentTask.v1"

    // Tests can supply isolated preferences, a clock and nil notifications without touching a live countdown.
    public init(defaults: UserDefaults = .standard, notificationCenter: UNUserNotificationCenter? = .current(),
         now: @escaping () -> Date = Date.init, calendar: @escaping () -> Calendar = { Calendar.autoupdatingCurrent }) {
        self.notificationCenter = notificationCenter
        self.defaults = defaults
        self.now = now
        self.currentCalendar = calendar
        targetDate = now().addingTimeInterval(3600)
        defaults.register(defaults: [
            "reminders.frequency": NotificationFrequency.smart.rawValue,
            "reminders.progressEnabled": true,
            "reminders.completionEnabled": true,
            "reminders.soundEnabled": true
        ])
        frequency = NotificationFrequency(rawValue: defaults.string(forKey: "reminders.frequency") ?? "") ?? .smart
        progressNotificationsEnabled = defaults.bool(forKey: "reminders.progressEnabled")
        completionNotificationEnabled = defaults.bool(forKey: "reminders.completionEnabled")
        notificationSoundEnabled = defaults.bool(forKey: "reminders.soundEnabled")

        $frequency.dropFirst().sink { [weak self] value in
            defaults.set(value.rawValue, forKey: "reminders.frequency")
            self?.scheduleNextNotification()
        }.store(in: &preferenceSubscriptions)
        $progressNotificationsEnabled.dropFirst().sink { [weak self] value in
            defaults.set(value, forKey: "reminders.progressEnabled")
            self?.scheduleNextNotification()
        }.store(in: &preferenceSubscriptions)
        $completionNotificationEnabled.dropFirst().sink { [weak self] value in
            defaults.set(value, forKey: "reminders.completionEnabled")
            if !value, let self, self.completionNotificationPending {
                self.completionNotificationPending = false
                self.persistTask()
            }
        }.store(in: &preferenceSubscriptions)
        $notificationSoundEnabled.dropFirst().sink { value in
            defaults.set(value, forKey: "reminders.soundEnabled")
        }.store(in: &preferenceSubscriptions)

        restoreTask()
        requestNotificationPermission()
    }

    deinit { tickTimer?.cancel() }

    // MARK: - Public API

    public func start() {
        guard state != .running else { return }
        if let schedule = dailySchedule {
            guard let next = schedule.nextDate(after: now(), calendar: currentCalendar(),
                                              completedDate: lastCompletedDailyDate) else { return }
            targetDate = next
        }
        guard targetDate > now() else { return }
        taskID = UUID()
        completionNotificationPending = false
        scheduleNextNotification()
        state = .running
        // Persist the absolute deadline immediately; do not rely on the app's exit callback.
        timeRemaining = TimeRemaining.from(targetDate.timeIntervalSince(now()))
        persistTask()
        updateTimeRemaining()
        if state == .running {
            startTicking()
        }
    }

    public func stop() {
        state = .idle
        completionNotificationPending = false
        tickTimer?.cancel()
        tickTimer = nil
        cancelAllPendingNotifications()
        lastNotificationBucket = nil
        persistTask()
    }

    /// Shut down runtime machinery without cancelling a saved running task.
    /// Normal exit and `just stop` (SIGTERM) are intentionally different from the Stop button.
    public func prepareForTermination() {
        if state == .running { updateTimeRemaining() }
        if hasTaskCheckpoint { persistTask() }
        tickTimer?.cancel()
        tickTimer = nil
    }

    public func setTarget(date: Date) {
        guard date.timeIntervalSinceReferenceDate.isFinite,
              abs(date.timeIntervalSince(now())) < Double(Int.max / 2) else { return }
        if repeatsDaily {
            let schedule = DailyCountdownSchedule(date: date, calendar: currentCalendar())
            guard let next = schedule.nextDate(after: now(), calendar: currentCalendar()) else { return }
            dailySchedule = schedule
            targetDate = next
            completionNotificationPending = false
            lastCompletedDailyDate = nil
        } else {
            targetDate = date
        }
        if state == .running {
            cancelAllPendingNotifications()
            scheduleNextNotification()
            updateTimeRemaining()
        } else {
            // Editing a finished task starts a new idle draft, not a misleading finished readout.
            if state == .finished { state = .idle; taskID = nil; completionNotificationPending = false }
            timeRemaining = TimeRemaining.from(targetDate.timeIntervalSince(now()))
        }
        persistTask()
    }

    public func setRepeatsDaily(_ enabled: Bool) {
        guard enabled != repeatsDaily else { return }
        if enabled {
            let schedule = DailyCountdownSchedule(date: targetDate, calendar: currentCalendar())
            guard let next = schedule.nextDate(after: now(), calendar: currentCalendar()) else { return }
            dailySchedule = schedule
            targetDate = next
            completionNotificationPending = false
            lastCompletedDailyDate = nil
            if state == .finished { state = .idle; taskID = nil }
            timeRemaining = TimeRemaining.from(next.timeIntervalSince(now()))
            if state == .running { seedNotificationBucket() }
        } else {
            // Turn off future repetition, not the currently running occurrence.
            dailySchedule = nil
            lastCompletedDailyDate = nil
        }
        persistTask()
    }

    public func setDailyTime(hour: Int, minute: Int) {
        guard repeatsDaily else { return }
        let schedule = DailyCountdownSchedule(hour: hour, minute: minute)
        guard schedule != dailySchedule else { return }
        guard let next = schedule.nextDate(after: now(), calendar: currentCalendar()) else { return }
        dailySchedule = schedule
        targetDate = next
        lastCompletedDailyDate = nil
        completionNotificationPending = false
        if state == .finished { state = .idle; taskID = nil }
        timeRemaining = TimeRemaining.from(next.timeIntervalSince(now()))
        if state == .running { seedNotificationBucket() }
        persistTask()
    }

    private func seedNotificationBucket() {
        if let interval = frequency.interval(for: timeRemaining.totalSeconds) {
            lastNotificationBucket = Int(timeRemaining.totalSeconds / interval)
        } else {
            lastNotificationBucket = nil
        }
    }

    // MARK: - Local task persistence

    private func persistTask() {
        hasTaskCheckpoint = true
        let saved = SavedCountdownTask(version: 1, id: taskID, targetDate: targetDate, state: state,
                                       frozenRemaining: timeRemaining.totalSeconds, savedAt: now(),
                                       completionNotificationPending: completionNotificationPending,
                                       dailySchedule: dailySchedule,
                                       lastCompletedDailyDate: lastCompletedDailyDate)
        do {
            let data = try JSONEncoder().encode(saved)
            defaults.set(data, forKey: Self.taskStorageKey)
            // Flush on task mutations, not every second, so quick restarts also see the checkpoint.
            persistenceError = defaults.synchronize() ? nil : "倒计时已更新，但本机保存失败；重启前请记录截止时间。"
        } catch {
            persistenceError = "倒计时保存失败：\(error.localizedDescription)"
        }
    }

    private func restoreTask() {
        guard let data = defaults.data(forKey: Self.taskStorageKey) else { return }
        do {
            let saved = try JSONDecoder().decode(SavedCountdownTask.self, from: data)
            guard saved.version == 1,
                  saved.dailySchedule?.isValid ?? true,
                  saved.lastCompletedDailyDate?.timeIntervalSinceReferenceDate.isFinite ?? true,
                  saved.state != .running || saved.id != nil,
                  saved.targetDate.timeIntervalSinceReferenceDate.isFinite,
                  saved.savedAt.timeIntervalSinceReferenceDate.isFinite,
                  saved.frozenRemaining.isFinite, saved.frozenRemaining >= 0,
                  saved.frozenRemaining < Double(Int.max / 2),
                  abs(saved.targetDate.timeIntervalSince(now())) < Double(Int.max / 2) else {
                persistenceError = "已保存的倒计时数据无效，未自动启动。"
                return
            }
            hasTaskCheckpoint = true
            targetDate = saved.targetDate
            taskID = saved.id
            dailySchedule = saved.dailySchedule
            lastCompletedDailyDate = saved.lastCompletedDailyDate
            state = saved.state
            completionNotificationPending = saved.completionNotificationPending ?? false
            switch saved.state {
            case .running:
                if let schedule = dailySchedule, targetDate <= now(),
                   let next = schedule.nextDate(after: now(), calendar: currentCalendar(), completedDate: targetDate) {
                    lastCompletedDailyDate = targetDate
                    // Skip missed daily occurrences without replaying days of notifications.
                    completionNotificationPending = false
                    targetDate = next
                }
                // A still-future occurrence keeps its committed absolute date, including DST gap adjustments.
                let remaining = targetDate.timeIntervalSince(now())
                timeRemaining = TimeRemaining.from(remaining)
                if remaining > 0 {
                    // No startup progress notification or replay of reminders missed while closed.
                    seedNotificationBucket()
                    if targetDate != saved.targetDate { persistTask() }
                    startTicking()
                } else {
                    state = .finished
                    queueFinalNotification()
                }
            case .idle, .paused:
                timeRemaining = TimeRemaining.from(saved.frozenRemaining)
            case .finished:
                timeRemaining = TimeRemaining.from(0)
            }
        } catch {
            // Do not overwrite corrupt data just by launching; the user can start a new task.
            persistenceError = "无法读取上次倒计时，未自动启动：\(error.localizedDescription)"
        }
    }

    // MARK: - Tick engine

    private func startTicking() {
        tickTimer?.cancel()
        tickTimer = Timer.publish(every: 1.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.updateTimeRemaining()
            }
    }

    private func updateTimeRemaining() {
        // Ignore queued timer callbacks after stop; non-running displays must remain frozen.
        guard state == .running else { return }
        let interval = targetDate.timeIntervalSince(now())
        timeRemaining = TimeRemaining.from(interval)

        if interval <= 0 && state == .running {
            if let schedule = dailySchedule,
               let next = schedule.nextDate(after: now(), calendar: currentCalendar(), completedDate: targetDate) {
                // Commit tomorrow's running occurrence before notifying, so a crash cannot require Start again.
                lastCompletedDailyDate = targetDate
                targetDate = next
                timeRemaining = TimeRemaining.from(next.timeIntervalSince(now()))
                seedNotificationBucket()
                queueFinalNotification()
            } else {
                state = .finished
                queueFinalNotification()
                tickTimer?.cancel()
                tickTimer = nil
            }
        } else if state == .running {
            checkNotificationDue()
        }
    }

    // MARK: - Notification scheduling

    public func requestNotificationPermission() {
        notificationCenter?.requestAuthorization(options: [.alert, .sound]) { [weak self] _, error in
            DispatchQueue.main.async {
                self?.notificationError = error?.localizedDescription
                self?.refreshNotificationAuthorization()
            }
        }
    }

    public func refreshNotificationAuthorization() {
        notificationCenter?.getNotificationSettings { [weak self] settings in
            let status = settings.authorizationStatus
            DispatchQueue.main.async {
                self?.notificationAuthorization = status
                self?.deliverPendingCompletionNotification()
            }
        }
    }

    public func sendTestNotification() {
        let content = UNMutableNotificationContent()
        content.title = "OnTime · 测试提醒"
        content.body = "这是一条测试通知，不会启动或修改当前倒计时。"
        content.sound = notificationSoundEnabled ? .default : nil
        let request = UNNotificationRequest(identifier: "countdown-test", content: content, trigger: nil)
        testingNotificationRequest?(request)
        notificationCenter?.add(request) { [weak self] error in
            DispatchQueue.main.async {
                self?.notificationError = error?.localizedDescription
            }
        }
    }

    /// Determines the notification interval based on frequency setting and remaining time.
    private var currentNotificationInterval: TimeInterval? {
        frequency.interval(for: timeRemaining.totalSeconds)
    }

    /// Instead of pre-scheduling all notifications, we check on each tick whether
    /// it's time to fire one. This keeps logic simple and adapts to frequency changes.
    private func checkNotificationDue() {
        guard progressNotificationsEnabled else { return }
        guard let interval = currentNotificationInterval else {
            // Quiet final stretch, including the exact 10-minute boundary. Never fire a bucket-change alert.
            lastNotificationBucket = nil
            return
        }
        let remaining = timeRemaining.totalSeconds

        // Fire notification when we cross an interval boundary
        let currentBucket = Int(remaining / interval)
        if let lastBucket = lastNotificationBucket {
            if currentBucket != lastBucket {
                sendProgressNotification()
                lastNotificationBucket = currentBucket
            }
        } else {
            // First notification fires shortly after start
            sendProgressNotification()
            lastNotificationBucket = currentBucket
        }
    }

    private func scheduleNextNotification() {
        lastNotificationBucket = nil
    }

    private func sendProgressNotification() {
        let content = UNMutableNotificationContent()
        content.title = "OnTime · 倒计时提醒"
        content.body = "还剩 \(timeRemaining.descriptiveString)"
        content.sound = notificationSoundEnabled ? .default : nil

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 0.1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "countdown-\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )

        testingNotificationRequest?(request)
        notificationCenter?.add(request) { [weak self] error in
            if let error {
                DispatchQueue.main.async { self?.notificationError = error.localizedDescription }
            }
        }
    }

    private func queueFinalNotification() {
        var canDeliver = notificationCenter != nil
        canDeliver = canDeliver || testingNotificationRequest != nil
        completionNotificationPending = completionNotificationEnabled && canDeliver
        persistTask()
        deliverPendingCompletionNotification()
    }

    private func deliverPendingCompletionNotification() {
        // A daily occurrence may have already advanced to its next running deadline.
        guard completionNotificationPending else { return }
        guard completionNotificationEnabled else {
            completionNotificationPending = false
            persistTask()
            return
        }
        if notificationAuthorization == .notDetermined { return }
        // Do not replay a missed completion just because denied permission is granted much later.
        completionNotificationPending = false
        persistTask()
        guard notificationAuthorization == .authorized || notificationAuthorization == .provisional else { return }
        sendFinalNotification()
    }

    private func sendFinalNotification() {
        guard completionNotificationEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "时间到！"
        content.body = repeatsDaily ? "每日倒计时已到点，已自动继续下一次。" : "倒计时已结束"
        content.sound = notificationSoundEnabled ? .default : nil

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 0.1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "countdown-final",
            content: content,
            trigger: trigger
        )

        testingNotificationRequest?(request)
        notificationCenter?.add(request) { [weak self] error in
            if let error {
                DispatchQueue.main.async { self?.notificationError = error.localizedDescription }
            }
        }
    }

    private func cancelAllPendingNotifications() {
        notificationCenter?.removeAllPendingNotificationRequests()
    }
}
