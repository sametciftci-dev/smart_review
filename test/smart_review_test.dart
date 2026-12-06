import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_review/smart_review.dart';

/// Tests the static API with the real defaults: shared_preferences,
/// package_info_plus and in_app_review, with their platform sides mocked.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.britannio.in_app_review');
  late List<String> calls;
  var available = true;

  void mockVersion(String version) => PackageInfo.setMockInitialValues(
    appName: 'Example',
    packageName: 'dev.example',
    version: version,
    buildNumber: '7',
    buildSignature: '',
  );

  setUp(() {
    calls = [];
    available = true;
    SharedPreferences.setMockInitialValues({});
    mockVersion('2.3.0');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return call.method == 'isAvailable' ? available : null;
        });
  });

  tearDown(() {
    SmartReview.debugDispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  final easyRules = ReviewRules(
    scoreThreshold: 2,
    minTimeSinceInstall: Duration.zero,
    minSessions: 1,
    launchGracePeriod: Duration.zero,
  );

  test('needs init first', () {
    expect(SmartReview.isInitialized, isFalse);
    expect(() => SmartReview.controller, throwsStateError);
    expect(() => SmartReview.positive('x'), throwsStateError);
    expect(() => SmartReview.maybeAsk(), throwsStateError);
  });

  test('asks through in_app_review when ready', () async {
    final decisions = <ReviewDecision>[];
    SmartReview.onDecision = decisions.add; // before init
    await SmartReview.init(rules: easyRules, clock: FakeClock());
    expect(SmartReview.isInitialized, isTrue);
    expect(SmartReview.onDecision, isNotNull);
    expect(SmartReview.controller.appVersion, '2.3.0');
    expect(SmartReview.rules, easyRules);

    await SmartReview.positive('lesson_completed');
    expect((await SmartReview.maybeAsk()).isRequested, isFalse);
    expect(calls, isEmpty);

    await SmartReview.positive('lesson_completed', weight: 1);
    final decision = await SmartReview.maybeAsk();
    expect(decision, isA<ReviewRequested>());
    expect(calls, ['isAvailable', 'requestReview']);
    expect(decisions.map((d) => d.isRequested), [false, true]);
    expect(SmartReview.evaluate().reason, NotYetReason.alreadyAskedThisVersion);

    // The state was saved to shared_preferences.
    final saved = await const SharedPreferencesReviewStorage().load();
    expect(saved!.requests.single.appVersion, '2.3.0');
  });

  test('reports an unavailable store without recording', () async {
    available = false;
    await SmartReview.init(rules: easyRules, clock: FakeClock());
    await SmartReview.positive('a', weight: 5);
    final decision = await SmartReview.maybeAsk();
    expect((decision as ReviewNotYet).reason, NotYetReason.unavailable);
    expect(calls, ['isAvailable']);
    expect(SmartReview.controller.state.requests, isEmpty);
  });

  test('negative, block, unblock, rules and reset', () async {
    final clock = FakeClock();
    await SmartReview.init(rules: easyRules, clock: clock);
    await SmartReview.positive('a', weight: 5);
    SmartReview.block('checkout');
    expect(SmartReview.evaluate().reason, NotYetReason.blocked);
    SmartReview.unblock('checkout');
    await SmartReview.negative('payment_failed');
    expect(SmartReview.evaluate().reason, NotYetReason.cooldownAfterNegative);
    SmartReview.rules = easyRules.copyWith(negativeCooldown: Duration.zero);
    expect(SmartReview.evaluate().reason, NotYetReason.notEnoughScore);
    await SmartReview.reset();
    expect(SmartReview.controller.state.recentEvents, isEmpty);
  });

  test('a second init replaces the controller and keeps the state', () async {
    await SmartReview.init(clock: FakeClock());
    final first = SmartReview.controller;
    await SmartReview.positive('a');
    await SmartReview.init(clock: FakeClock(), appVersion: '9.9.9');
    expect(SmartReview.controller, isNot(same(first)));
    expect(SmartReview.controller.appVersion, '9.9.9');
    expect(SmartReview.controller.state.sessionCount, 2);
    expect(SmartReview.controller.state.recentEvents.single.name, 'a');
  });

  test('an empty version is reported as unknown', () async {
    mockVersion('');
    await SmartReview.init();
    expect(SmartReview.controller.appVersion, 'unknown');
  });

  test('the default launcher talks to in_app_review', () async {
    const launcher = InAppReviewLauncher();
    expect(await launcher.isAvailable(), isTrue);
    await launcher.requestReview();
    expect(calls, ['isAvailable', 'requestReview']);
  });
}
