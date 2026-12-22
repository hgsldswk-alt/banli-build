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

    func testMandayModePaysByDayRate() throws {
        var data = everyDay(start: day(2026, 12, 1))
        data.payRules.mandayMode = true
        data.payRules.dayRate = 150_000
        data.payRules.taxPercent = 3.3
        data.setManDays(1, on: day(2026, 12, 2), calendar: cal)
        data.setManDays(0.5, on: day(2026, 12, 3), calendar: cal)
        data.setManDays(1.5, on: day(2026, 12, 4), calendar: cal)
        var log = try XCTUnwrap(data.workLog(on: day(2026, 12, 4), calendar: cal))
        log.dayRate = 200_000
        data.setWorkLog(log, on: day(2026, 12, 4), calendar: cal)
        let s = data.paySummary(containing: day(2026, 12, 10), calendar: cal)
        XCTAssertEqual(s.manDays, 3)
        XCTAssertEqual(s.gross, 525_000)
        XCTAssertEqual(s.net, 507_675)
        XCTAssertTrue(WorkExport.csv(s, calendar: cal).hasSuffix("total,3.0,,525000.0\n"))
        data.setManDays(nil, on: day(2026, 12, 3), calendar: cal)
        XCTAssertNil(data.workLog(on: day(2026, 12, 3), calendar: cal))
        let old = try JSONDecoder().decode(PayRules.self, from: Data(#"{"hourlyRate":10}"#.utf8))
        XCTAssertFalse(old.mandayMode)
        XCTAssertEqual(old.received, [:])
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

    func testWeeklyHolidayPayKorea() {
        let start = day(2026, 11, 30), end = day(2026, 12, 6)
        let weekday20 = PayMath.weeklyHolidayMinutes(start: start, end: end, calendar: cal) { d in
            cal.component(.weekday, from: d) == 1 || cal.component(.weekday, from: d) == 7 ? 0 : 240
        }
        XCTAssertEqual(weekday20, 240)
        var rules = PayRules(); rules.hourlyRate = 10320; rules.overtime = .none
        XCTAssertEqual(PayMath.money(byDay: [:], night: 0, holiday: weekday20, rules: rules, calendar: cal).gross, 41280, accuracy: 0.001)
        XCTAssertEqual(PayMath.weeklyHolidayMinutes(start: start, end: end, calendar: cal) { _ in 2700 / 7 + 1 }, 480)
        XCTAssertEqual(PayMath.weeklyHolidayMinutes(start: start, end: end, calendar: cal) { _ in 120 }, 0)
        XCTAssertEqual(PayMath.weeklyHolidayMinutes(start: start, end: day(2026, 12, 5), calendar: cal) { _ in 480 }, 0)
    }

    func testWeekdayRatesAndHolidayInSummary() {
        var data = everyDay(start: day(2026, 11, 30))
        data.payRules.period = .weekly
        data.payRules.overtime = .none
        data.payRules.hourlyRate = 10
        data.payRules.weekdayRates = [1: 20]
        var s = data.paySummary(containing: day(2026, 12, 2), calendar: cal)
        XCTAssertEqual(s.holidayMinutes, 0)
        XCTAssertEqual(s.gross, 640.0, accuracy: 0.001)
        data.payRules.weeklyHolidayPay = true
        s = data.paySummary(containing: day(2026, 12, 2), calendar: cal)
        XCTAssertEqual(s.holidayMinutes, 480)
        XCTAssertEqual(s.gross, 720.0, accuracy: 0.001)
        XCTAssertEqual(data.payRules.rate(on: day(2026, 12, 6), calendar: cal), 20)
        XCTAssertEqual(data.payRules.rate(on: day(2026, 12, 5), calendar: cal), 10)
    }

    func testWeeklyHolidayIgnoresOvertime() {
        var data = everyDay(start: day(2026, 11, 30))
        data.payRules.period = .weekly
        data.payRules.overtime = .daily8
        data.payRules.hourlyRate = 10
        data.payRules.weeklyHolidayPay = true
        var only = ScheduleData(types: data.types, cycle: data.cycle, cycleStart: data.cycleStart, overrides: [:],
                                reminderEnabled: false, reminderMinutesBefore: 60, templateName: "t")
        only.payRules = data.payRules
        let off = ShiftType(name: "休", colorHex: "999999", startMinutes: 0, endMinutes: 0, isOff: true)
        only.types.append(off)
        for i in 2..<7 { only.setShift(off.id, on: cal.date(byAdding: .day, value: i, to: day(2026, 11, 30))!, calendar: cal) }
        only.setWorkLog(WorkLog(segments: [WorkSegment(start: 480, end: 1080)]), on: day(2026, 11, 30), calendar: cal)
        only.setWorkLog(WorkLog(segments: [WorkSegment(start: 540, end: 900)]), on: day(2026, 12, 1), calendar: cal)
        let s = only.paySummary(containing: day(2026, 12, 2), calendar: cal)
        XCTAssertEqual(s.regularMinutes, 840)
        XCTAssertEqual(s.overtimeMinutes, 120)
        XCTAssertEqual(s.holidayMinutes, 0)
    }

    func testOldPayRulesWithoutHolidayFieldsDecode() throws {
        var rules = PayRules(); rules.weeklyHolidayPay = true; rules.weekdayRates = [7: 15]
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(rules)) as! [String: Any]
        let back = try JSONDecoder().decode(PayRules.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertTrue(back.weeklyHolidayPay); XCTAssertEqual(back.weekdayRates, [7: 15])
        json.removeValue(forKey: "weeklyHolidayPay"); json.removeValue(forKey: "weekdayRates")
        let old = try JSONDecoder().decode(PayRules.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(old.weeklyHolidayPay); XCTAssertTrue(old.weekdayRates.isEmpty)
    }

    func testIncomeWallStatus() {
        var data = everyDay(start: day(2026, 1, 1))
        data.payRules.period = .monthly
        data.payRules.overtime = .none
        data.payRules.hourlyRate = 1000
        XCTAssertNil(data.incomeWallStatus(today: day(2026, 3, 10), calendar: cal))
        data.payRules.incomeWall = 1_030_000
        let w = data.incomeWallStatus(today: day(2026, 3, 10), calendar: cal)!
        XCTAssertEqual(w.earned, Double(31 + 28 + 31) * 8 * 1000, accuracy: 0.01)
        XCTAssertEqual(w.projected, 365 * 8 * 1000, accuracy: 0.01)
        XCTAssertEqual(w.crossMonth, 5)
        XCTAssertEqual(w.remaining, 1_030_000 - 720_000, accuracy: 0.01)
        data.payRules.incomeWall = 10_000_000
        XCTAssertNil(data.incomeWallStatus(today: day(2026, 3, 10), calendar: cal)!.crossMonth)
        XCTAssertEqual(PayRules().incomeWall, 0)
    }

    func testPunchInOutSegmentsAndOvernight() throws {
        func at(_ d: Date, _ h: Int, _ m: Int = 0) -> Date { cal.date(byAdding: .minute, value: h * 60 + m, to: d)! }
        var data = everyDay(start: day(2026, 11, 30))
        let d = day(2026, 12, 1)
        data.punchIn(now: at(d, 9), calendar: cal)
        XCTAssertEqual(data.openPunchDay(now: at(d, 10), calendar: cal), d)
        data.punchIn(now: at(d, 10), calendar: cal)
        data.punchOut(now: at(d, 12), calendar: cal)
        data.punchIn(now: at(d, 13), calendar: cal)
        data.punchOut(now: at(d, 18, 30), calendar: cal)
        let log = try XCTUnwrap(data.workLog(on: d, calendar: cal))
        XCTAssertEqual(log.segments, [WorkSegment(start: 540, end: 720), WorkSegment(start: 780, end: 1110)])
        XCTAssertNil(log.openStart)
        XCTAssertEqual(log.netMinutes, 510)
        XCTAssertNil(data.openPunchDay(now: at(d, 19), calendar: cal))
        data.punchOut(now: at(d, 20), calendar: cal)
        XCTAssertEqual(data.workLog(on: d, calendar: cal)?.segments.count, 2)
        let n = day(2026, 12, 2)
        data.punchIn(now: at(n, 22), calendar: cal)
        XCTAssertNotNil(data.workLog(on: n, calendar: cal))
        data.punchOut(now: at(day(2026, 12, 3), 6), calendar: cal)
        XCTAssertEqual(data.workLog(on: n, calendar: cal)?.segments, [WorkSegment(start: 1320, end: 360)])
        XCTAssertEqual(data.workLog(on: n, calendar: cal)?.netMinutes, 480)
        XCTAssertNil(data.workLog(on: day(2026, 12, 3), calendar: cal))
        let old = try JSONDecoder().decode(WorkLog.self, from: Data(#"{"segments":[{"start":540,"end":1020}],"breakMinutes":0}"#.utf8))
        XCTAssertNil(old.openStart)
    }

    func testOpenPunchCountsPlanUntilClockOut() {
        func at(_ d: Date, _ h: Int) -> Date { cal.date(byAdding: .hour, value: h, to: d)! }
        var data = everyDay(start: day(2026, 11, 30))
        data.payRules.period = .weekly
        data.payRules.overtime = .none
        let d = day(2026, 12, 1)
        data.punchIn(now: at(d, 9), calendar: cal)
        let s = data.paySummary(containing: d, calendar: cal)
        XCTAssertEqual(s.totalMinutes, 480 * 7)
        XCTAssertEqual(s.loggedDays, 0)
    }

    func testForgottenClockOutDoesNotBlockToday() {
        func at(_ d: Date, _ h: Int) -> Date { cal.date(byAdding: .hour, value: h, to: d)! }
        var data = everyDay(start: day(2026, 11, 30))
        let y = day(2026, 12, 1), t = day(2026, 12, 2)
        data.punchIn(now: at(y, 9), calendar: cal)
        XCTAssertNil(data.openPunchDay(now: at(t, 10), calendar: cal))
        XCTAssertEqual(data.forgottenPunch(now: at(t, 10), calendar: cal)?.start, 540)
        data.punchIn(now: at(t, 10), calendar: cal)
        XCTAssertNil(data.workLog(on: y, calendar: cal))
        XCTAssertNil(data.forgottenPunch(now: at(t, 11), calendar: cal))
        data.punchOut(now: at(t, 18), calendar: cal)
        XCTAssertEqual(data.workLog(on: t, calendar: cal)?.segments, [WorkSegment(start: 600, end: 1080)])
        XCTAssertEqual(data.paySummary(containing: y, calendar: cal).days.first { cal.isDate($0.date, inSameDayAs: y) }?.minutes, 480)
    }
}
