## 0.1.1

- README: diagram rendered as image for pub.dev.

## 0.1.0

- First release.
- `SmartReview` static API and `SmartReviewController`: `positive`,
  `negative`, `block`, `unblock`, `maybeAsk` with a delay, `onDecision`,
  `evaluate` and `reset`.
- `ReviewRules` with event weights, a decaying score, a cooldown after
  negative events, install age, session count, per-version, interval and
  yearly limits, and a launch grace period. Presets `conservative()`,
  `balanced()` and `aggressive()`, and JSON for remote config.
- `ReviewDecision`: `ReviewRequested` or `ReviewNotYet` with a
  `NotYetReason`.
- Session counting from the app lifecycle; app version from
  package_info_plus; storage in shared_preferences behind `ReviewStorage`;
  `Clock` and `FakeClock` for tests.
- `SmartReviewDebugPanel`, shown only in debug mode.
