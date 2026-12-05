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

    var netMinutes: Int { max(0, segments.reduce(0) { $0 + $1.minutes } - max(0, breakMinutes)) }
    var nightMinutes: Int { segments.reduce(0) { $0 + $1.nightMinutes } }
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

    init() {}

    enum CodingKeys: String, CodingKey { case hourlyRate, overtime, overtimeMultiplier, period, biweeklyAnchor, taxPercent, nightPremium, roundTo15 }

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
    }
}

struct PayDay: Equatable {
    var date: Date
    var plannedMinutes: Int
    var actual: WorkLog?
    var plannedNightMinutes: Int = 0
    var roundTo15: Bool = false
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
        switch rule {
        case .none:
            return (days.reduce(0) { $0 + $1.minutes }, 0)
        case .daily8:
            var r = 0, o = 0
            for d in days { r += min(d.minutes, 480); o += max(0, d.minutes - 480) }
            return (r, o)
        case .weekly40:
            var inPeriod: [Date: Int] = [:]
            for d in days { inPeriod[calendar.startOfDay(for: d.date)] = d.minutes }
            var weeks: [Date] = []
            for d in days {
                let wk = calendar.dateInterval(of: .weekOfYear, for: d.date)?.start ?? d.date
                if !weeks.contains(wk) { weeks.append(wk) }
            }
            var r = 0, o = 0
            for wk in weeks {
                var running = 0
                for i in 0..<7 {
                    guard let day = calendar.date(byAdding: .day, value: i, to: wk) else { continue }
                    let key = calendar.startOfDay(for: day)
                    let m = inPeriod[key] ?? minutesOn?(key) ?? 0
                    let regularPart = max(0, min(m, 2400 - running))
                    running += m
                    if inPeriod[key] != nil { r += regularPart; o += m - regularPart }
                }
            }
            return (r, o)
        }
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
        if let log, !log.segments.isEmpty { workLogs[key] = log } else { workLogs.removeValue(forKey: key) }
    }

    func plannedLog(on date: Date, calendar: Calendar = .banli) -> WorkLog? {
        guard let t = shift(on: date, calendar: calendar), !t.isOff else { return nil }
        return WorkLog(segments: [WorkSegment(start: t.startMinutes, end: t.endMinutes)], breakMinutes: 0)
    }

    func paySummary(containing date: Date, calendar: Calendar = .banli) -> PaySummary {
        let range = PayMath.period(containing: date, rules: payRules, calendar: calendar)
        var days: [PayDay] = []
        var d = range.start
        while d <= range.end {
            days.append(PayDay(date: d, plannedMinutes: shift(on: d, calendar: calendar)?.durationMinutes ?? 0,
                               actual: workLog(on: d, calendar: calendar),
                               plannedNightMinutes: plannedLog(on: d, calendar: calendar)?.nightMinutes ?? 0,
                               roundTo15: payRules.roundTo15))
            guard let next = calendar.date(byAdding: .day, value: 1, to: d) else { break }
            d = next
        }
        let parts = PayMath.split(days, rule: payRules.overtime, calendar: calendar) { d in
            workLog(on: d, calendar: calendar)?.netMinutes ?? shift(on: d, calendar: calendar)?.durationMinutes ?? 0
        }
        let night = days.reduce(0) { $0 + $1.nightMinutes }
        let money = PayMath.money(regular: parts.regular, overtime: parts.overtime, night: night, rules: payRules)
        return PaySummary(start: range.start, end: range.end, days: days, regularMinutes: parts.regular,
                          overtimeMinutes: parts.overtime, gross: money.gross, net: money.net, nightMinutes: night)
    }
}

enum WorkExport {
    static func hhmm(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }

    static func csv(_ s: PaySummary, calendar: Calendar = .banli) -> String {
        var lines = ["date,planned_hours,actual_segments,break_minutes,counted_hours"]
        for d in s.days {
            let segs = d.actual?.segments.map { "\(ShiftType.clock($0.start))-\(ShiftType.clock($0.end))" }.joined(separator: " ") ?? ""
            lines.append("\(DayKey.key(for: d.date, calendar: calendar)),\(hhmm(d.plannedMinutes)),\(segs),\(d.actual?.breakMinutes ?? 0),\(hhmm(d.minutes))")
        }
        lines.append("total,,,regular \(hhmm(s.regularMinutes)) overtime \(hhmm(s.overtimeMinutes)),\(hhmm(s.totalMinutes))")
        return lines.joined(separator: "\n") + "\n"
    }
}
