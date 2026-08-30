import XCTest
@testable import MoneyFinder

final class ReminderScheduleTests: XCTestCase {
    func testDailyComponentsUseFixedEightPMTime() {
        let components = ReminderSchedule.dailyComponents()

        XCTAssertEqual(components.hour, 20)
        XCTAssertEqual(components.minute, 0)
        XCTAssertNil(components.day)
        XCTAssertNil(components.timeZone)
    }
}
