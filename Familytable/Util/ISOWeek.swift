import Foundation

/// Eine Kalenderwoche nach ISO 8601 (Montag bis Sonntag).
struct ISOWeek: Hashable, Comparable, Sendable, CustomStringConvertible {
    let year: Int
    let week: Int

    static var calendar: Calendar {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .current
        cal.locale = Locale(identifier: "de_DE")
        return cal
    }

    init(year: Int, week: Int) {
        self.year = year
        self.week = week
    }

    init(containing date: Date, calendar: Calendar = ISOWeek.calendar) {
        let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        self.year = comps.yearForWeekOfYear ?? 1970
        self.week = comps.weekOfYear ?? 1
    }

    /// "2026-W49"
    init?(string: String) {
        let parts = string.split(separator: "-W")
        guard parts.count == 2, let y = Int(parts[0]), let w = Int(parts[1]), (1...53).contains(w) else { return nil }
        self.init(year: y, week: w)
    }

    static var current: ISOWeek { ISOWeek(containing: Date()) }

    var description: String { String(format: "%04d-W%02d", year, week) }

    func monday(calendar: Calendar = ISOWeek.calendar) -> Date {
        var comps = DateComponents()
        comps.yearForWeekOfYear = year
        comps.weekOfYear = week
        comps.weekday = 2
        return calendar.date(from: comps) ?? Date()
    }

    func adding(weeks: Int, calendar: Calendar = ISOWeek.calendar) -> ISOWeek {
        let date = calendar.date(byAdding: .weekOfYear, value: weeks, to: monday(calendar: calendar)) ?? Date()
        return ISOWeek(containing: date, calendar: calendar)
    }

    var next: ISOWeek { adding(weeks: 1) }
    var previous: ISOWeek { adding(weeks: -1) }

    /// "KW 49 · 30.11. – 6.12."
    var title: String {
        let cal = ISOWeek.calendar
        let start = monday(calendar: cal)
        let end = cal.date(byAdding: .day, value: 6, to: start) ?? start
        let f = DateFormatter()
        f.calendar = cal
        f.timeZone = cal.timeZone
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "d.M."
        return "KW \(week) · \(f.string(from: start)) – \(f.string(from: end))"
    }

    static func < (lhs: ISOWeek, rhs: ISOWeek) -> Bool {
        (lhs.year, lhs.week) < (rhs.year, rhs.week)
    }
}

enum DayFormat {
    static let isoDay: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = ISOWeek.calendar.timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// "Montag, 30.11."
    static func title(for isoDate: String) -> String {
        guard let date = isoDay.date(from: isoDate) else { return isoDate }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.timeZone = ISOWeek.calendar.timeZone
        f.dateFormat = "EEEE, d.M."
        return f.string(from: date)
    }

    /// "Montag"
    static func weekday(for isoDate: String) -> String {
        guard let date = isoDay.date(from: isoDate) else { return isoDate }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.timeZone = ISOWeek.calendar.timeZone
        f.dateFormat = "EEEE"
        return f.string(from: date)
    }

    /// "Mo"
    static func weekdayShort(for isoDate: String) -> String {
        guard let date = isoDay.date(from: isoDate) else { return isoDate }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.timeZone = ISOWeek.calendar.timeZone
        f.dateFormat = "EEEEEE"
        return f.string(from: date)
    }

    /// "30.11."
    static func shortDate(for isoDate: String) -> String {
        guard let date = isoDay.date(from: isoDate) else { return isoDate }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.timeZone = ISOWeek.calendar.timeZone
        f.dateFormat = "d.M."
        return f.string(from: date)
    }

    static func isToday(_ isoDate: String) -> Bool {
        isoDay.string(from: Date()) == isoDate
    }

    /// "Fr., 5.12., 18:00"
    static func deadline(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.timeZone = ISOWeek.calendar.timeZone
        f.dateFormat = "EE, d.M., HH:mm"
        return f.string(from: date)
    }
}
