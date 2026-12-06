import 'package:flutter/foundation.dart';

/// Why a review was not requested. Also names the gates in a
/// [ReviewEvaluation], in the order they are checked.
enum NotYetReason {
  /// A screen called [SmartReviewController.block], for example checkout.
  blocked,

  /// The app opened less than [ReviewRules.launchGracePeriod] ago.
  appLaunch,

  /// A negative event happened less than [ReviewRules.negativeCooldown] ago.
  cooldownAfterNegative,

  /// Less than [ReviewRules.minTimeSinceInstall] since the first launch.
  tooSoonAfterInstall,

  /// Fewer than [ReviewRules.minSessions] sessions.
  notEnoughSessions,

  /// [ReviewRules.maxRequestsPerVersion] requests were already made in this
  /// app version.
  alreadyAskedThisVersion,

  /// Less than [ReviewRules.minTimeBetweenRequests] since the last request.
  minIntervalNotPassed,

  /// [ReviewRules.maxRequestsPerYear] requests in the last 365 days.
  yearlyLimitReached,

  /// The score is below [ReviewRules.scoreThreshold].
  notEnoughScore,

  /// Every gate passed, but the platform cannot show a review prompt here
  /// (for example no Play Store, or a web build). Nothing was recorded.
  unavailable,
}

/// The outcome of [SmartReviewController.maybeAsk].
///
/// ```dart
/// switch (await SmartReview.maybeAsk()) {
///   case ReviewRequested():
///     analytics.log('review_requested');
///   case ReviewNotYet(:final reason):
///     debugPrint('not yet: ${reason.name}');
/// }
/// ```
@immutable
sealed class ReviewDecision {
  const ReviewDecision({required this.score, required this.at});

  /// The score when the decision was made.
  final double score;

  /// When the decision was made.
  final DateTime at;

  /// Whether a review was requested.
  bool get isRequested => this is ReviewRequested;
}

/// A review prompt was requested from the platform.
///
/// The platform decides whether it is actually shown; see the README's
/// "Platform facts".
final class ReviewRequested extends ReviewDecision {
  /// Creates the decision.
  const ReviewRequested({required super.score, required super.at});

  @override
  bool operator ==(Object other) =>
      other is ReviewRequested && other.score == score && other.at == at;

  @override
  int get hashCode => Object.hash(score, at);

  @override
  String toString() => 'ReviewRequested(score: $score)';
}

/// No review was requested, because of [reason].
final class ReviewNotYet extends ReviewDecision {
  /// Creates the decision.
  const ReviewNotYet(this.reason, {required super.score, required super.at});

  /// The first gate that did not pass.
  final NotYetReason reason;

  @override
  bool operator ==(Object other) =>
      other is ReviewNotYet &&
      other.reason == reason &&
      other.score == score &&
      other.at == at;

  @override
  int get hashCode => Object.hash(reason, score, at);

  @override
  String toString() => 'ReviewNotYet(${reason.name}, score: $score)';
}
