import Foundation

/// When to remind the user to clock in and out at work. Pure logic; the notch owns the timer and UI.
public enum PunchClock {
  public enum Shift: String, CaseIterable, Sendable {
    case clockIn = "in"
    case clockOut = "out"
  }

  /// A daily time range in minutes since midnight, local time; `end` is exclusive.
  /// A range whose end is not after its start never matches (no overnight ranges).
  public struct Window: Equatable, Sendable {
    public var start: Int
    public var end: Int

    public init(start: Int, end: Int) {
      self.start = start
      self.end = end
    }

    public func contains(minute: Int) -> Bool { minute >= start && minute < end }
  }

  public struct Schedule: Equatable, Sendable {
    public var clockIn: Window
    public var clockOut: Window
    /// `Calendar` weekday numbers: 1 is Sunday, 7 is Saturday.
    public var workdays: Set<Int>

    public init(clockIn: Window, clockOut: Window, workdays: Set<Int>) {
      self.clockIn = clockIn
      self.clockOut = clockOut
      self.workdays = workdays
    }

    public static let standard = Schedule(clockIn: Window(start: 9 * 60, end: 9 * 60 + 40),
                                          clockOut: Window(start: 18 * 60, end: 20 * 60),
                                          workdays: [2, 3, 4, 5, 6])

    public func window(for shift: Shift) -> Window { shift == .clockIn ? clockIn : clockOut }
  }

  /// The shift to remind about at `date`, or nil: a workday, inside that shift's window, and its
  /// key for that day not in `confirmed`. Clock-in wins if the two windows overlap.
  public static func due(at date: Date, schedule: Schedule, confirmed: Set<String>, calendar: Calendar = .current) -> Shift? {
    guard schedule.workdays.contains(calendar.component(.weekday, from: date)) else { return nil }
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    return Shift.allCases.first { shift in
      schedule.window(for: shift).contains(minute: minute) && !confirmed.contains(key(shift, on: date, calendar: calendar))
    }
  }

  /// Identifies one shift on one local day, e.g. "2026-12-08|in".
  public static func key(_ shift: Shift, on date: Date, calendar: Calendar = .current) -> String {
    let d = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d|%@", d.year ?? 0, d.month ?? 0, d.day ?? 0, shift.rawValue)
  }

  /// "09:40" for 580.
  public static func format(minute: Int) -> String {
    String(format: "%02d:%02d", minute / 60, minute % 60)
  }
}
