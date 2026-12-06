import 'package:in_app_review/in_app_review.dart';

/// Shows the platform's review prompt.
///
/// The default, [InAppReviewLauncher], uses the in_app_review package.
/// Replace it in tests, or to log requests during development.
abstract interface class ReviewLauncher {
  /// Whether the platform can show a review prompt here.
  Future<bool> isAvailable();

  /// Asks the platform to show the review prompt.
  Future<void> requestReview();
}

/// Shows the native prompt with the in_app_review package:
/// `SKStoreReviewController` on iOS and the Play In-App Review API on
/// Android.
class InAppReviewLauncher implements ReviewLauncher {
  /// Creates the launcher.
  const InAppReviewLauncher();

  @override
  Future<bool> isAvailable() => InAppReview.instance.isAvailable();

  @override
  Future<void> requestReview() => InAppReview.instance.requestReview();
}
