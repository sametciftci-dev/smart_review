import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_review/smart_review.dart';

import 'helpers.dart';

void main() {
  Widget host(Widget child) => Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topCenter,
      child: SizedBox(width: 400, child: SingleChildScrollView(child: child)),
    ),
  );

  testWidgets('shows a message before init', (tester) async {
    await tester.pumpWidget(host(const SmartReviewDebugPanel()));
    expect(find.text('SmartReview is not initialized.'), findsOneWidget);
  });

  testWidgets('shows score, gates and events, and asks on tap', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final h = Harness();
    await h.controller.init();
    h.clock.advance(const Duration(days: 8));
    await h.sessions(5);
    await h.wins(3);
    await h.controller.negative('payment_failed');
    await tester.pumpWidget(
      host(SmartReviewDebugPanel(controller: h.controller)),
    );

    expect(find.text('SmartReview debug'), findsOneWidget);
    expect(find.text('v1.0.0 · 6 sessions'), findsOneWidget);
    expect(find.text('0.00 / 5'), findsOneWidget);
    expect(find.text('Launch grace'), findsOneWidget);
    expect(find.text('After negative'), findsOneWidget);
    expect(find.text('2d'), findsOneWidget); // cooldown remaining
    expect(find.text('30s'), findsOneWidget); // launch grace remaining
    expect(find.text('payment_failed  (negative)'), findsOneWidget);
    expect(find.text('lesson_completed  +1'), findsNWidgets(3));
    expect(find.text('No decision yet'), findsOneWidget);

    // Time passes: the countdown updates on its own.
    h.clock.advance(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('20s'), findsOneWidget);

    await tester.tap(find.text('Ask now'));
    await tester.pump();
    expect(find.text('Last decision: not yet (appLaunch)'), findsOneWidget);

    // Past every gate.
    h.clock.advance(const Duration(days: 3));
    await h.wins(5);
    await tester.pump();
    expect(find.text('5.00 / 5'), findsOneWidget);
    await tester.tap(find.text('Ask now'));
    await tester.pump();
    expect(find.text('Last decision: review requested'), findsOneWidget);
    expect(h.launcher.requests, 1);

    await tester.tap(find.text('Reset'));
    await tester.pump();
    await tester.pump();
    expect(find.text('No decision yet'), findsOneWidget);
    expect(find.text('v1.0.0 · 1 session'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    h.controller.dispose();
  });

  testWidgets('uses the app-wide controller by default', (tester) async {
    final clock = FakeClock();
    await SmartReview.init(
      storage: InMemoryReviewStorage(),
      clock: clock,
      launcher: FakeLauncher(),
      appVersion: '3.0.0',
      trackSessions: false,
    );
    await tester.pumpWidget(host(const SmartReviewDebugPanel()));
    expect(find.text('v3.0.0 · 1 session'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    SmartReview.debugDispose();
  });

  test('labels and durations', () {
    expect(formatDuration(const Duration(days: 2, hours: 3)), '2d 3h');
    expect(formatDuration(const Duration(days: 2)), '2d');
    expect(formatDuration(const Duration(hours: 5, minutes: 7)), '5h 7m');
    expect(formatDuration(const Duration(hours: 5)), '5h');
    expect(formatDuration(const Duration(minutes: 12)), '12m');
    expect(formatDuration(const Duration(seconds: 9)), '9s');
    expect(formatDuration(const Duration(seconds: -3)), '0s');
    for (final reason in NotYetReason.values) {
      expect(gateLabel(reason), isNotEmpty);
    }
  });
}
