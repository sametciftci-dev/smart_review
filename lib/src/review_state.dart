import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'json.dart';
import 'review_event.dart';

/// A review request made in the past.
@immutable
class ReviewRequestRecord {
  /// Creates a record.
  ReviewRequestRecord({required DateTime at, required this.appVersion})
    : at = at.toUtc();

  /// Reads a record from [toJson] output.
  factory ReviewRequestRecord.fromJson(Map<String, Object?> json) =>
      ReviewRequestRecord(
        at: readTime(json, 'at'),
        appVersion: readField<String>(json, 'appVersion'),
      );

  /// When the request was made (UTC).
  final DateTime at;

  /// The app version at the time.
  final String appVersion;

  /// The record as JSON.
  Map<String, Object?> toJson() => {
    'at': at.toIso8601String(),
    'appVersion': appVersion,
  };

  @override
  bool operator ==(Object other) =>
      other is ReviewRequestRecord &&
      other.at == at &&
      other.appVersion == appVersion;

  @override
  int get hashCode => Object.hash(at, appVersion);
}

/// Everything [SmartReview] remembers between launches. Immutable.
///
/// Stored on the device only, through a [ReviewStorage]. It holds no
/// personal data: dates, counts, the event names the app chose and the app
/// versions in which a review was requested.
@immutable
class ReviewState {
  /// Creates a state.
  ReviewState({
    required DateTime installedAt,
    this.sessionCount = 0,
    this.score = 0,
    DateTime? scoreUpdatedAt,
    DateTime? lastNegativeAt,
    List<ReviewRequestRecord> requests = const [],
    List<ReviewEvent> recentEvents = const [],
  }) : installedAt = installedAt.toUtc(),
       scoreUpdatedAt = scoreUpdatedAt?.toUtc(),
       lastNegativeAt = lastNegativeAt?.toUtc(),
       requests = List.unmodifiable(requests),
       recentEvents = List.unmodifiable(recentEvents);

  /// The state of a fresh install at [now].
  factory ReviewState.fresh(DateTime now) => ReviewState(installedAt: now);

  /// Reads a state from [toJson] output.
  ///
  /// Throws a [FormatException] if [json] is not a valid state.
  factory ReviewState.fromJson(Map<String, Object?> json) => ReviewState(
    installedAt: readTime(json, 'installedAt'),
    sessionCount: readField<int>(json, 'sessionCount', fallback: 0),
    score: readField<double>(json, 'score', fallback: 0),
    scoreUpdatedAt: readOptionalTime(json, 'scoreUpdatedAt'),
    lastNegativeAt: readOptionalTime(json, 'lastNegativeAt'),
    requests: [
      for (final r in readObjects(json, 'requests'))
        ReviewRequestRecord.fromJson(r),
    ],
    recentEvents: [
      for (final e in readObjects(json, 'recentEvents'))
        ReviewEvent.fromJson(e),
    ],
  );

  /// How many events [recentEvents] keeps.
  static const maxRecentEvents = 20;

  /// When the app first ran with this package (UTC).
  final DateTime installedAt;

  /// Number of sessions so far.
  final int sessionCount;

  /// The score as of [scoreUpdatedAt], before decay since then.
  final double score;

  /// When [score] was last changed.
  final DateTime? scoreUpdatedAt;

  /// When the last negative event happened.
  final DateTime? lastNegativeAt;

  /// Past review requests, oldest first.
  final List<ReviewRequestRecord> requests;

  /// The latest events, oldest first, at most [maxRecentEvents].
  final List<ReviewEvent> recentEvents;

  /// The score at [now], after halving every [halfLife] since
  /// [scoreUpdatedAt]. A zero [halfLife] means no decay.
  double scoreAt(DateTime now, Duration halfLife) {
    final since = scoreUpdatedAt;
    if (since == null || score == 0 || halfLife == Duration.zero) return score;
    final elapsed = now.difference(since).inMicroseconds;
    if (elapsed <= 0) return score;
    return score * math.pow(0.5, elapsed / halfLife.inMicroseconds);
  }

  /// The most recent request, or `null`.
  ReviewRequestRecord? get lastRequest =>
      requests.isEmpty ? null : requests.last;

  /// A copy with [event] added to [recentEvents].
  ReviewState withEvent(ReviewEvent event) => copyWith(
    recentEvents: [
      ...recentEvents.skip(
        math.max(0, recentEvents.length + 1 - maxRecentEvents),
      ),
      event,
    ],
  );

  /// A copy with the given values replaced.
  ReviewState copyWith({
    DateTime? installedAt,
    int? sessionCount,
    double? score,
    DateTime? scoreUpdatedAt,
    DateTime? lastNegativeAt,
    List<ReviewRequestRecord>? requests,
    List<ReviewEvent>? recentEvents,
  }) => ReviewState(
    installedAt: installedAt ?? this.installedAt,
    sessionCount: sessionCount ?? this.sessionCount,
    score: score ?? this.score,
    scoreUpdatedAt: scoreUpdatedAt ?? this.scoreUpdatedAt,
    lastNegativeAt: lastNegativeAt ?? this.lastNegativeAt,
    requests: requests ?? this.requests,
    recentEvents: recentEvents ?? this.recentEvents,
  );

  /// The state as JSON.
  Map<String, Object?> toJson() => {
    'installedAt': installedAt.toIso8601String(),
    'sessionCount': sessionCount,
    'score': score,
    'scoreUpdatedAt': scoreUpdatedAt?.toIso8601String(),
    'lastNegativeAt': lastNegativeAt?.toIso8601String(),
    'requests': [for (final r in requests) r.toJson()],
    'recentEvents': [for (final e in recentEvents) e.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is ReviewState &&
      other.installedAt == installedAt &&
      other.sessionCount == sessionCount &&
      other.score == score &&
      other.scoreUpdatedAt == scoreUpdatedAt &&
      other.lastNegativeAt == lastNegativeAt &&
      listEquals(other.requests, requests) &&
      listEquals(other.recentEvents, recentEvents);

  @override
  int get hashCode => Object.hash(
    installedAt,
    sessionCount,
    score,
    scoreUpdatedAt,
    lastNegativeAt,
    Object.hashAll(requests),
    Object.hashAll(recentEvents),
  );

  @override
  String toString() => 'ReviewState(${toJson()})';
}
