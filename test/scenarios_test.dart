import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_review/smart_review.dart';

import 'helpers.dart';

void main() {
  late Harness h;

  setUp(() async {
    h = Harness();
    await h.controller.init();
  });

  tearDown(() => h.controller.dispose());

  test('a ready user is asked once, and the request is recorded', () async {
    await h.makeReady();
    expect(h.controller.evaluate().canAsk, isTrue);
    expect(await h.ask(), isNull);
    expect(h.launcher.requests, 1);
    expect(h.controller.state.requests.single.appVersion, '1.0.0');
    // The score starts again after a request.
    expect(h.controller.state.scoreAt(h.clock.now(), Duration.zero), 0);
    expect(h.storage.state, h.controller.state);
  });

  group('launch grace', () {
    test('never asks in the first 30 seconds of a session', () async {
      await h.makeReady();
      await h.controller.startSession();
      h.clock.advance(const Duration(seconds: 10));
      expect(await h.ask(), NotYetReason.appLaunch);
      final gate = h.controller.evaluate()[NotYetReason.appLaunch];
      expect(gate.remaining, const Duration(seconds: 20));
      h.clock.advance(const Duration(seconds: 20));
      expect(await h.ask(), isNull);
    });
  });

  group('install age and sessions', () {
    test('a fresh install waits seven days', () async {
      await h.sessions(5);
      h.clock.advance(const Duration(minutes: 1));
      await h.wins(5);
      expect(await h.ask(), NotYetReason.tooSoonAfterInstall);
      final gate = h.controller.evaluate()[NotYetReason.tooSoonAfterInstall];
      expect(
        gate.remaining,
        const Duration(days: 7) - const Duration(minutes: 1),
      );

      h.clock.advance(const Duration(days: 7));
      await h.wins(5);
      expect(await h.ask(), isNull);
    });

    test('needs five sessions', () async {
      h.clock.advance(const Duration(days: 8));
      await h.sessions(2); // 3 with the one from init
      h.clock.advance(const Duration(minutes: 1));
      await h.wins(5);
      expect(await h.ask(), NotYetReason.notEnoughSessions);
      expect(
        h.controller.evaluate()[NotYetReason.notEnoughSessions].detail,
        '3 of 5 sessions',
      );
      await h.relaunch();
      await h.relaunch();
      h.clock.advance(const Duration(minutes: 1));
      expect(await h.ask(), isNull);
    });
  });

  group('score', () {
    test('needs the threshold', () async {
      h.clock.advance(const Duration(days: 8));
      await h.sessions(5);
      h.clock.advance(const Duration(minutes: 1));
      await h.wins(4);
      expect(await h.ask(), NotYetReason.notEnoughScore);
      await h.wins(1);
      expect(await h.ask(), isNull);
    });

    test('halves every seven days', () async {
      await h.makeReady(); // score 5
      h.clock.advance(const Duration(days: 7));
      expect(h.controller.evaluate().score, closeTo(2.5, 1e-9));
      expect(await h.ask(), NotYetReason.notEnoughScore);
      h.clock.advance(const Duration(days: 7));
      expect(h.controller.evaluate().score, closeTo(1.25, 1e-9));
      // Old wins still count, fading: 1.25 + 4 new ones.
      await h.wins(4);
      expect(h.controller.evaluate().score, closeTo(5.25, 1e-9));
      expect(await h.ask(), isNull);
    });

    test('uses event weights from the rules and explicit weights', () async {
      await h.relaunch(rules: ReviewRules(eventWeights: {'streak': 3}));
      await h.controller.positive('streak');
      await h.controller.positive('other');
      await h.controller.positive('big', weight: 0.5);
      expect(h.controller.evaluate().score, closeTo(4.5, 1e-9));
      expect(h.controller.state.recentEvents.map((e) => e.weight), [3, 1, 0.5]);
      expect(
        () => h.controller.positive('bad', weight: -1),
        throwsArgumentError,
      );
    });
  });

  group('negative events', () {
    test('reset the score and pause for 48 hours', () async {
      await h.makeReady();
      await h.controller.negative('payment_failed');
      expect(h.controller.evaluate().score, 0);

      // Two hours later.
      h.clock.advance(const Duration(hours: 2));
      await h.wins(5);
      expect(await h.ask(), NotYetReason.cooldownAfterNegative);
      final gate = h.controller.evaluate()[NotYetReason.cooldownAfterNegative];
      expect(gate.remaining, const Duration(hours: 46));

      // Wins made during the cooldown still count, but have faded.
      h.clock.advance(const Duration(hours: 46));
      expect(h.controller.evaluate().score, closeTo(4.136, 0.001));
      expect(await h.ask(), NotYetReason.notEnoughScore);
      await h.wins(1);
      expect(await h.ask(), isNull);
    });

    test('a negative event during the delay stops the request', () async {
      await h.makeReady();
      final pending = h.controller.maybeAsk(
        delay: const Duration(milliseconds: 20),
      );
      await h.controller.negative('crash');
      final decision = await pending;
      expect(decision, isA<ReviewNotYet>());
      expect(
        (decision as ReviewNotYet).reason,
        NotYetReason.cooldownAfterNegative,
      );
      expect(h.launcher.requests, 0);
    });

    test('a positive delay asks when nothing changes', () async {
      await h.makeReady();
      final decision = await h.controller.maybeAsk(
        delay: const Duration(milliseconds: 5),
      );
      expect(decision.isRequested, isTrue);
    });
  });

  group('platform limits', () {
    test('once per version, even 45 days later', () async {
      await h.makeReady();
      expect(await h.ask(), isNull);
      h.clock.advance(const Duration(days: 45));
      await h.wins(5);
      expect(await h.ask(), NotYetReason.alreadyAskedThisVersion);
      h.clock.advance(const Duration(days: 60));
      await h.wins(5);
      expect(await h.ask(), NotYetReason.alreadyAskedThisVersion);
    });

    test('a new version still waits 60 days after the last request', () async {
      await h.makeReady();
      expect(await h.ask(), isNull);

      h.clock.advance(const Duration(days: 45));
      await h.relaunch(version: '1.1.0');
      h.clock.advance(const Duration(minutes: 1));
      await h.wins(5);
      expect(await h.ask(), NotYetReason.minIntervalNotPassed);
      expect(
        h.controller.evaluate()[NotYetReason.minIntervalNotPassed].remaining,
        const Duration(days: 15) - const Duration(minutes: 1),
      );

      h.clock.advance(const Duration(days: 15));
      await h.wins(5);
      expect(await h.ask(), isNull);
      expect(h.controller.state.requests.map((r) => r.appVersion), [
        '1.0.0',
        '1.1.0',
      ]);
    });

    test('at most three requests in 365 days', () async {
      await h.makeReady();
      expect(await h.ask(), isNull); // day 8
      for (final version in ['2', '3']) {
        h.clock.advance(const Duration(days: 61));
        await h.relaunch(version: version);
        h.clock.advance(const Duration(minutes: 1));
        await h.wins(5);
        expect(await h.ask(), isNull);
      }
      // Third request was on about day 130. A fourth version, 61 days later:
      h.clock.advance(const Duration(days: 61));
      await h.relaunch(version: '4');
      h.clock.advance(const Duration(minutes: 1));
      await h.wins(5);
      expect(await h.ask(), NotYetReason.yearlyLimitReached);

      final first = h.controller.state.requests.first.at;
      final gate = h.controller.evaluate()[NotYetReason.yearlyLimitReached];
      expect(gate.detail, '3 of 3 in 365 days');
      expect(
        gate.remaining,
        first.add(const Duration(days: 365)).difference(h.clock.now()),
      );

      h.clock.advance(gate.remaining!);
      await h.wins(5);
      expect(await h.ask(), isNull);
      expect(h.launcher.requests, 4);
    });
  });

  group('blockers', () {
    test('block and unblock by name', () async {
      await h.makeReady();
      h.controller.block('checkout');
      h.controller.block('video_call');
      expect(await h.ask(), NotYetReason.blocked);
      expect(
        h.controller.evaluate()[NotYetReason.blocked].detail,
        'blocked by checkout, video_call',
      );
      h.controller.unblock('checkout');
      expect(await h.ask(), NotYetReason.blocked);
      h.controller.unblock('video_call');
      h.controller.unblock('never_added');
      expect(h.controller.blockers, isEmpty);
      expect(await h.ask(), isNull);
    });
  });

  group('platform availability', () {
    test('unavailable platform records nothing', () async {
      await h.makeReady();
      h.launcher.available = false;
      expect(await h.ask(), NotYetReason.unavailable);
      expect(h.controller.state.requests, isEmpty);
      expect(h.controller.evaluate().score, 5);
    });

    test('a platform error is reported as unavailable', () async {
      await h.makeReady();
      h.launcher.fails = true;
      expect(await h.ask(), NotYetReason.unavailable);
      expect(h.controller.state.requests, isEmpty);
    });
  });

  group('decisions', () {
    test('are reported to onDecision and kept as lastDecision', () async {
      final seen = <ReviewDecision>[];
      h.controller.onDecision = seen.add;
      expect(h.controller.lastDecision, isNull);
      await h.ask();
      await h.makeReady();
      await h.ask();
      expect(seen, hasLength(2));
      expect(seen.first, isA<ReviewNotYet>());
      expect(seen.last, isA<ReviewRequested>());
      expect(seen.last.score, 5);
      expect(h.controller.lastDecision, seen.last);
      expect(seen.last.toString(), 'ReviewRequested(score: 5.0)');
      expect(seen.first.toString(), startsWith('ReviewNotYet(appLaunch'));
    });

    test('overlapping calls share one request', () async {
      await h.makeReady();
      final a = h.controller.maybeAsk(delay: const Duration(milliseconds: 5));
      final b = h.controller.maybeAsk();
      expect(identical(a, b), isTrue);
      await Future.wait([a, b]);
      expect(h.launcher.requests, 1);
    });
  });

  group('lifecycle of the controller', () {
    test('state survives a restart and counts a session', () async {
      await h.makeReady();
      final before = h.controller.state;
      await h.relaunch();
      expect(h.controller.state.sessionCount, before.sessionCount + 1);
      expect(h.controller.state.recentEvents, before.recentEvents);
      expect(h.controller.state.installedAt, before.installedAt);
    });

    test('reset starts over as a fresh install', () async {
      await h.makeReady();
      expect(await h.ask(), isNull);
      h.controller.block('checkout');
      await h.controller.reset();
      expect(h.controller.state.sessionCount, 1);
      expect(h.controller.state.requests, isEmpty);
      expect(h.controller.lastDecision, isNull);
      expect(h.controller.blockers, {'checkout'});
      expect(h.storage.state, h.controller.state);
    });

    test('rules can change at run time', () async {
      await h.makeReady();
      h.controller.rules = ReviewRules.conservative();
      expect(await h.ask(), NotYetReason.tooSoonAfterInstall);
      h.controller.rules = ReviewRules.aggressive();
      expect(await h.ask(), isNull);
    });

    test('init is idempotent and needed first', () async {
      final c = h.make();
      expect(() => c.state, throwsStateError);
      expect(c.appVersion, '1.0.0'); // given, so known before init
      expect(c.isInitialized, isFalse);
      final first = c.init();
      expect(c.init(), same(first));
      await first;
      expect(c.isInitialized, isTrue);
      c.dispose();
    });

    test('notifies listeners on changes', () async {
      var count = 0;
      h.controller.addListener(() => count++);
      await h.controller.positive('a');
      h.controller.block('x');
      h.controller.block('x'); // no change
      h.controller.unblock('x');
      await h.ask();
      expect(count, 4);
    });

    test('a failed save does not stop later saves', () async {
      final storage = _FlakyStorage();
      final c = SmartReviewController(
        storage: storage,
        clock: h.clock,
        launcher: h.launcher,
        appVersion: '1',
        trackSessions: false,
      );
      await c.init();
      storage.fail = true;
      await expectLater(c.positive('a'), throwsStateError);
      storage.fail = false;
      await c.positive('b');
      expect(storage.saved.last.recentEvents.last.name, 'b');
      c.dispose();
    });
  });

  testWidgets('counts a session when the app returns after 30 minutes', (
    tester,
  ) async {
    final clock = FakeClock();
    final c = SmartReviewController(
      storage: InMemoryReviewStorage(),
      clock: clock,
      launcher: FakeLauncher(),
      appVersion: '1',
    );
    await c.init();
    expect(c.state.sessionCount, 1);

    Future<void> background(Duration away) async {
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      clock.advance(away);
      for (final s in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pump();
    }

    await background(const Duration(minutes: 5));
    expect(c.state.sessionCount, 1);
    await background(const Duration(minutes: 31));
    expect(c.state.sessionCount, 2);
    expect(c.sessionStartedAt, clock.now());
    c.dispose();
  });
}

class _FlakyStorage implements ReviewStorage {
  bool fail = false;
  final saved = <ReviewState>[];

  @override
  Future<ReviewState?> load() async => null;

  @override
  Future<void> save(ReviewState state) async {
    if (fail) throw StateError('disk full');
    saved.add(state);
  }

  @override
  Future<void> clear() async => saved.clear();
}
