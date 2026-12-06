/// A source of the current time.
///
/// [SmartReview] reads every time through a [Clock], so tests and debug
/// tools can move time forward with a [FakeClock].
abstract interface class Clock {
  /// The current time.
  DateTime now();
}

/// The real clock.
class SystemClock implements Clock {
  /// Creates the real clock.
  const SystemClock();

  @override
  DateTime now() => DateTime.now();
}

/// A clock that only moves when told to, for tests and previews.
///
/// ```dart
/// final clock = FakeClock(DateTime.utc(2026, 1, 1));
/// clock.advance(const Duration(days: 45));
/// ```
class FakeClock implements Clock {
  /// Creates a clock that starts at [start] (default: 1 January 2026, UTC).
  FakeClock([DateTime? start]) : _now = start ?? DateTime.utc(2026);

  DateTime _now;

  @override
  DateTime now() => _now;

  /// Moves the clock forward by [duration].
  void advance(Duration duration) => _now = _now.add(duration);

  /// Sets the clock to [time].
  void set(DateTime time) => _now = time;
}
