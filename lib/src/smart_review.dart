import 'package:flutter/widgets.dart';

import 'clock.dart';
import 'review_decision.dart';
import 'review_evaluation.dart';
import 'review_launcher.dart';
import 'review_rules.dart';
import 'review_storage.dart';
import 'smart_review_controller.dart';

/// The app-wide review API: one [SmartReviewController] behind static
/// methods.
///
/// ```dart
/// await SmartReview.init(rules: ReviewRules.balanced());
///
/// // After a success moment:
/// await SmartReview.positive('lesson_completed');
/// await SmartReview.maybeAsk(delay: const Duration(seconds: 2));
///
/// // After a bad one:
/// await SmartReview.negative('payment_failed');
/// ```
abstract final class SmartReview {
  static SmartReviewController? _controller;
  static ValueChanged<ReviewDecision>? _onDecision;

  /// The controller behind the static API.
  ///
  /// Throws a [StateError] before [init].
  static SmartReviewController get controller =>
      _controller ??
      (throw StateError(
        'SmartReview is not initialized. Call '
        'SmartReview.init() first.',
      ));

  /// Whether [init] has been called.
  static bool get isInitialized => _controller != null;

  /// Sets up the app-wide controller and starts a session. Call it once,
  /// early, for example in `main` after `WidgetsFlutterBinding
  /// .ensureInitialized()`. Calling it again replaces the controller.
  ///
  /// See [SmartReviewController.new] for the parameters.
  static Future<void> init({
    ReviewRules? rules,
    ReviewStorage? storage,
    Clock? clock,
    ReviewLauncher? launcher,
    String? appVersion,
    bool trackSessions = true,
    Duration sessionTimeout = const Duration(minutes: 30),
  }) async {
    WidgetsFlutterBinding.ensureInitialized();
    _controller?.dispose();
    final controller = SmartReviewController(
      rules: rules,
      storage: storage,
      clock: clock,
      launcher: launcher,
      appVersion: appVersion,
      trackSessions: trackSessions,
      sessionTimeout: sessionTimeout,
    )..onDecision = _onDecision;
    _controller = controller;
    await controller.init();
  }

  /// Called with every decision [maybeAsk] makes, for analytics. Can be set
  /// before [init].
  static ValueChanged<ReviewDecision>? get onDecision => _onDecision;
  static set onDecision(ValueChanged<ReviewDecision>? callback) {
    _onDecision = callback;
    _controller?.onDecision = callback;
  }

  /// The rules in use; see [SmartReviewController.rules].
  static ReviewRules get rules => controller.rules;
  static set rules(ReviewRules value) => controller.rules = value;

  /// Records a success moment; see [SmartReviewController.positive].
  static Future<void> positive(String name, {double? weight}) =>
      controller.positive(name, weight: weight);

  /// Records a bad experience; see [SmartReviewController.negative].
  static Future<void> negative(String name) => controller.negative(name);

  /// Stops requests until [unblock]; see [SmartReviewController.block].
  static void block(String reason) => controller.block(reason);

  /// Removes a blocker; see [SmartReviewController.unblock].
  static void unblock(String reason) => controller.unblock(reason);

  /// Requests a review if every gate passes; see
  /// [SmartReviewController.maybeAsk].
  static Future<ReviewDecision> maybeAsk({Duration delay = Duration.zero}) =>
      controller.maybeAsk(delay: delay);

  /// Every gate's status now; see [SmartReviewController.evaluate].
  static ReviewEvaluation evaluate() => controller.evaluate();

  /// Forgets everything; see [SmartReviewController.reset].
  static Future<void> reset() => controller.reset();

  /// Disposes the controller so [init] can start over. For tests.
  @visibleForTesting
  static void debugDispose() {
    _controller?.dispose();
    _controller = null;
    _onDecision = null;
  }
}
