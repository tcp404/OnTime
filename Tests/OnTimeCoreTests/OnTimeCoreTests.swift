import XCTest
import UserNotifications
@testable import OnTimeCore

private enum UTC {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()
}

final class TimeRemainingTests: XCTestCase {
    func testClampsAndRoundsUpFractionalSeconds() {
        XCTAssertEqual(TimeRemaining.from(0).totalSeconds, 0)
        XCTAssertTrue(TimeRemaining.from(0).isZero)
        let fractional = TimeRemaining.from(0.2)
        XCTAssertEqual(fractional.seconds, 1)
        XCTAssertFalse(fractional.isZero)
    }

    func testFormatsCountdownReadouts() {
        let remaining = TimeRemaining.from(90_061)
        XCTAssertEqual(remaining.days, 1)
        XCTAssertEqual(remaining.hours, 1)
        XCTAssertEqual(remaining.minutes, 1)
        XCTAssertEqual(remaining.seconds, 1)
        XCTAssertEqual(remaining.compactString, "1d 01:01:01")
        XCTAssertEqual(TimeRemaining.from(3_661).compactString, "01:01:01")
        XCTAssertEqual(TimeRemaining.from(59).descriptiveString, "59秒")
    }

    func testUrgencyThresholdsOnlyApplyWhileRunning() {
        XCTAssertEqual(CountdownUrgency.level(state: .running, remaining: 601), .normal)
        XCTAssertEqual(CountdownUrgency.level(state: .running, remaining: 600), .warning)
        XCTAssertEqual(CountdownUrgency.level(state: .running, remaining: 61), .warning)
        XCTAssertEqual(CountdownUrgency.level(state: .running, remaining: 60), .critical)
        XCTAssertEqual(CountdownUrgency.level(state: .running, remaining: 0), .normal)
        XCTAssertEqual(CountdownUrgency.level(state: .paused, remaining: 30), .normal)
    }

    func testSmartNotificationIntervals() {
        XCTAssertEqual(NotificationFrequency.smart.interval(for: 7_200), 3_600)
        XCTAssertEqual(NotificationFrequency.smart.interval(for: 3_600), 300)
        XCTAssertEqual(NotificationFrequency.smart.interval(for: 601), 300)
        XCTAssertNil(NotificationFrequency.smart.interval(for: 600))
        XCTAssertNil(NotificationFrequency.smart.interval(for: 60))
        XCTAssertEqual(NotificationFrequency.everyMinute.interval(for: 10), 60)
    }

    func testNextDailyOccurrenceUsesWallClockTime() {
        let calendar = UTC.calendar
        let after = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 10, minute: 0))!
        let expected = calendar.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 9, minute: 30))!
        XCTAssertEqual(DailyCountdownSchedule(hour: 9, minute: 30).nextDate(after: after, calendar: calendar), expected)
        XCTAssertNil(DailyCountdownSchedule(hour: 24, minute: 0).nextDate(after: after, calendar: calendar))
    }
}

final class OnTimeCorePersistenceTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "OnTimeCoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    private func makeCore(now: @escaping () -> Date) -> OnTimeCore {
        OnTimeCore(defaults: defaults, notificationCenter: nil, now: now, calendar: { UTC.calendar })
    }

    func testRunningTaskRestoresFromAbsoluteDeadline() {
        var now = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let core = makeCore { now }
        core.setTarget(date: now.addingTimeInterval(300))
        core.start()
        XCTAssertEqual(core.state, .running)

        now = now.addingTimeInterval(120)
        let restored = makeCore { now }
        XCTAssertEqual(restored.state, .running)
        XCTAssertEqual(restored.timeRemaining.totalSeconds, 180, accuracy: 0.001)

        now = now.addingTimeInterval(240)
        restored.testingTick()
        XCTAssertEqual(restored.state, .finished)
    }

    func testPrepareForTerminationKeepsRunningTask() {
        var now = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let core = makeCore { now }
        core.setTarget(date: now.addingTimeInterval(300))
        core.start()
        core.prepareForTermination()

        let restored = makeCore { now }
        XCTAssertEqual(restored.state, .running)
        XCTAssertEqual(restored.targetDate, now.addingTimeInterval(300))
    }

    func testStopPersistsIdleState() {
        var now = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let core = makeCore { now }
        core.setTarget(date: now.addingTimeInterval(300))
        core.start()
        core.stop()

        let restored = makeCore { now }
        XCTAssertEqual(restored.state, .idle)
    }

    func testCorruptSavedTaskIsNotStarted() {
        defaults.set(Data("not-json".utf8), forKey: OnTimeCore.taskStorageKey)
        let now = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let core = makeCore { now }
        XCTAssertEqual(core.state, .idle)
        XCTAssertNotNil(core.persistenceError)
    }

    func testTestNotificationUsesTestingHook() {
        let now = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let core = makeCore { now }
        var requests: [UNNotificationRequest] = []
        core.testingNotificationRequest = { requests.append($0) }
        core.sendTestNotification()
        XCTAssertEqual(requests.map(\.identifier), ["countdown-test"])
    }
}
