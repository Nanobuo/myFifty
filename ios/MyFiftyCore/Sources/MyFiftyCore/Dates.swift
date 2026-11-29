import Foundation

/// Data di calendario senza fuso orario (come `LocalDate`), salvata come "yyyy-MM-dd".
public struct Day: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year; self.month = month; self.day = day
    }

    /// Accetta "2026-11-05" e anche timestamp ISO ("2026-11-05T10:00:00Z").
    public init?(_ text: String) {
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]),
              (1...YearMonth(year: parts[0], month: parts[1]).lengthOfMonth).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    public static func today(calendar: Calendar = .current, now: Date = Date()) -> Day {
        let c = calendar.dateComponents([.year, .month, .day], from: now)
        return Day(year: c.year!, month: c.month!, day: c.day!)
    }

    public var yearMonth: YearMonth { YearMonth(year: year, month: month) }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    public static func < (a: Day, b: Day) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    /// Per i DatePicker di SwiftUI (mezzogiorno locale, evita salti di fuso).
    public func date(calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    public init(date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
    }

    public func adding(days: Int, calendar: Calendar = .current) -> Day {
        Day(date: calendar.date(byAdding: .day, value: days, to: date(calendar: calendar))!, calendar: calendar)
    }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let d = Day(s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Data non valida: \(s)"))
        }
        self = d
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(description)
    }
}

public struct YearMonth: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int

    public init(year: Int, month: Int) {
        // normalizza (es. mese 13 -> gennaio dell'anno dopo)
        let total = year * 12 + (month - 1)
        self.year = Int((Double(total) / 12).rounded(.down))
        self.month = total - self.year * 12 + 1
    }

    public init?(_ text: String) {
        let p = text.split(separator: "-").compactMap { Int($0) }
        guard p.count >= 2, (1...12).contains(p[1]) else { return nil }
        self.init(year: p[0], month: p[1])
    }

    public static func current(calendar: Calendar = .current) -> YearMonth { Day.today(calendar: calendar).yearMonth }

    public func plus(_ months: Int) -> YearMonth { YearMonth(year: year, month: month + months) }
    public func minus(_ months: Int) -> YearMonth { plus(-months) }

    public var lengthOfMonth: Int {
        switch month {
        case 2: return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    public func atDay(_ d: Int) -> Day { Day(year: year, month: month, day: min(max(d, 1), lengthOfMonth)) }
    public var atEndOfMonth: Day { atDay(lengthOfMonth) }

    public var description: String { String(format: "%04d-%02d", year, month) }

    public static func < (a: YearMonth, b: YearMonth) -> Bool { (a.year, a.month) < (b.year, b.month) }

    private static let monthNames = ["gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno", "luglio",
                                     "agosto", "settembre", "ottobre", "novembre", "dicembre"]

    /// "novembre"
    public var monthName: String { Self.monthNames[month - 1] }
    /// "Novembre 2026"
    public var longLabel: String { monthName.capitalized + " \(year)" }
    /// "Nov"
    public var shortLabel: String { String(monthName.prefix(3)).capitalized }
}
