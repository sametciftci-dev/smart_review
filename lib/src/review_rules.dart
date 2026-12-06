import 'package:flutter/foundation.dart';

import 'json.dart';

/// When a review may be requested.
///
/// A request needs enough recent positive signals (the score) and must pass
/// every gate: time since install, session count, quiet time after a
/// negative event, per-version and yearly limits, the minimum interval
/// between requests and a grace period after launch.
///
/// Start from a preset and adjust with [copyWith], or load the rules from
/// remote config with [ReviewRules.fromJson]:
///
/// ```dart
/// final rules = ReviewRules.balanced().copyWith(
///   eventWeights: {'lesson_completed': 1, 'streak_7_days': 3},
/// );
/// ```
@immutable
class ReviewRules {
  /// Creates rules. Every value has a default from [ReviewRules.balanced].
  ///
  /// Throws an [ArgumentError] if a value is out of range.
  ReviewRules({
    Map<String, double> eventWeights = const {},
    this.scoreThreshold = 5,
    this.scoreHalfLife = const Duration(days: 7),
    this.negativeCooldown = const Duration(hours: 48),
    this.minTimeSinceInstall = const Duration(days: 7),
    this.minSessions = 5,
    this.maxRequestsPerVersion = 1,
    this.minTimeBetweenRequests = const Duration(days: 60),
    this.maxRequestsPerYear = 3,
    this.launchGracePeriod = const Duration(seconds: 30),
  }) : eventWeights = Map.unmodifiable(eventWeights) {
    for (final MapEntry(:key, :value) in eventWeights.entries) {
      if (!value.isFinite || value < 0) {
        throw ArgumentError.value(value, 'eventWeights[$key]', 'must be >= 0');
      }
    }
    if (!scoreThreshold.isFinite || scoreThreshold < 0) {
      throw ArgumentError.value(
        scoreThreshold,
        'scoreThreshold',
        'must be >= 0',
      );
    }
    _checkDuration(scoreHalfLife, 'scoreHalfLife');
    _checkDuration(negativeCooldown, 'negativeCooldown');
    _checkDuration(minTimeSinceInstall, 'minTimeSinceInstall');
    _checkDuration(minTimeBetweenRequests, 'minTimeBetweenRequests');
    _checkDuration(launchGracePeriod, 'launchGracePeriod');
    if (minSessions < 0) {
      throw ArgumentError.value(minSessions, 'minSessions', 'must be >= 0');
    }
    if (maxRequestsPerVersion < 1) {
      throw ArgumentError.value(
        maxRequestsPerVersion,
        'maxRequestsPerVersion',
        'must be >= 1',
      );
    }
    if (maxRequestsPerYear < 1) {
      throw ArgumentError.value(
        maxRequestsPerYear,
        'maxRequestsPerYear',
        'must be >= 1',
      );
    }
  }

  /// Waits longer and needs more positive signals: two weeks after install,
  /// ten sessions, a score of 8, three days of quiet after a negative event,
  /// at least 120 days between requests and at most two a year.
  factory ReviewRules.conservative() => ReviewRules(
    scoreThreshold: 8,
    negativeCooldown: const Duration(hours: 72),
    minTimeSinceInstall: const Duration(days: 14),
    minSessions: 10,
    minTimeBetweenRequests: const Duration(days: 120),
    maxRequestsPerYear: 2,
    launchGracePeriod: const Duration(seconds: 60),
  );

  /// The defaults: a week after install, five sessions, a score of 5,
  /// two days of quiet after a negative event, 60 days between requests and
  /// at most three a year.
  factory ReviewRules.balanced() => ReviewRules();

  /// Asks early: three days after install, three sessions, a score of 3 with
  /// a slower 14-day decay and one day of quiet after a negative event. The
  /// platform limits (one per version, 60 days apart, three a year) stay.
  factory ReviewRules.aggressive() => ReviewRules(
    scoreThreshold: 3,
    scoreHalfLife: const Duration(days: 14),
    negativeCooldown: const Duration(hours: 24),
    minTimeSinceInstall: const Duration(days: 3),
    minSessions: 3,
    launchGracePeriod: const Duration(seconds: 15),
  );

  /// Reads rules from JSON, such as a remote config value. Missing keys keep
  /// the value from [base] (default: [ReviewRules.balanced]).
  ///
  /// Durations use the units in their key names, for example
  /// `scoreHalfLifeHours` or `launchGraceSeconds`; see [toJson].
  ///
  /// Throws a [FormatException] for a value of the wrong type and an
  /// [ArgumentError] for one out of range.
  factory ReviewRules.fromJson(Map<String, Object?> json, {ReviewRules? base}) {
    final b = base ?? ReviewRules.balanced();
    // Reads a number of [unit]s, falling back to [fallback].
    Duration read(String key, Duration fallback, Duration unit) {
      final perUnit = unit.inMicroseconds;
      final value = readField<double>(
        json,
        key,
        fallback: fallback.inMicroseconds / perUnit,
      );
      return Duration(microseconds: (value * perUnit).round());
    }

    Duration hours(String key, Duration fallback) =>
        read(key, fallback, const Duration(hours: 1));
    Duration days(String key, Duration fallback) =>
        read(key, fallback, const Duration(days: 1));
    final weights = readField<Map<Object?, Object?>?>(json, 'eventWeights');
    return ReviewRules(
      eventWeights: weights == null
          ? b.eventWeights
          : {
              for (final MapEntry(:key, :value) in weights.entries)
                '$key': switch (value) {
                  final num n => n.toDouble(),
                  _ => throw FormatException(
                    'eventWeights["$key"] must be a number',
                  ),
                },
            },
      scoreThreshold: readField<double>(
        json,
        'scoreThreshold',
        fallback: b.scoreThreshold,
      ),
      scoreHalfLife: hours('scoreHalfLifeHours', b.scoreHalfLife),
      negativeCooldown: hours('negativeCooldownHours', b.negativeCooldown),
      minTimeSinceInstall: days('minDaysSinceInstall', b.minTimeSinceInstall),
      minSessions: readField<int>(json, 'minSessions', fallback: b.minSessions),
      maxRequestsPerVersion: readField<int>(
        json,
        'maxRequestsPerVersion',
        fallback: b.maxRequestsPerVersion,
      ),
      minTimeBetweenRequests: days(
        'minDaysBetweenRequests',
        b.minTimeBetweenRequests,
      ),
      maxRequestsPerYear: readField<int>(
        json,
        'maxRequestsPerYear',
        fallback: b.maxRequestsPerYear,
      ),
      launchGracePeriod: read(
        'launchGraceSeconds',
        b.launchGracePeriod,
        const Duration(seconds: 1),
      ),
    );
  }

  /// [d] in [unit]s, as an int when whole, so JSON stays tidy.
  static num _in(Duration d, Duration unit) {
    final value = d.inMicroseconds / unit.inMicroseconds;
    return value == value.roundToDouble() ? value.round() : value;
  }

  static void _checkDuration(Duration d, String name) {
    if (d.isNegative) {
      throw ArgumentError.value(d, name, 'must not be negative');
    }
  }

  /// Weight of each positive event by name, used when
  /// [SmartReviewController.positive] is called without a weight. Events
  /// not listed weigh 1.
  final Map<String, double> eventWeights;

  /// Score needed before a request. The score is the sum of positive event
  /// weights, each fading with [scoreHalfLife]. It is compared rounded to
  /// two decimals, so five events of weight 1 reach a threshold of 5 and
  /// keep it for a while (about half an hour with a 7-day half-life).
  final double scoreThreshold;

  /// Time after which a positive event counts half as much. [Duration.zero]
  /// turns decay off.
  final Duration scoreHalfLife;

  /// Quiet time after a negative event. A negative event also resets the
  /// score to zero.
  final Duration negativeCooldown;

  /// Minimum time since the first launch with this package.
  final Duration minTimeSinceInstall;

  /// Minimum number of sessions (launches and returns after a break).
  final int minSessions;

  /// Maximum requests in one app version.
  final int maxRequestsPerVersion;

  /// Minimum time between two requests.
  final Duration minTimeBetweenRequests;

  /// Maximum requests in any 365 days. iOS shows the prompt at most three
  /// times a year, so a higher value only wastes chances there.
  final int maxRequestsPerYear;

  /// Time after the app opens during which no request is made.
  final Duration launchGracePeriod;

  /// The weight of a positive event called [name].
  double weightOf(String name) => eventWeights[name] ?? 1;

  /// A copy with the given values replaced.
  ReviewRules copyWith({
    Map<String, double>? eventWeights,
    double? scoreThreshold,
    Duration? scoreHalfLife,
    Duration? negativeCooldown,
    Duration? minTimeSinceInstall,
    int? minSessions,
    int? maxRequestsPerVersion,
    Duration? minTimeBetweenRequests,
    int? maxRequestsPerYear,
    Duration? launchGracePeriod,
  }) => ReviewRules(
    eventWeights: eventWeights ?? this.eventWeights,
    scoreThreshold: scoreThreshold ?? this.scoreThreshold,
    scoreHalfLife: scoreHalfLife ?? this.scoreHalfLife,
    negativeCooldown: negativeCooldown ?? this.negativeCooldown,
    minTimeSinceInstall: minTimeSinceInstall ?? this.minTimeSinceInstall,
    minSessions: minSessions ?? this.minSessions,
    maxRequestsPerVersion: maxRequestsPerVersion ?? this.maxRequestsPerVersion,
    minTimeBetweenRequests:
        minTimeBetweenRequests ?? this.minTimeBetweenRequests,
    maxRequestsPerYear: maxRequestsPerYear ?? this.maxRequestsPerYear,
    launchGracePeriod: launchGracePeriod ?? this.launchGracePeriod,
  );

  /// The rules as JSON, readable by [ReviewRules.fromJson].
  Map<String, Object?> toJson() => {
    'eventWeights': eventWeights,
    'scoreThreshold': scoreThreshold,
    'scoreHalfLifeHours': _in(scoreHalfLife, const Duration(hours: 1)),
    'negativeCooldownHours': _in(negativeCooldown, const Duration(hours: 1)),
    'minDaysSinceInstall': _in(minTimeSinceInstall, const Duration(days: 1)),
    'minSessions': minSessions,
    'maxRequestsPerVersion': maxRequestsPerVersion,
    'minDaysBetweenRequests': _in(
      minTimeBetweenRequests,
      const Duration(days: 1),
    ),
    'maxRequestsPerYear': maxRequestsPerYear,
    'launchGraceSeconds': _in(launchGracePeriod, const Duration(seconds: 1)),
  };

  @override
  bool operator ==(Object other) =>
      other is ReviewRules &&
      mapEquals(other.eventWeights, eventWeights) &&
      other.scoreThreshold == scoreThreshold &&
      other.scoreHalfLife == scoreHalfLife &&
      other.negativeCooldown == negativeCooldown &&
      other.minTimeSinceInstall == minTimeSinceInstall &&
      other.minSessions == minSessions &&
      other.maxRequestsPerVersion == maxRequestsPerVersion &&
      other.minTimeBetweenRequests == minTimeBetweenRequests &&
      other.maxRequestsPerYear == maxRequestsPerYear &&
      other.launchGracePeriod == launchGracePeriod;

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(
      eventWeights.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    scoreThreshold,
    scoreHalfLife,
    negativeCooldown,
    minTimeSinceInstall,
    minSessions,
    maxRequestsPerVersion,
    minTimeBetweenRequests,
    maxRequestsPerYear,
    launchGracePeriod,
  );

  @override
  String toString() => 'ReviewRules(${toJson()})';
}
