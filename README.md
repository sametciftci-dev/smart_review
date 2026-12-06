# smart_review

[![pub package](https://img.shields.io/pub/v/smart_review.svg)](https://pub.dev/packages/smart_review)
[![CI](https://github.com/sametciftci-dev/smart_review/actions/workflows/ci.yml/badge.svg)](https://github.com/sametciftci-dev/smart_review/actions/workflows/ci.yml)
![coverage](https://raw.githubusercontent.com/sametciftci-dev/smart_review/badges/coverage.svg)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/sametciftci-dev/smart_review/blob/main/LICENSE)

Asking for a store review at the wrong moment earns low ratings, and iOS
shows the prompt at most three times a year, so every chance counts.
smart_review asks right after a success moment, stays quiet after a bad
one, and keeps you inside the platform limits.

## How it decides

<img src="https://raw.githubusercontent.com/sametciftci-dev/smart_review/main/doc/how_it_decides.png" width="640" alt="Flow: positive and negative events update the score; the score and the gates decide; if all gates pass, in_app_review requestReview() is called and the result is ReviewRequested; otherwise ReviewNotYet with a reason.">

Each success moment adds its weight to a score. The score fades: with the
default 7-day half-life, a lesson finished a week ago counts half. A bad
experience sets the score to zero and starts a quiet period. When you call
`maybeAsk`, the request goes to the platform only if the score has reached
the threshold and every gate is open. Otherwise you get the first reason it
did not.

## Quick start

```dart
import 'package:smart_review/smart_review.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SmartReview.init(rules: ReviewRules.balanced());
  runApp(const MyApp());
}

// When the learner finishes a lesson:
await SmartReview.positive('lesson_completed');
await SmartReview.maybeAsk(delay: const Duration(seconds: 2));
```

After a bad experience:

```dart
await SmartReview.negative('payment_failed');
```

Around screens where a prompt would be rude, such as checkout or a call:

```dart
SmartReview.block('checkout');   // in initState
SmartReview.unblock('checkout'); // in dispose
```

For analytics, every decision comes with its reason:

```dart
SmartReview.onDecision = (decision) => switch (decision) {
  ReviewRequested() => analytics.log('review_requested'),
  ReviewNotYet(:final reason) => analytics.log('review_not_yet_${reason.name}'),
};
```

## Rules

| Rule | `ReviewRules` field | Balanced default | `NotYetReason` when it fails |
| --- | --- | --- | --- |
| No screen is blocking | set with `block()` | none | `blocked` |
| Not right after the app opens | `launchGracePeriod` | 30 seconds | `appLaunch` |
| Quiet after a negative event | `negativeCooldown` | 48 hours | `cooldownAfterNegative` |
| Time since first launch | `minTimeSinceInstall` | 7 days | `tooSoonAfterInstall` |
| Number of sessions | `minSessions` | 5 | `notEnoughSessions` |
| Requests per app version | `maxRequestsPerVersion` | 1 | `alreadyAskedThisVersion` |
| Time between requests | `minTimeBetweenRequests` | 60 days | `minIntervalNotPassed` |
| Requests in 365 days | `maxRequestsPerYear` | 3 (the iOS limit) | `yearlyLimitReached` |
| Score | `scoreThreshold`, `eventWeights`, `scoreHalfLife` | 5, each event 1, 7 days | `notEnoughScore` |

Gates are checked in this order, and `ReviewNotYet.reason` is the first one
that fails. If every gate passes but the platform has no review prompt (no
Play Store, a web build), the reason is `unavailable` and nothing is
recorded.

A session is a cold start or a return to the app after 30 minutes or more in
the background. smart_review counts sessions itself with an
`AppLifecycleListener`.

### Presets

| | `conservative()` | `balanced()` | `aggressive()` |
| --- | ---: | ---: | ---: |
| Score threshold | 8 | 5 | 3 |
| Score half-life | 7 days | 7 days | 14 days |
| Quiet after negative | 72 hours | 48 hours | 24 hours |
| Days since install | 14 | 7 | 3 |
| Sessions | 10 | 5 | 3 |
| Per version | 1 | 1 | 1 |
| Days between requests | 120 | 60 | 60 |
| Per 365 days | 2 | 3 | 3 |
| Launch grace | 60 s | 30 s | 15 s |

Adjust a preset with `copyWith`, give important moments more weight, or load
the rules from remote config:

```dart
final rules = ReviewRules.balanced().copyWith(
  eventWeights: {'lesson_completed': 1, 'streak_7_days': 3},
);

// Missing keys keep the balanced value.
final remote = ReviewRules.fromJson({
  'scoreThreshold': 6,
  'negativeCooldownHours': 72,
  'minDaysBetweenRequests': 90,
});
```

## Debug panel

<img src="https://raw.githubusercontent.com/sametciftci-dev/smart_review/main/doc/debug_panel.png" width="400" alt="The debug panel: score 2 of 5, cooldown and install gates counting down, recent events and Ask now / Reset buttons">

`SmartReviewDebugPanel` shows the score, each gate with the time left, the
last decision and recent events, with "Ask now" and "Reset" buttons. It
renders nothing outside debug mode (`kDebugMode`), so it can stay in your
widget tree. It is built from plain widgets, so it works in Material and
Cupertino apps alike.

The [example app](https://github.com/sametciftci-dev/smart_review/blob/main/example/lib/main.dart) is a small lesson app with
"Finish lesson", "Error" and "Checkout" buttons. It runs on a `FakeClock`
with "+1 hour", "+1 day" and "New session" buttons, so you can watch each
gate open in seconds instead of days.

## Platform facts

- **Neither platform says whether the prompt appeared.** iOS
  (`SKStoreReviewController`) and Android (the Play In-App Review API) decide
  for themselves and never report back. They also never say whether the user
  left a rating, or how many stars. `ReviewRequested` means smart_review
  asked; it does not mean a prompt was shown.
- **iOS shows the prompt at most three times in 365 days** per user and
  silently ignores further requests, so `maxRequestsPerYear` defaults to 3.
- **Android has an undisclosed quota.** Google asks apps not to request
  often; smart_review applies the same 60-day interval on both platforms.
- **Test builds behave differently.** Apple documents that development
  builds always show the prompt (it cannot be submitted) and TestFlight
  builds never do; on a simulator it may not appear at all. Test the gates
  with the debug panel and a `FakeClock`, not by watching for the prompt.

## Why there is no review gating

Some packages first ask "Do you like the app?" and send only the happy users
to the store. smart_review deliberately does not do this, and it never shows
a dialog of its own.

- Google Play's
  [in-app review guidelines](https://developer.android.com/guide/playcore/in-app-review#when-to-request)
  say not to ask the user any question, such as their opinion of the app,
  before or while showing the review prompt.
- Apple's
  [App Review Guidelines (5.6.1)](https://developer.apple.com/app-store/review/guidelines/#developer-code-of-conduct)
  require the system API for review prompts and do not allow custom review
  prompts.
- Ratings collected by filtering out unhappy users are not honest feedback.

smart_review aims for the same result by fair means: it picks moments when
people are likely to be pleased, such as right after finishing something,
and it stays away from moments when they are not.

## How it compares

- **[in_app_review](https://pub.dev/packages/in_app_review)** shows the
  native prompt; smart_review uses it for exactly that. On its own it leaves
  the "when" to you. smart_review adds the timing, the limits and the
  bookkeeping on top.
- **[rate_my_app](https://pub.dev/packages/rate_my_app)** decides by days
  and launches since install, and can show its own rate dialog or star bar
  with remind-later buttons. It is a good fit if you want that dialog.
  smart_review instead reacts to events in your app (successes, failures,
  sensitive screens) and always hands off to the native prompt.

## Privacy

Nothing leaves the device. smart_review makes no network requests and
collects no personal data. It stores, in shared_preferences: the first
launch time, a session count, the score, the event names you chose, and the
time and app version of each request. Use your own `ReviewStorage` to keep it
elsewhere, and `SmartReview.reset()` to clear it.

## Testing

Pass a `FakeClock`, an `InMemoryReviewStorage` and your own
`ReviewLauncher` to test your integration without waiting or showing
anything:

```dart
final clock = FakeClock();
final review = SmartReviewController(
  clock: clock,
  storage: InMemoryReviewStorage(),
  launcher: myFakeLauncher,
  appVersion: '1.0.0',
  trackSessions: false,
);
await review.init();
clock.advance(const Duration(days: 45));
```

## Installation

```sh
flutter pub add smart_review
```

smart_review uses [in_app_review](https://pub.dev/packages/in_app_review),
[package_info_plus](https://pub.dev/packages/package_info_plus) and
[shared_preferences](https://pub.dev/packages/shared_preferences); no extra
platform setup is needed.

## License

MIT. See [LICENSE](https://github.com/sametciftci-dev/smart_review/blob/main/LICENSE).
