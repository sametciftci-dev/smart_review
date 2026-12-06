/// Ask for an in-app store review at the right moment.
///
/// Record success moments with [SmartReview.positive] and bad experiences
/// with [SmartReview.negative], then call [SmartReview.maybeAsk]. A request
/// is made only when the score is high enough and every gate in
/// [ReviewRules] passes. The prompt itself comes from the in_app_review
/// package.
library;

export 'src/clock.dart';
export 'src/debug_panel.dart';
export 'src/review_decision.dart';
export 'src/review_evaluation.dart';
export 'src/review_event.dart';
export 'src/review_launcher.dart';
export 'src/review_rules.dart';
export 'src/review_state.dart';
export 'src/review_storage.dart';
export 'src/smart_review.dart';
export 'src/smart_review_controller.dart';
