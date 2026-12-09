import AltoolsCore
import Foundation

/// The clock-in / clock-out reminder: which shift is due now, and the two clicks that finish it.
/// A finished shift is remembered per day in AppSettings, so a restart doesn't bring it back,
/// and its time goes into the history shown in Settings.
final class PunchClockStore: ObservableObject {
  /// The shift being reminded about; nil when none is due.
  @Published private(set) var due: PunchClock.Shift?
  /// The first click was given; the next one finishes the shift.
  @Published private(set) var awaitingSecondConfirm = false

  func refresh(now: Date = Date()) {
    let settings = AppSettings.shared
    let next = settings.isOn("notch.punch")
      ? PunchClock.due(at: now, schedule: settings.punchSchedule, confirmed: Set(settings.punchConfirmed))
      : nil
    guard next != due else { return }
    due = next
    awaitingSecondConfirm = false
  }

  func confirm() {
    guard let due else { return }
    guard awaitingSecondConfirm else {
      awaitingSecondConfirm = true
      return
    }
    let settings = AppSettings.shared
    let now = Date()
    settings.punchConfirmed = Array((settings.punchConfirmed + [PunchClock.key(due, on: now)]).suffix(20))
    settings.punchLog = Array((settings.punchLog + [PunchClock.Record(shift: due, at: now)]).suffix(AppSettings.punchLogLimit))
    awaitingSecondConfirm = false
    self.due = nil
  }

  func cancelConfirm() { awaitingSecondConfirm = false }

  #if DEBUG
  func loadDemo(_ shift: PunchClock.Shift, secondStep: Bool = false) {
    due = shift
    awaitingSecondConfirm = secondStep
  }
  #endif
}
