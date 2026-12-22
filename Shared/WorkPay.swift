import Foundation


struct WorkSegment: Codable, Equatable, Hashable {
    var start: Int
    var end: Int

    var minutes: Int {
        let d = ((end - start) % 1440 + 1440) % 1440
        return d == 0 ? 1440 : d
    }

    var nightMinutes: Int {
        let s = start, e = start + minutes
        let windows = [(-120, 360), (1320, 1800), (2760, 3240)]
        return windows.reduce(0) { $0 + max(0, min(e, $1.1) - max(s, $1.0)) }
    }
}

struct WorkLog: Codable, Equatable {
    var segments: [WorkSegment]
    var breakMinutes: Int = 0
    var openStart: Int? = nil
    var manDays: Double? = nil
    var dayRate: Double? = nil

    var netMinutes: Int { max(0, segments.reduce(0) { $0 + $1.minutes } - max(0, breakMinutes)) }
    var nightMinutes: Int { segments.reduce(0) { $0 + $1.nightMinutes } }
    var counted: WorkLog? { segments.isEmpty ? nil : self }
}

enum OvertimeRule: String, Codable, CaseIterable, Identifiable {
    case none, weekly40, daily8
    var id: String { rawValue }
}

enum PayPeriod: String, Codable, CaseIterable, Identifiable {
    case weekly, biweekly, semimonthly, monthly
    var id: String { rawValue }
}

struct PayRules: Codable, Equatable {
    var hourlyRate: Double = 0
    var overtime: OvertimeRule = .weekly40
    var overtimeMultiplier: Double = 1.5
    var period: PayPeriod = .monthly
    var biweeklyAnchor: Date = Date(timeIntervalSince1970: 0)
    var taxPercent: Double = 0
    var nightPremium: Double = 0
    var roundTo15: Bool = false
    var weeklyHolidayPay: Bool = false
    var weekdayRates: [Int: Double] = [:]
    var incomeWall: Double = 0
    var mandayMode: Bool = false
    var dayRate: Double = 0
    var received: [String: Double] = [:]

    init() {}

    enum CodingKeys: String, CodingKey { case hourlyRate, overtime, overtimeMultiplier, period, biweeklyAnchor, taxPercent, nightPremium, roundTo15, weeklyHolidayPay, weekdayRates, incomeWall, mandayMode, dayRate, received }

    func rate(on date: Date, calendar: Calendar = .banli) -> Double {
        let custom = weekdayRates[calendar.component(.weekday, from: date)] ?? 0
        return custom > 0 ? custom : hourlyRate
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hourlyRate = max(0, try c.decodeIfPresent(Double.self, forKey: .hourlyRate) ?? 0)
        overtime = try c.decodeIfPresent(OvertimeRule.self, forKey: .overtime) ?? .weekly40
        overtimeMultiplier = min(3, max(1, try c.decodeIfPresent(Double.self, forKey: .overtimeMultiplier) ?? 1.5))
        period = try c.decodeIfPresent(PayPeriod.self, forKey: .period) ?? .monthly
        biweeklyAnchor = try c.decodeIfPresent(Date.self, forKey: .biweeklyAnchor) ?? Date(timeIntervalSince1970: 0)
        taxPercent = min(60, max(0, try c.decodeIfPresent(Double.self, forKey: .taxPercent) ?? 0))
        nightPremium = max(0, try c.decodeIfPresent(Double.self, forKey: .nightPremium) ?? 0)
        roundTo15 = try c.decodeIfPresent(Bool.self, forKey: .roundTo15) ?? false
        weeklyHolidayPay = try c.decodeIfPresent(Bool.self, forKey: .weeklyHolidayPay) ?? false
        weekdayRates = (try c.decodeIfPresent([Int: Double].self, forKey: .weekdayRates) ?? [:])
            .filter { (1...7).contains($0.key) && $0.value > 0 }
        incomeWall = max(0, try c.decodeIfPresent(Double.self, forKey: .incomeWall) ?? 0)
        mandayMode = try c.decodeIfPresent(Bool.self, forKey: .mandayMode) ?? false
        dayRate = max(0, try c.decodeIfPresent(Double.self, forKey: .dayRate) ?? 0)
        received = (try c.decodeIfPresent([String: Double].self, forKey: .received) ?? [:]).filter { $0.value > 0 }
    }
}

struct IncomeWallStatus: Equatable {
    var wall: Double
    var earned: Double
    var projected: Double
    var crossMonth: Int?
    var remaining: Double { max(0, wall - earned) }
    var progress: Double { wall > 0 ? min(1, earned / wall) : 0 }
}

struct PayDay: Equatable {
    var date: Date
    var plannedMinutes: Int
    var actual: WorkLog?
    var plannedNightMinutes: Int = 0
    var roundTo15: Bool = false
    var manDays: Double? = nil
    var dayRate: Double = 0
    var minutes: Int {
        guard let a = actual else { return plannedMinutes }
        return roundTo15 ? Int((Double(a.netMinutes) / 15).rounded()) * 15 : a.netMinutes
    }
    var nightMinutes: Int { min(minutes, actual?.nightMinutes ?? plannedNightMinutes) }
}

struct PaySummary: Equatable {
    var start: Date
    var end: Date
    var days: [PayDay]
    var regularMinutes: Int
    var overtimeMinutes: Int
    var gross: Double
    var net: Double
    var nightMinutes: Int = 0
    var holidayMinutes: Int = 0
    var manDays: Double = 0
    var loggedDays: Int { days.filter { $0.actual != nil }.count }
    var totalMinutes: Int { regularMinutes + overtimeMinutes }
}

enum PayMath {
    static func period(containing date: Date, rules: PayRules, calendar: Calendar = .banli) -> (start: Date, end: Date) {
        let day = calendar.startOfDay(for: date)
        switch rules.period {
        case .weekly:
            let start = calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day
            return (start, calendar.date(byAdding: .day, value: 6, to: start) ?? start)
        case .biweekly:
            let anchor = calendar.startOfDay(for: rules.biweeklyAnchor)
            let diff = calendar.dateComponents([.day], from: anchor, to: day).day ?? 0
            let offset = Int((Double(diff) / 14).rounded(.down)) * 14
            let start = calendar.date(byAdding: .day, value: offset, to: anchor) ?? day
            return (start, calendar.date(byAdding: .day, value: 13, to: start) ?? start)
        case .semimonthly:
            let comps = calendar.dateComponents([.year, .month, .day], from: day)
            let monthStart = calendar.date(from: DateComponents(year: comps.year, month: comps.month, day: 1)) ?? day
            if (comps.day ?? 1) <= 15 {
                return (monthStart, calendar.date(byAdding: .day, value: 14, to: monthStart) ?? monthStart)
            }
            let second = calendar.date(byAdding: .day, value: 15, to: monthStart) ?? monthStart
            let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthStart) ?? monthStart
            return (second, calendar.date(byAdding: .day, value: -1, to: nextMonth) ?? second)
        case .monthly:
            let comps = calendar.dateComponents([.year, .month], from: day)
            let monthStart = calendar.date(from: DateComponents(year: comps.year, month: comps.month, day: 1)) ?? day
            let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthStart) ?? monthStart
            return (monthStart, calendar.date(byAdding: .day, value: -1, to: nextMonth) ?? monthStart)
        }
    }

    static func split(_ days: [PayDay], rule: OvertimeRule, calendar: Calendar = .banli,
                      minutesOn: ((Date) -> Int)? = nil) -> (regular: Int, overtime: Int) {
        splitByDay(days, rule: rule, calendar: calendar, minutesOn: minutesOn).values
            .reduce((0, 0)) { ($0.0 + $1.regular, $0.1 + $1.overtime) }
    }

    static func splitByDay(_ days: [PayDay], rule: OvertimeRule, calendar: Calendar = .banli,
                           minutesOn: ((Date) -> Int)? = nil) -> [Date: (regular: Int, overtime: Int)] {
        var result: [Date: (regular: Int, overtime: Int)] = [:]
        switch rule {
        case .none:
            for d in days { result[calendar.startOfDay(for: d.date)] = (d.minutes, 0) }
            return result
        case .daily8:
            for d in days { result[calendar.startOfDay(for: d.date)] = (min(d.minutes, 480), max(0, d.minutes - 480)) }
            return result
        case .weekly40:
            var inPeriod: [Date: Int] = [:]
            for d in days { inPeriod[calendar.startOfDay(for: d.date)] = d.minutes }
            var weeks: [Date] = []
            for d in days {
                let wk = calendar.dateInterval(of: .weekOfYear, for: d.date)?.start ?? d.date
                if !weeks.contains(wk) { weeks.append(wk) }
            }
            for wk in weeks {
                var running = 0
                for i in 0..<7 {
                    guard let day = calendar.date(byAdding: .day, value: i, to: wk) else { continue }
                    let key = calendar.startOfDay(for: day)
                    let m = inPeriod[key] ?? minutesOn?(key) ?? 0
                    let regularPart = max(0, min(m, 2400 - running))
                    running += m
                    if inPeriod[key] != nil { result[key] = (regularPart, m - regularPart) }
                }
            }
            return result
        }
    }

    static func weeklyHolidayMinutes(start: Date, end: Date, calendar: Calendar = .banli,
                                     minutesOn: (Date) -> Int) -> Int {
        var total = 0
        var weekStart = calendar.dateInterval(of: .weekOfYear, for: start)?.start ?? start
        while weekStart <= end {
            guard let last = calendar.date(byAdding: .day, value: 6, to: weekStart) else { break }
            if calendar.startOfDay(for: last) >= calendar.startOfDay(for: start) && calendar.startOfDay(for: last) <= end {
                let minutes = (0..<7).reduce(0) { sum, i in
                    sum + (calendar.date(byAdding: .day, value: i, to: weekStart).map { minutesOn(calendar.startOfDay(for: $0)) } ?? 0)
                }
                if minutes >= 900 { total += min(minutes, 2400) / 5 }
            }
            guard let next = calendar.date(byAdding: .day, value: 7, to: weekStart) else { break }
            weekStart = next
        }
        return total
    }

    static func money(byDay: [Date: (regular: Int, overtime: Int)], night: Int, holiday: Int, rules: PayRules,
                      calendar: Calendar = .banli) -> (gross: Double, net: Double) {
        let base = byDay.reduce(0.0) { sum, item in
            sum + (Double(item.value.regular) + Double(item.value.overtime) * rules.overtimeMultiplier) / 60
                * rules.rate(on: item.key, calendar: calendar)
        }
        let gross = base + Double(night) / 60 * rules.nightPremium + Double(holiday) / 60 * rules.hourlyRate
        let rounded = (gross * 100).rounded() / 100
        let net = ((rounded * (1 - rules.taxPercent / 100)) * 100).rounded() / 100
        return (rounded, net)
    }

    static func money(regular: Int, overtime: Int, night: Int = 0, rules: PayRules) -> (gross: Double, net: Double) {
        let gross = (Double(regular) + Double(overtime) * rules.overtimeMultiplier) / 60 * rules.hourlyRate
            + Double(night) / 60 * rules.nightPremium
        let rounded = (gross * 100).rounded() / 100
        let net = ((rounded * (1 - rules.taxPercent / 100)) * 100).rounded() / 100
        return (rounded, net)
    }
}

extension ScheduleData {
    func workLog(on date: Date, calendar: Calendar = .banli) -> WorkLog? {
        workLogs[DayKey.key(for: date, calendar: calendar)]
    }

    mutating func setWorkLog(_ log: WorkLog?, on date: Date, calendar: Calendar = .banli) {
        let key = DayKey.key(for: date, calendar: calendar)
        if let log, !log.segments.isEmpty || log.openStart != nil || log.manDays != nil { workLogs[key] = log } else { workLogs.removeValue(forKey: key) }
    }

    mutating func setManDays(_ value: Double?, on date: Date, calendar: Calendar = .banli) {
        var log = workLog(on: date, calendar: calendar) ?? WorkLog(segments: [])
        log.manDays = value
        if value == nil { log.dayRate = nil }
        setWorkLog(log, on: date, calendar: calendar)
    }

    func openPunchDay(now: Date = Date(), calendar: Calendar = .banli) -> Date? {
        let today = calendar.startOfDay(for: now)
        if workLog(on: today, calendar: calendar)?.openStart != nil { return today }
        if let y = calendar.date(byAdding: .day, value: -1, to: today),
           let start = workLog(on: y, calendar: calendar)?.openStart, Self.minuteOfDay(now, calendar: calendar) < start {
            return y
        }
        return nil
    }

    func forgottenPunch(now: Date = Date(), calendar: Calendar = .banli) -> (day: Date, start: Int)? {
        guard openPunchDay(now: now, calendar: calendar) == nil,
              let y = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)),
              let start = workLog(on: y, calendar: calendar)?.openStart else { return nil }
        return (y, start)
    }

    mutating func punchIn(now: Date = Date(), calendar: Calendar = .banli) {
        guard openPunchDay(now: now, calendar: calendar) == nil else { return }
        for key in workLogs.keys where workLogs[key]?.openStart != nil {
            workLogs[key]?.openStart = nil
            if workLogs[key]?.segments.isEmpty == true { workLogs.removeValue(forKey: key) }
        }
        let day = calendar.startOfDay(for: now)
        var log = workLog(on: day, calendar: calendar) ?? WorkLog(segments: [])
        log.openStart = Self.minuteOfDay(now, calendar: calendar)
        setWorkLog(log, on: day, calendar: calendar)
    }

    mutating func punchOut(now: Date = Date(), calendar: Calendar = .banli) {
        guard let day = openPunchDay(now: now, calendar: calendar),
              var log = workLog(on: day, calendar: calendar), let start = log.openStart else { return }
        let end = Self.minuteOfDay(now, calendar: calendar)
        if end != start { log.segments.append(WorkSegment(start: start, end: end)) }
        log.openStart = nil
        setWorkLog(log, on: day, calendar: calendar)
    }

    static func minuteOfDay(_ date: Date, calendar: Calendar = .banli) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    func plannedLog(on date: Date, calendar: Calendar = .banli) -> WorkLog? {
        guard let t = shift(on: date, calendar: calendar), !t.isOff else { return nil }
        return WorkLog(segments: [WorkSegment(start: t.startMinutes, end: t.endMinutes)], breakMinutes: 0)
    }

    func incomeWallStatus(today: Date = Date(), calendar: Calendar = .banli) -> IncomeWallStatus? {
        let wall = payRules.incomeWall
        guard wall > 0, payRules.hourlyRate > 0 || !payRules.weekdayRates.isEmpty else { return nil }
        let year = calendar.component(.year, from: today)
        let todayStart = calendar.startOfDay(for: today)
        guard var d = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) else { return nil }
        var status = IncomeWallStatus(wall: wall, earned: 0, projected: 0, crossMonth: nil)
        var guardCount = 0
        while calendar.component(.year, from: d) <= year && guardCount < 60 {
            guardCount += 1
            let s = paySummary(containing: d, calendar: calendar)
            if calendar.component(.year, from: s.end) == year {
                status.projected += s.gross
                if s.start <= todayStart { status.earned += s.gross }
                if status.crossMonth == nil && status.projected > wall { status.crossMonth = calendar.component(.month, from: s.end) }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: s.end) else { break }
            d = next
        }
        return status
    }

    func paySummary(containing date: Date, calendar: Calendar = .banli) -> PaySummary {
        let range = PayMath.period(containing: date, rules: payRules, calendar: calendar)
        var days: [PayDay] = []
        var d = range.start
        while d <= range.end {
            let log = workLog(on: d, calendar: calendar)
            days.append(PayDay(date: d, plannedMinutes: shift(on: d, calendar: calendar)?.durationMinutes ?? 0,
                               actual: log?.counted,
                               plannedNightMinutes: plannedLog(on: d, calendar: calendar)?.nightMinutes ?? 0,
                               roundTo15: payRules.roundTo15,
                               manDays: payRules.mandayMode ? log?.manDays : nil,
                               dayRate: log?.dayRate ?? payRules.dayRate))
            guard let next = calendar.date(byAdding: .day, value: 1, to: d) else { break }
            d = next
        }
        let minutesOn: (Date) -> Int = { d in
            workLog(on: d, calendar: calendar)?.counted?.netMinutes ?? shift(on: d, calendar: calendar)?.durationMinutes ?? 0
        }
        let byDay = PayMath.splitByDay(days, rule: payRules.overtime, calendar: calendar, minutesOn: minutesOn)
        let parts = byDay.values.reduce((regular: 0, overtime: 0)) { ($0.regular + $1.regular, $0.overtime + $1.overtime) }
        let night = days.reduce(0) { $0 + $1.nightMinutes }
        let inPeriod = Dictionary(days.map { (calendar.startOfDay(for: $0.date), $0.minutes) }, uniquingKeysWith: { a, _ in a })
        let regularOn: (Date) -> Int = { d in
            if let r = byDay[d]?.regular { return r }
            let m = inPeriod[d] ?? minutesOn(d)
            return payRules.overtime == .daily8 ? min(m, 480) : m
        }
        let holiday = payRules.weeklyHolidayPay
            ? PayMath.weeklyHolidayMinutes(start: range.start, end: range.end, calendar: calendar, minutesOn: regularOn)
            : 0
        var money = PayMath.money(byDay: byDay, night: night, holiday: holiday, rules: payRules, calendar: calendar)
        var manDays = 0.0
        if payRules.mandayMode {
            manDays = days.reduce(0) { $0 + ($1.manDays ?? 0) }
            let gross = (days.reduce(0) { $0 + ($1.manDays ?? 0) * $1.dayRate } * 100).rounded() / 100
            money = (gross, ((gross * (1 - payRules.taxPercent / 100)) * 100).rounded() / 100)
        }
        return PaySummary(start: range.start, end: range.end, days: days, regularMinutes: parts.regular,
                          overtimeMinutes: parts.overtime, gross: money.gross, net: money.net, nightMinutes: night,
                          holidayMinutes: holiday, manDays: manDays)
    }
}

enum WorkExport {
    static func hhmm(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }

    static func manDays(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2))) }

    static func csv(_ s: PaySummary, calendar: Calendar = .banli) -> String {
        if s.days.contains(where: { $0.manDays != nil }) {
            var lines = ["date,man_days,day_rate,amount"]
            for d in s.days {
                guard let m = d.manDays else { continue }
                lines.append("\(DayKey.key(for: d.date, calendar: calendar)),\(m),\(d.dayRate),\(m * d.dayRate)")
            }
            lines.append("total,\(s.manDays),,\(s.gross)")
            return lines.joined(separator: "\n") + "\n"
        }
        var lines = ["date,planned_hours,actual_segments,break_minutes,counted_hours"]
        for d in s.days {
            let segs = d.actual?.segments.map { "\(ShiftType.clock($0.start))-\(ShiftType.clock($0.end))" }.joined(separator: " ") ?? ""
            lines.append("\(DayKey.key(for: d.date, calendar: calendar)),\(hhmm(d.plannedMinutes)),\(segs),\(d.actual?.breakMinutes ?? 0),\(hhmm(d.minutes))")
        }
        lines.append("total,,,regular \(hhmm(s.regularMinutes)) overtime \(hhmm(s.overtimeMinutes)),\(hhmm(s.totalMinutes))")
        return lines.joined(separator: "\n") + "\n"
    }
}
