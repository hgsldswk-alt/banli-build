import XCTest

final class WorkPayTests: XCTestCase {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        c.firstWeekday = 2
        return c
    }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d))!
    }

    private func everyDay(start: Date) -> ScheduleData {
        let work = ShiftType(name: "白", colorHex: "3366FF", startMinutes: 540, endMinutes: 1020)
        return ScheduleData(types: [work], cycle: [work.id], cycleStart: start, overrides: [:],
                            reminderEnabled: false, reminderMinutesBefore: 60, templateName: "t")
    }

    func testSegmentCrossesMidnight() {
        XCTAssertEqual(WorkSegment(start: 960, end: 10).minutes, 490)
        XCTAssertEqual(WorkSegment(start: 1320, end: 420).minutes, 540)
        XCTAssertEqual(WorkLog(segments: [WorkSegment(start: 540, end: 720), WorkSegment(start: 780, end: 1080)], breakMinutes: 30).netMinutes, 450)
        XCTAssertEqual(WorkLog(segments: [WorkSegment(start: 540, end: 600)], breakMinutes: 120).netMinutes, 0)
    }

    func testPeriods() {
        var rules = PayRules()
        rules.period = .semimonthly
        XCTAssertEqual(PayMath.period(containing: day(2026, 2, 20), rules: rules, calendar: cal).start, day(2026, 2, 16))
        XCTAssertEqual(PayMath.period(containing: day(2026, 2, 20), rules: rules, calendar: cal).end, day(2026, 2, 28))
        XCTAssertEqual(PayMath.period(containing: day(2026, 2, 15), rules: rules, calendar: cal).end, day(2026, 2, 15))
        rules.period = .monthly
        XCTAssertEqual(PayMath.period(containing: day(2026, 12, 31), rules: rules, calendar: cal).start, day(2026, 12, 1))
        rules.period = .weekly
        XCTAssertEqual(PayMath.period(containing: day(2026, 12, 3), rules: rules, calendar: cal).start, day(2026, 11, 30))
        rules.period = .biweekly
        rules.biweeklyAnchor = day(2026, 11, 2)
        XCTAssertEqual(PayMath.period(containing: day(2026, 11, 29), rules: rules, calendar: cal).start, day(2026, 11, 16))
        XCTAssertEqual(PayMath.period(containing: day(2026, 10, 30), rules: rules, calendar: cal).start, day(2026, 10, 19))
    }

    func testWeekly40Overtime() {
        var data = everyDay(start: day(2026, 11, 30))
        data.payRules.period = .weekly
        data.payRules.hourlyRate = 20
        let s = data.paySummary(containing: day(2026, 12, 2), calendar: cal)
        XCTAssertEqual(s.days.count, 7)
        XCTAssertEqual(s.regularMinutes, 2400)
        XCTAssertEqual(s.overtimeMinutes, 960)
        XCTAssertEqual(s.gross, 40 * 20 + 16 * 30, accuracy: 0.001)
    }

    func testWeekly40CountsFullWeekAcrossMonthStart() {
        var data = everyDay(start: day(2026, 11, 1))
        data.payRules.period = .monthly
        let s = data.paySummary(containing: day(2026, 12, 15), calendar: cal)
        XCTAssertEqual(s.days.count, 31)
        XCTAssertEqual(s.overtimeMinutes, 960 * 4)
        XCTAssertEqual(s.regularMinutes, 31 * 480 - 960 * 4)
    }

    func testActualLogReplacesPlanAndTax() {
        var data = everyDay(start: day(2026, 11, 30))
        data.payRules.period = .weekly
        data.payRules.overtime = .daily8
        data.payRules.hourlyRate = 10
        data.payRules.taxPercent = 10
        data.setWorkLog(WorkLog(segments: [WorkSegment(start: 540, end: 1140)], breakMinutes: 30), on: day(2026, 11, 30), calendar: cal)
        let s = data.paySummary(containing: day(2026, 11, 30), calendar: cal)
        XCTAssertEqual(s.loggedDays, 1)
        XCTAssertEqual(s.overtimeMinutes, 90)
        XCTAssertEqual(s.regularMinutes, 480 * 7)
        let gross = (Double(480 * 7) + 90 * 1.5) / 60 * 10
        XCTAssertEqual(s.gross, (gross * 100).rounded() / 100, accuracy: 0.001)
        XCTAssertEqual(s.net, ((s.gross * 0.9) * 100).rounded() / 100, accuracy: 0.001)
        XCTAssertTrue(WorkExport.csv(s, calendar: cal).contains("2026-11-30,8:00,09:00-19:00,30,9:30"))
        data.setWorkLog(nil, on: day(2026, 11, 30), calendar: cal)
        XCTAssertNil(data.workLog(on: day(2026, 11, 30), calendar: cal))
    }

    func testNightPremiumAndRounding() throws {
        XCTAssertEqual(WorkSegment(start: 1320, end: 360).nightMinutes, 480)
        XCTAssertEqual(WorkSegment(start: 240, end: 1380).nightMinutes, 180)
        XCTAssertEqual(WorkSegment(start: 540, end: 1140).nightMinutes, 0)
        var data = everyDay(start: day(2026, 11, 30))
        data.payRules.period = .weekly
        data.payRules.overtime = .none
        data.payRules.hourlyRate = 10
        data.payRules.nightPremium = 2
        data.payRules.roundTo15 = true
        data.setWorkLog(WorkLog(segments: [WorkSegment(start: 1312, end: 360)]), on: day(2026, 11, 30), calendar: cal)
        let s = data.paySummary(containing: day(2026, 11, 30), calendar: cal)
        XCTAssertEqual(s.days[0].minutes, 495)
        XCTAssertEqual(s.nightMinutes, 480)
        XCTAssertEqual(s.gross, (Double(495 + 480 * 6) / 60 * 10 + 8 * 2 * 100 / 100), accuracy: 0.001)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(PayRules())) as! [String: Any]
        json.removeValue(forKey: "nightPremium"); json.removeValue(forKey: "roundTo15")
        let r = try JSONDecoder().decode(PayRules.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(r.nightPremium, 0); XCTAssertFalse(r.roundTo15)
    }

    func testOldDataDecodes() throws {
        let data = everyDay(start: day(2026, 11, 30))
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(data)) as! [String: Any]
        json.removeValue(forKey: "workLogs"); json.removeValue(forKey: "payRules")
        let decoded = try JSONDecoder().decode(ScheduleData.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertTrue(decoded.workLogs.isEmpty)
        XCTAssertEqual(decoded.payRules, PayRules())
    }
}
