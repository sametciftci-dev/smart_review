import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_review/smart_review.dart';

void main() {
  group('ReviewRules', () {
    test('presets get stricter from aggressive to conservative', () {
      final a = ReviewRules.aggressive();
      final b = ReviewRules.balanced();
      final c = ReviewRules.conservative();
      expect(a.scoreThreshold, lessThan(b.scoreThreshold));
      expect(b.scoreThreshold, lessThan(c.scoreThreshold));
      expect(a.minSessions, lessThan(b.minSessions));
      expect(b.minSessions, lessThan(c.minSessions));
      expect(a.minTimeSinceInstall, lessThan(b.minTimeSinceInstall));
      expect(c.maxRequestsPerYear, lessThanOrEqualTo(3));
      expect(b, ReviewRules());
      expect(b.maxRequestsPerVersion, 1);
      expect(b.minTimeBetweenRequests, const Duration(days: 60));
      expect(b.maxRequestsPerYear, 3);
      expect(b.scoreHalfLife, const Duration(days: 7));
    });

    test('round-trips through JSON', () {
      final rules = ReviewRules.conservative().copyWith(
        eventWeights: {'lesson_completed': 1, 'streak': 2.5},
        scoreHalfLife: const Duration(hours: 36),
        launchGracePeriod: const Duration(milliseconds: 1500),
      );
      final json = jsonDecode(jsonEncode(rules.toJson()));
      final back = ReviewRules.fromJson(json as Map<String, Object?>);
      expect(back, rules);
      expect(back.hashCode, rules.hashCode);
      expect(rules.toJson()['scoreHalfLifeHours'], 36);
      expect(rules.toJson()['launchGraceSeconds'], 1.5);
      expect(rules.toJson()['minDaysSinceInstall'], 14);
      expect(rules.toString(), contains('scoreThreshold'));
    });

    test('partial JSON keeps values from the base', () {
      final rules = ReviewRules.fromJson({
        'scoreThreshold': 4,
        'minDaysBetweenRequests': 90,
        'negativeCooldownHours': 12,
      }, base: ReviewRules.aggressive());
      expect(rules.scoreThreshold, 4);
      expect(rules.minTimeBetweenRequests, const Duration(days: 90));
      expect(rules.negativeCooldown, const Duration(hours: 12));
      expect(rules.minSessions, ReviewRules.aggressive().minSessions);
      expect(ReviewRules.fromJson({}), ReviewRules.balanced());
    });

    test('rejects bad JSON', () {
      expect(
        () => ReviewRules.fromJson({'minSessions': 'five'}),
        throwsFormatException,
      );
      expect(
        () => ReviewRules.fromJson({'minSessions': 2.5}),
        throwsFormatException,
      );
      expect(
        () => ReviewRules.fromJson({
          'eventWeights': {'a': 'heavy'},
        }),
        throwsFormatException,
      );
      expect(
        () => ReviewRules.fromJson({'maxRequestsPerYear': 0}),
        throwsArgumentError,
      );
    });

    test('rejects out-of-range values', () {
      expect(() => ReviewRules(scoreThreshold: -1), throwsArgumentError);
      expect(() => ReviewRules(eventWeights: {'a': -2}), throwsArgumentError);
      expect(
        () => ReviewRules(scoreHalfLife: const Duration(days: -1)),
        throwsArgumentError,
      );
      expect(() => ReviewRules(minSessions: -1), throwsArgumentError);
      expect(() => ReviewRules(maxRequestsPerVersion: 0), throwsArgumentError);
      expect(() => ReviewRules(maxRequestsPerYear: 0), throwsArgumentError);
    });

    test('weights default to 1', () {
      final rules = ReviewRules(eventWeights: {'streak': 3});
      expect(rules.weightOf('streak'), 3);
      expect(rules.weightOf('other'), 1);
      expect(() => rules.eventWeights['x'] = 1, throwsUnsupportedError);
    });
  });

  group('ReviewState', () {
    final t0 = DateTime.utc(2026, 3, 1);

    test('score halves every half-life', () {
      final s = ReviewState(installedAt: t0, score: 8, scoreUpdatedAt: t0);
      const week = Duration(days: 7);
      expect(s.scoreAt(t0, week), 8);
      expect(s.scoreAt(t0.add(week), week), closeTo(4, 1e-12));
      expect(s.scoreAt(t0.add(week * 2), week), closeTo(2, 1e-12));
      expect(
        s.scoreAt(t0.add(const Duration(days: 3, hours: 12)), week),
        closeTo(8 / 1.4142135623730951, 1e-9),
      );
      // No decay with a zero half-life, or before the last update.
      expect(s.scoreAt(t0.add(week * 10), Duration.zero), 8);
      expect(s.scoreAt(t0.subtract(week), week), 8);
      expect(ReviewState(installedAt: t0).scoreAt(t0, week), 0);
    });

    test('keeps the latest 20 events', () {
      var s = ReviewState.fresh(t0);
      for (var i = 0; i < 25; i++) {
        s = s.withEvent(
          ReviewEvent(name: 'e$i', kind: ReviewEventKind.positive, at: t0),
        );
      }
      expect(s.recentEvents, hasLength(ReviewState.maxRecentEvents));
      expect(s.recentEvents.first.name, 'e5');
      expect(s.recentEvents.last.name, 'e24');
    });

    test('round-trips through JSON', () {
      final s = ReviewState(
        installedAt: DateTime(2026, 1, 2, 3, 4),
        sessionCount: 7,
        score: 3.25,
        scoreUpdatedAt: t0,
        lastNegativeAt: t0.add(const Duration(hours: 1)),
        requests: [ReviewRequestRecord(at: t0, appVersion: '2.0.0')],
        recentEvents: [
          ReviewEvent(
            name: 'lesson',
            kind: ReviewEventKind.positive,
            at: t0,
            weight: 1.5,
          ),
          ReviewEvent(name: 'crash', kind: ReviewEventKind.negative, at: t0),
        ],
      );
      final json = jsonDecode(jsonEncode(s.toJson())) as Map<String, Object?>;
      final back = ReviewState.fromJson(json);
      expect(back, s);
      expect(back.hashCode, s.hashCode);
      expect(back.installedAt.isUtc, isTrue);
      expect(back.lastRequest!.appVersion, '2.0.0');
      expect(s.toString(), contains('sessionCount'));
      expect(s.recentEvents.first.toString(), contains('positive lesson'));
    });

    test('reads a minimal state and rejects a broken one', () {
      final s = ReviewState.fromJson({'installedAt': '2026-01-01T00:00:00Z'});
      expect(s.sessionCount, 0);
      expect(s.lastRequest, isNull);
      expect(() => ReviewState.fromJson({}), throwsFormatException);
      expect(
        () => ReviewState.fromJson({
          'installedAt': '2026-01-01T00:00:00Z',
          'requests': [1],
        }),
        throwsFormatException,
      );
    });

    test('lists are unmodifiable', () {
      final s = ReviewState.fresh(t0);
      expect(
        () => s.requests.add(ReviewRequestRecord(at: t0, appVersion: '1')),
        throwsUnsupportedError,
      );
    });
  });

  group('ReviewEvaluation', () {
    test('lists every gate in order with details', () {
      final now = DateTime.utc(2026, 1, 3);
      final e = ReviewEvaluation.of(
        state: ReviewState(installedAt: DateTime.utc(2026), sessionCount: 2),
        rules: ReviewRules.balanced(),
        now: now,
        appVersion: '1.0.0',
        sessionStartedAt: now,
      );
      expect(e.gates.map((g) => g.gate), [
        NotYetReason.blocked,
        NotYetReason.appLaunch,
        NotYetReason.cooldownAfterNegative,
        NotYetReason.tooSoonAfterInstall,
        NotYetReason.notEnoughSessions,
        NotYetReason.alreadyAskedThisVersion,
        NotYetReason.minIntervalNotPassed,
        NotYetReason.yearlyLimitReached,
        NotYetReason.notEnoughScore,
      ]);
      expect(e.reason, NotYetReason.appLaunch);
      expect(e.canAsk, isFalse);
      expect(
        e[NotYetReason.appLaunch].detail,
        '30 seconds after the app opens',
      );
      expect(
        e[NotYetReason.tooSoonAfterInstall].remaining,
        const Duration(days: 5),
      );
      expect(
        e[NotYetReason.tooSoonAfterInstall].detail,
        '7 days after install',
      );
      expect(e[NotYetReason.cooldownAfterNegative].detail, 'no negative event');
      expect(e[NotYetReason.minIntervalNotPassed].detail, 'never asked');
      expect(
        e[NotYetReason.alreadyAskedThisVersion].detail,
        '0 of 1 in version 1.0.0',
      );
      expect(e[NotYetReason.yearlyLimitReached].detail, '0 of 3 in 365 days');
      expect(e[NotYetReason.notEnoughScore].detail, 'score 0.00 of 5');
      expect(e.toString(), contains('waiting: appLaunch'));
      expect(e[NotYetReason.blocked].toString(), contains('blocked: passed'));
      expect(e[NotYetReason.blocked], e.gates.first);
      expect(e[NotYetReason.blocked].hashCode, e.gates.first.hashCode);
    });

    test('describes durations in readable units', () {
      final now = DateTime.utc(2026);
      final rules = ReviewRules(
        negativeCooldown: const Duration(minutes: 90),
        launchGracePeriod: const Duration(minutes: 2),
        minTimeBetweenRequests: const Duration(hours: 1),
      );
      final e = ReviewEvaluation.of(
        state: ReviewState(
          installedAt: now,
          lastNegativeAt: now,
          requests: [ReviewRequestRecord(at: now, appVersion: '0')],
        ),
        rules: rules,
        now: now,
        appVersion: '1',
        sessionStartedAt: now,
      );
      expect(
        e[NotYetReason.cooldownAfterNegative].detail,
        '90 minutes after a negative event',
      );
      expect(e[NotYetReason.appLaunch].detail, '2 minutes after the app opens');
      expect(
        e[NotYetReason.minIntervalNotPassed].detail,
        '1 hour between requests',
      );
      final ready = ReviewEvaluation.of(
        state: ReviewState(installedAt: now, sessionCount: 9, score: 5),
        rules: ReviewRules(
          minTimeSinceInstall: Duration.zero,
          launchGracePeriod: const Duration(seconds: 1),
        ),
        now: now,
        appVersion: '1',
      );
      expect(ready.canAsk, isTrue);
      expect(ready.reason, isNull);
      expect(ready.toString(), contains('ready'));
      expect(
        ready[NotYetReason.tooSoonAfterInstall].detail,
        '0 seconds after install',
      );
    });
  });

  group('ReviewDecision', () {
    test('compares by value', () {
      final t = DateTime.utc(2026);
      expect(
        ReviewRequested(score: 1, at: t),
        ReviewRequested(score: 1, at: t),
      );
      expect(
        ReviewRequested(score: 1, at: t).hashCode,
        ReviewRequested(score: 1, at: t).hashCode,
      );
      final a = ReviewNotYet(NotYetReason.blocked, score: 0, at: t);
      expect(a, ReviewNotYet(NotYetReason.blocked, score: 0, at: t));
      expect(a, isNot(ReviewNotYet(NotYetReason.appLaunch, score: 0, at: t)));
      expect(
        a.hashCode,
        ReviewNotYet(NotYetReason.blocked, score: 0, at: t).hashCode,
      );
      expect(a.isRequested, isFalse);
    });
  });

  group('FakeClock', () {
    test('moves only when told', () {
      final clock = FakeClock(DateTime.utc(2026, 5, 1));
      clock.advance(const Duration(days: 45));
      expect(clock.now(), DateTime.utc(2026, 6, 15));
      clock.set(DateTime.utc(2030));
      expect(clock.now(), DateTime.utc(2030));
      expect(FakeClock().now(), DateTime.utc(2026));
      final real = const SystemClock().now();
      expect(DateTime.now().difference(real).inSeconds, lessThan(5));
    });
  });
}
