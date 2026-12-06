import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'review_decision.dart';
import 'review_rules.dart';
import 'review_state.dart';

/// The status of one gate in a [ReviewEvaluation].
@immutable
class GateStatus {
  /// Creates a status.
  const GateStatus({
    required this.gate,
    required this.passed,
    required this.detail,
    this.remaining,
  });

  /// The gate, named by the reason it gives when it does not pass.
  final NotYetReason gate;

  /// Whether the gate is open.
  final bool passed;

  /// A short, human-readable description, such as "3 of 5 sessions".
  final String detail;

  /// For a closed gate that opens with time, how long until it opens.
  final Duration? remaining;

  @override
  bool operator ==(Object other) =>
      other is GateStatus &&
      other.gate == gate &&
      other.passed == passed &&
      other.detail == detail &&
      other.remaining == remaining;

  @override
  int get hashCode => Object.hash(gate, passed, detail, remaining);

  @override
  String toString() =>
      'GateStatus(${gate.name}: ${passed ? 'passed' : 'waiting'}, $detail)';
}

/// Every gate's status at one moment. [SmartReviewController.evaluate]
/// makes one; the debug panel shows it.
@immutable
class ReviewEvaluation {
  /// Creates an evaluation from its parts.
  ReviewEvaluation({
    required this.score,
    required this.threshold,
    required List<GateStatus> gates,
  }) : gates = List.unmodifiable(gates);

  /// Checks [state] against [rules] at [now].
  ///
  /// - [appVersion]: the running version, for the per-version limit.
  /// - [sessionStartedAt]: when the app last opened, for the launch grace
  ///   period. `null` skips that gate.
  /// - [blockers]: names passed to [SmartReviewController.block].
  factory ReviewEvaluation.of({
    required ReviewState state,
    required ReviewRules rules,
    required DateTime now,
    required String appVersion,
    DateTime? sessionStartedAt,
    Set<String> blockers = const {},
  }) {
    final t = now.toUtc();
    final score = state.scoreAt(t, rules.scoreHalfLife);

    GateStatus timeGate(NotYetReason gate, DateTime? opensAt, String what) {
      final left = opensAt?.difference(t);
      final passed = left == null || left <= Duration.zero;
      return GateStatus(
        gate: gate,
        passed: passed,
        detail: what,
        remaining: passed ? null : left,
      );
    }

    final lastNegative = state.lastNegativeAt;
    final lastRequest = state.lastRequest;
    final inVersion = state.requests
        .where((r) => r.appVersion == appVersion)
        .length;
    final yearAgo = t.subtract(_year);
    final inYear = [
      for (final r in state.requests)
        if (r.at.isAfter(yearAgo)) r,
    ];

    return ReviewEvaluation(
      score: score,
      threshold: rules.scoreThreshold,
      gates: [
        GateStatus(
          gate: NotYetReason.blocked,
          passed: blockers.isEmpty,
          detail: blockers.isEmpty
              ? 'no screen is blocking'
              : 'blocked by ${(blockers.toList()..sort()).join(', ')}',
        ),
        timeGate(
          NotYetReason.appLaunch,
          sessionStartedAt?.toUtc().add(rules.launchGracePeriod),
          '${_describe(rules.launchGracePeriod)} after the app opens',
        ),
        timeGate(
          NotYetReason.cooldownAfterNegative,
          lastNegative?.add(rules.negativeCooldown),
          lastNegative == null
              ? 'no negative event'
              : '${_describe(rules.negativeCooldown)} after a negative event',
        ),
        timeGate(
          NotYetReason.tooSoonAfterInstall,
          state.installedAt.add(rules.minTimeSinceInstall),
          '${_describe(rules.minTimeSinceInstall)} after install',
        ),
        GateStatus(
          gate: NotYetReason.notEnoughSessions,
          passed: state.sessionCount >= rules.minSessions,
          detail: '${state.sessionCount} of ${rules.minSessions} sessions',
        ),
        GateStatus(
          gate: NotYetReason.alreadyAskedThisVersion,
          passed: inVersion < rules.maxRequestsPerVersion,
          detail:
              '$inVersion of ${rules.maxRequestsPerVersion} in version '
              '$appVersion',
        ),
        timeGate(
          NotYetReason.minIntervalNotPassed,
          lastRequest?.at.add(rules.minTimeBetweenRequests),
          lastRequest == null
              ? 'never asked'
              : '${_describe(rules.minTimeBetweenRequests)} between requests',
        ),
        inYear.length < rules.maxRequestsPerYear
            ? GateStatus(
                gate: NotYetReason.yearlyLimitReached,
                passed: true,
                detail:
                    '${inYear.length} of ${rules.maxRequestsPerYear} in 365 '
                    'days',
              )
            : timeGate(
                NotYetReason.yearlyLimitReached,
                // A slot frees up when enough old requests leave the window.
                inYear[inYear.length - rules.maxRequestsPerYear].at.add(_year),
                '${inYear.length} of ${rules.maxRequestsPerYear} in 365 days',
              ),
        GateStatus(
          gate: NotYetReason.notEnoughScore,
          // Compared at two decimals, as shown, so a score that just
          // reached the threshold is not lost to a few seconds of decay.
          passed: (score * 100).round() / 100 >= rules.scoreThreshold,
          detail:
              'score ${score.toStringAsFixed(2)} of '
              '${_number(rules.scoreThreshold)}',
        ),
      ],
    );
  }

  static const _year = Duration(days: 365);

  /// The decayed score.
  final double score;

  /// The score needed.
  final double threshold;

  /// Every gate, in the order they are checked.
  final List<GateStatus> gates;

  /// Whether every gate passed.
  bool get canAsk => gates.every((g) => g.passed);

  /// The first gate that did not pass, or `null` if all passed.
  NotYetReason? get reason {
    for (final g in gates) {
      if (!g.passed) return g.gate;
    }
    return null;
  }

  /// The status of [gate].
  GateStatus operator [](NotYetReason gate) =>
      gates.firstWhere((g) => g.gate == gate);

  @override
  String toString() =>
      'ReviewEvaluation(score: ${score.toStringAsFixed(2)}, '
      '${reason == null ? 'ready' : 'waiting: ${reason!.name}'})';
}

String _number(double x) =>
    x == x.roundToDouble() ? x.round().toString() : x.toString();

/// "2 days", "48 hours", "30 seconds".
String _describe(Duration d) {
  String unit(int n, String name) => '$n $name${n == 1 ? '' : 's'}';
  if (d.inSeconds % 86400 == 0 && d.inDays > 0) return unit(d.inDays, 'day');
  if (d.inSeconds % 3600 == 0 && d.inHours > 0) return unit(d.inHours, 'hour');
  if (d.inSeconds % 60 == 0 && d.inMinutes > 0) {
    return unit(d.inMinutes, 'minute');
  }
  return unit(math.max(0, d.inSeconds), 'second');
}
