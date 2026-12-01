/// Which live activity the closed notch shows when several are live. With no pick the caller shows
/// its own first choice. Scrolling makes a pick, which holds whenever that source is live; an urgent
/// source that starts after it (a meeting about to begin) comes forward until it ends or the user
/// scrolls again.
public struct ActivityPick<Source: Hashable>: Equatable {
  /// The source the user scrolled to.
  public private(set) var chosen: Source?
  /// An urgent source that started after the pick.
  public private(set) var interruption: Source?
  private var urgentLive: Set<Source> = []

  public init() {}

  /// What to show among `live` (highest priority first); nil leaves it to the caller's own choice.
  public func source(in live: [Source]) -> Source? {
    if let interruption, live.contains(interruption) { return interruption }
    if let chosen, live.contains(chosen) { return chosen }
    return nil
  }

  /// Moves from `current` to the next (+1) or previous (−1) live source, wrapping around, and makes
  /// it the pick. Does nothing with fewer than two live sources or a `current` that isn't live.
  public mutating func step(_ delta: Int, from current: Source?, in live: [Source]) {
    guard live.count > 1, let current, let index = live.firstIndex(of: current) else { return }
    chosen = live[((index + delta) % live.count + live.count) % live.count]
    interruption = nil
  }

  /// Records which urgent sources are live. One that wasn't before interrupts a pick (with no pick,
  /// the caller's priority order already puts it first); an interruption that has ended is dropped.
  public mutating func update(urgent: Set<Source>, live: [Source]) {
    let started = urgent.subtracting(urgentLive)
    urgentLive = urgent
    if chosen != nil, let first = live.first(where: started.contains) { interruption = first }
    if let current = interruption, !urgent.contains(current) { interruption = nil }
  }
}
