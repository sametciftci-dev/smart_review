import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'clock.dart';
import 'review_decision.dart';
import 'review_evaluation.dart';
import 'review_event.dart';
import 'review_launcher.dart';
import 'review_rules.dart';
import 'review_state.dart';
import 'review_storage.dart';

/// Decides when to ask for a store review, and asks.
///
/// Most apps use the static [SmartReview] API, which holds one controller.
/// Create a controller yourself for dependency injection or tests.
///
/// Call [init] once before anything else. The controller notifies its
/// listeners whenever the state, the blockers or the last decision change.
class SmartReviewController extends ChangeNotifier {
  /// Creates a controller. Nothing is loaded until [init].
  ///
  /// - [rules]: when to ask; default [ReviewRules.balanced].
  /// - [storage]: where to keep the state; default
  ///   [SharedPreferencesReviewStorage].
  /// - [clock]: the time source; default [SystemClock].
  /// - [launcher]: shows the prompt; default [InAppReviewLauncher].
  /// - [appVersion]: the app version for the per-version limit; by default
  ///   read with package_info_plus.
  /// - [trackSessions]: count sessions from the app lifecycle. Turn it off to
  ///   call [startSession] yourself.
  /// - [sessionTimeout]: time in the background after which a return counts
  ///   as a new session.
  SmartReviewController({
    ReviewRules? rules,
    ReviewStorage? storage,
    Clock? clock,
    ReviewLauncher? launcher,
    String? appVersion,
    this.trackSessions = true,
    this.sessionTimeout = const Duration(minutes: 30),
  }) : _rules = rules ?? ReviewRules.balanced(),
       storage = storage ?? const SharedPreferencesReviewStorage(),
       clock = clock ?? const SystemClock(),
       launcher = launcher ?? const InAppReviewLauncher(),
       _appVersion = appVersion;

  /// Where the state is kept.
  final ReviewStorage storage;

  /// The time source.
  final Clock clock;

  /// Shows the platform prompt.
  final ReviewLauncher launcher;

  /// Whether sessions are counted from the app lifecycle.
  final bool trackSessions;

  /// Time in the background after which a return counts as a new session.
  final Duration sessionTimeout;

  /// Called with every decision [maybeAsk] makes, for analytics.
  ValueChanged<ReviewDecision>? onDecision;

  ReviewRules _rules;
  String? _appVersion;
  ReviewState? _state;
  DateTime? _sessionStartedAt;
  DateTime? _hiddenAt;
  AppLifecycleListener? _lifecycle;
  final _blockers = <String>{};
  ReviewDecision? _lastDecision;
  Future<ReviewDecision>? _asking;
  Future<void>? _saving;
  Future<void>? _initializing;

  /// The rules in use. Setting them, for example from remote config, takes
  /// effect at once.
  ReviewRules get rules => _rules;
  set rules(ReviewRules value) {
    _rules = value;
    notifyListeners();
  }

  /// Whether [init] has finished.
  bool get isInitialized => _state != null;

  /// The saved state.
  ReviewState get state => _state ?? (throw _notInitialized());

  /// The app version used for the per-version limit.
  String get appVersion => _appVersion ?? (throw _notInitialized());

  /// When the current session started.
  DateTime? get sessionStartedAt => _sessionStartedAt;

  /// The active blockers, set with [block].
  Set<String> get blockers => Set.unmodifiable(_blockers);

  /// The last decision [maybeAsk] made in this run of the app.
  ReviewDecision? get lastDecision => _lastDecision;

  StateError _notInitialized() => StateError(
    'SmartReview is not initialized. Call SmartReview.init() '
    '(or SmartReviewController.init()) first.',
  );

  DateTime _now() => clock.now().toUtc();

  /// Loads the saved state, reads the app version, starts a session and,
  /// with [trackSessions], starts listening to the app lifecycle.
  ///
  /// Calling it again returns the same future.
  Future<void> init() => _initializing ??= _init();

  Future<void> _init() async {
    _appVersion ??= await _readVersion();
    _state = await storage.load() ?? ReviewState.fresh(_now());
    if (trackSessions) {
      _lifecycle = AppLifecycleListener(onHide: _onHide, onShow: _onShow);
    }
    await startSession();
  }

  static Future<String> _readVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return info.version.isEmpty ? 'unknown' : info.version;
    } catch (_) {
      return 'unknown';
    }
  }

  void _onHide() => _hiddenAt = _now();

  void _onShow() {
    final hiddenAt = _hiddenAt;
    _hiddenAt = null;
    if (hiddenAt != null && _now().difference(hiddenAt) >= sessionTimeout) {
      unawaited(startSession());
    }
  }

  /// Counts a new session and restarts the launch grace period. Called for
  /// you on [init] and, with [trackSessions], when the app returns after
  /// [sessionTimeout] in the background.
  Future<void> startSession() {
    _sessionStartedAt = _now();
    return _update(state.copyWith(sessionCount: state.sessionCount + 1));
  }

  /// Records a success moment, such as a finished lesson. Adds [weight], or
  /// the rule's weight for [name] (see [ReviewRules.eventWeights]), to the
  /// score.
  Future<void> positive(String name, {double? weight}) {
    final w = weight ?? rules.weightOf(name);
    if (!w.isFinite || w < 0) {
      throw ArgumentError.value(w, 'weight', 'must be >= 0');
    }
    final now = _now();
    final s = state;
    return _update(
      s
          .copyWith(
            score: s.scoreAt(now, rules.scoreHalfLife) + w,
            scoreUpdatedAt: now,
          )
          .withEvent(
            ReviewEvent(
              name: name,
              kind: ReviewEventKind.positive,
              at: now,
              weight: w,
            ),
          ),
    );
  }

  /// Records a bad experience, such as an error or a failed payment. Resets
  /// the score to zero and starts [ReviewRules.negativeCooldown].
  Future<void> negative(String name) {
    final now = _now();
    return _update(
      state
          .copyWith(score: 0, scoreUpdatedAt: now, lastNegativeAt: now)
          .withEvent(
            ReviewEvent(name: name, kind: ReviewEventKind.negative, at: now),
          ),
    );
  }

  /// Stops all requests until [unblock] is called with the same [reason],
  /// for example during checkout or a video call. Blockers are not saved.
  void block(String reason) {
    if (_blockers.add(reason)) notifyListeners();
  }

  /// Removes a blocker added with [block].
  void unblock(String reason) {
    if (_blockers.remove(reason)) notifyListeners();
  }

  /// Every gate's status now.
  ReviewEvaluation evaluate() => ReviewEvaluation.of(
    state: state,
    rules: rules,
    now: _now(),
    appVersion: appVersion,
    sessionStartedAt: _sessionStartedAt,
    blockers: _blockers,
  );

  /// Requests a review if every gate passes.
  ///
  /// Call it right after a success moment, for example when the "lesson
  /// complete" screen appears. With a [delay], it waits so the learner sees
  /// the screen first, then checks the gates again: a negative event or a
  /// blocker during the delay still stops the request.
  ///
  /// When a request is made, it is recorded for the quota gates and the
  /// score starts again from zero. A call made while another is waiting
  /// returns the same result.
  Future<ReviewDecision> maybeAsk({Duration delay = Duration.zero}) =>
      _asking ??= _maybeAsk(delay).whenComplete(() => _asking = null);

  Future<ReviewDecision> _maybeAsk(Duration delay) async {
    var evaluation = evaluate();
    if (evaluation.canAsk && delay > Duration.zero) {
      await Future<void>.delayed(delay);
      evaluation = evaluate();
    }
    final reason = evaluation.reason;
    if (reason != null) {
      return _decide(ReviewNotYet(reason, score: evaluation.score, at: _now()));
    }

    var available = false;
    try {
      available = await launcher.isAvailable();
      if (available) await launcher.requestReview();
    } catch (_) {
      available = false;
    }
    if (!available) {
      return _decide(
        ReviewNotYet(
          NotYetReason.unavailable,
          score: evaluation.score,
          at: _now(),
        ),
      );
    }

    final now = _now();
    await _update(
      state.copyWith(
        score: 0,
        scoreUpdatedAt: now,
        requests: [
          ...state.requests,
          ReviewRequestRecord(at: now, appVersion: appVersion),
        ],
      ),
    );
    return _decide(ReviewRequested(score: evaluation.score, at: now));
  }

  ReviewDecision _decide(ReviewDecision decision) {
    _lastDecision = decision;
    onDecision?.call(decision);
    notifyListeners();
    return decision;
  }

  /// Forgets everything: the state starts over as a fresh install with one
  /// session. Blockers stay. Meant for debugging.
  Future<void> reset() async {
    await _saving;
    _saving = null;
    await storage.clear();
    _lastDecision = null;
    _state = ReviewState.fresh(_now());
    await startSession();
  }

  Future<void> _update(ReviewState next) {
    _state = next;
    notifyListeners();
    final previous = _saving;
    final saved = previous == null
        ? storage.save(next)
        : previous.then((_) => storage.save(next));
    // One failed save must not stop the ones after it.
    _saving = saved.catchError((Object _) {});
    return saved;
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _lifecycle = null;
    super.dispose();
  }
}
