import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'review_decision.dart';
import 'review_evaluation.dart';
import 'review_event.dart';
import 'smart_review.dart';
import 'smart_review_controller.dart';

/// Shows the score, every gate's status, recent events and the last
/// decision, with "Ask now" and "Reset" buttons.
///
/// It renders nothing outside debug mode ([kDebugMode] is false in profile
/// and release builds), so it is safe to leave in the widget tree.
///
/// ```dart
/// if (kDebugMode) const SmartReviewDebugPanel(),
/// ```
class SmartReviewDebugPanel extends StatefulWidget {
  /// Creates the panel for [controller], or for [SmartReview.controller].
  const SmartReviewDebugPanel({super.key, this.controller});

  /// The controller to show; defaults to the app-wide one.
  final SmartReviewController? controller;

  @override
  State<SmartReviewDebugPanel> createState() => _SmartReviewDebugPanelState();
}

class _SmartReviewDebugPanelState extends State<SmartReviewDebugPanel> {
  Timer? _ticker;

  SmartReviewController? get _controller =>
      widget.controller ??
      (SmartReview.isInitialized ? SmartReview.controller : null);

  @override
  void initState() {
    super.initState();
    // Remaining times count down even when nothing else changes.
    if (kDebugMode) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) return const SizedBox.shrink();
    final controller = _controller;
    return DefaultTextStyle(
      style: const TextStyle(fontSize: 13, height: 1.3, color: _ink),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFFFF),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E4EA)),
        ),
        child: controller == null || !controller.isInitialized
            ? const Text('SmartReview is not initialized.')
            : ListenableBuilder(
                listenable: controller,
                builder: (context, _) => _Panel(controller: controller),
              ),
      ),
    );
  }
}

const _ink = Color(0xFF1E2028);
const _muted = Color(0xFF6E7280);
const _green = Color(0xFF1F8A4C);
const _amber = Color(0xFFB86E00);
const _red = Color(0xFFC62F3A);
const _accent = Color(0xFF3B6FE0);

class _Panel extends StatelessWidget {
  const _Panel({required this.controller});

  final SmartReviewController controller;

  @override
  Widget build(BuildContext context) {
    final evaluation = controller.evaluate();
    final state = controller.state;
    final now = controller.clock.now().toUtc();
    final progress = evaluation.threshold == 0
        ? 1.0
        : (evaluation.score / evaluation.threshold).clamp(0.0, 1.0);
    final events = state.recentEvents.reversed.take(6).toList();
    const label = TextStyle(fontWeight: FontWeight.w600);
    const small = TextStyle(fontSize: 12, color: _muted);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'SmartReview debug',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              'v${controller.appVersion} · '
              '${_plural(state.sessionCount, 'session')}',
              style: small,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Text('Score', style: label),
            const Spacer(),
            Text(
              '${evaluation.score.toStringAsFixed(2)} / '
              '${_number(evaluation.threshold)}',
              key: const Key('smart_review.score'),
              style: label,
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: Container(
            height: 6,
            color: const Color(0xFFE6E9F2),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: progress,
              heightFactor: 1,
              child: Container(color: progress >= 1 ? _green : _accent),
            ),
          ),
        ),
        const SizedBox(height: 10),
        for (final gate in evaluation.gates) _GateRow(gate: gate),
        Container(
          height: 1,
          margin: const EdgeInsets.symmetric(vertical: 10),
          color: const Color(0xFFE2E4EA),
        ),
        _DecisionLine(decision: controller.lastDecision),
        if (events.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Text('Recent events', style: label),
          for (final e in events)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  _Dot(
                    color: e.kind == ReviewEventKind.positive ? _green : _red,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      e.kind == ReviewEventKind.positive
                          ? '${e.name}  +${_number(e.weight)}'
                          : '${e.name}  (negative)',
                    ),
                  ),
                  Text(
                    '${formatDuration(now.difference(e.at))} ago',
                    style: small,
                  ),
                ],
              ),
            ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _Button(
                label: 'Ask now',
                filled: true,
                onTap: () => controller.maybeAsk(),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _Button(
                label: 'Reset',
                filled: false,
                onTap: () => controller.reset(),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _Button extends StatelessWidget {
  const _Button({
    required this.label,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: filled ? _accent : null,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _accent),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: filled ? const Color(0xFFFFFFFF) : _accent,
          ),
        ),
      ),
    ),
  );
}

class _GateRow extends StatelessWidget {
  const _GateRow({required this.gate});

  final GateStatus gate;

  @override
  Widget build(BuildContext context) {
    final remaining = gate.remaining;
    final color = gate.passed ? _green : _amber;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          _Dot(color: color),
          const SizedBox(width: 8),
          SizedBox(width: 108, child: Text(gateLabel(gate.gate))),
          Expanded(
            child: Text(
              gate.passed ? gate.detail : '${gate.detail} · waiting',
              style: const TextStyle(fontSize: 12, color: _muted),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (remaining != null)
            Text(
              formatDuration(remaining),
              style: TextStyle(
                fontSize: 12,
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}

class _DecisionLine extends StatelessWidget {
  const _DecisionLine({required this.decision});

  final ReviewDecision? decision;

  @override
  Widget build(BuildContext context) => Text(switch (decision) {
    null => 'No decision yet',
    ReviewRequested() => 'Last decision: review requested',
    ReviewNotYet(:final reason) => 'Last decision: not yet (${reason.name})',
  }, key: const Key('smart_review.decision'));
}

/// A short label for [gate], as shown in the debug panel.
@visibleForTesting
String gateLabel(NotYetReason gate) => switch (gate) {
  NotYetReason.blocked => 'Not blocked',
  NotYetReason.appLaunch => 'Launch grace',
  NotYetReason.cooldownAfterNegative => 'After negative',
  NotYetReason.tooSoonAfterInstall => 'Since install',
  NotYetReason.notEnoughSessions => 'Sessions',
  NotYetReason.alreadyAskedThisVersion => 'This version',
  NotYetReason.minIntervalNotPassed => 'Since last ask',
  NotYetReason.yearlyLimitReached => 'Yearly limit',
  NotYetReason.notEnoughScore => 'Score',
  NotYetReason.unavailable => 'Platform',
};

/// "3d 4h", "2h 5m", "45s".
@visibleForTesting
String formatDuration(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final days = d.inDays, hours = d.inHours % 24, minutes = d.inMinutes % 60;
  if (days > 0) return hours > 0 ? '${days}d ${hours}h' : '${days}d';
  if (d.inHours > 0) return minutes > 0 ? '${hours}h ${minutes}m' : '${hours}h';
  if (d.inMinutes > 0) return '${minutes}m';
  return '${d.inSeconds}s';
}

String _plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

String _number(double x) =>
    x == x.roundToDouble() ? x.round().toString() : x.toStringAsFixed(1);
