import 'package:smart_review/smart_review.dart';

/// Records requests instead of showing a prompt.
class FakeLauncher implements ReviewLauncher {
  FakeLauncher({this.available = true, this.fails = false});

  bool available;
  bool fails;
  int requests = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<void> requestReview() async {
    if (fails) throw StateError('platform error');
    requests++;
  }
}

const day = Duration(days: 1);
const hour = Duration(hours: 1);

/// A controller on a fake clock and memory storage, not tracking sessions.
class Harness {
  Harness({ReviewRules? rules, String version = '1.0.0', DateTime? start})
    : clock = FakeClock(start),
      storage = InMemoryReviewStorage(),
      launcher = FakeLauncher() {
    controller = make(rules: rules, version: version);
  }

  final FakeClock clock;
  final InMemoryReviewStorage storage;
  final FakeLauncher launcher;
  late SmartReviewController controller;

  SmartReviewController make({ReviewRules? rules, String version = '1.0.0'}) =>
      SmartReviewController(
        rules: rules,
        storage: storage,
        clock: clock,
        launcher: launcher,
        appVersion: version,
        trackSessions: false,
      );

  /// Simulates an app update or a restart: a new controller on the same
  /// storage, which counts a new session.
  Future<void> relaunch({String version = '1.0.0', ReviewRules? rules}) async {
    controller.dispose();
    controller = make(rules: rules ?? controller.rules, version: version);
    await controller.init();
  }

  /// Opens [n] more sessions.
  Future<void> sessions(int n) async {
    for (var i = 0; i < n; i++) {
      await controller.startSession();
    }
  }

  /// Adds [n] positive events of weight 1.
  Future<void> wins(int n) async {
    for (var i = 0; i < n; i++) {
      await controller.positive('lesson_completed');
    }
  }

  /// Moves past install age, session count and launch grace, and fills the
  /// score: with balanced rules every gate passes afterwards.
  Future<void> makeReady() async {
    clock.advance(const Duration(days: 8));
    await sessions(5);
    clock.advance(const Duration(minutes: 1));
    await wins(5);
  }

  Future<NotYetReason?> ask() async => switch (await controller.maybeAsk()) {
    ReviewRequested() => null,
    ReviewNotYet(:final reason) => reason,
  };
}
