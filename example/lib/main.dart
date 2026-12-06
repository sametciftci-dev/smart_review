// A small lesson app that shows when smart_review asks for a review.
//
// Tap "Finish lesson" for success moments, "Something went wrong" for a bad
// one, and open the checkout to block requests. The rules wait days, so this
// demo runs on a FakeClock: use the time buttons to jump ahead and watch the
// gates in the debug panel open.
import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_review/smart_review.dart';

/// Demo only. A real app leaves out `clock` and `storage` in `init`.
final clock = FakeClock(DateTime.now().toUtc());

final messenger = GlobalKey<ScaffoldMessengerState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SmartReview.init(
    rules: ReviewRules.balanced(),
    clock: clock,
    // Starts fresh on every run, so the demo begins as a new install.
    storage: InMemoryReviewStorage(),
    launcher: const DemoLauncher(),
  );
  SmartReview.onDecision = (decision) => debugPrint('SmartReview: $decision');
  runApp(const LessonApp());
}

/// Uses the real store prompt where there is one. Elsewhere (web, desktop)
/// it shows a note instead, so the demo still works.
class DemoLauncher implements ReviewLauncher {
  const DemoLauncher();

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> requestReview() async {
    if (await InAppReview.instance.isAvailable()) {
      return InAppReview.instance.requestReview();
    }
    messenger.currentState?.showSnackBar(
      const SnackBar(
        content: Text('The store review prompt would appear here.'),
      ),
    );
  }
}

class LessonApp extends StatelessWidget {
  const LessonApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'smart_review demo',
    scaffoldMessengerKey: messenger,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorSchemeSeed: const Color(0xFF3B6FE0),
      scaffoldBackgroundColor: const Color(0xFFF4F5F8),
    ),
    home: const LessonPage(),
  );
}

class LessonPage extends StatefulWidget {
  const LessonPage({super.key});

  @override
  State<LessonPage> createState() => _LessonPageState();
}

class _LessonPageState extends State<LessonPage> {
  var _lessons = 0;

  Future<void> _finishLesson() async {
    setState(() => _lessons++);
    await SmartReview.positive('lesson_completed');
    // Let the learner see the "well done" moment before asking.
    final decision = await SmartReview.maybeAsk(
      delay: const Duration(seconds: 1),
    );
    _show(switch (decision) {
      ReviewRequested() => 'Review requested',
      ReviewNotYet(:final reason) => 'Not yet: ${reason.name}',
    });
  }

  Future<void> _fail() async {
    await SmartReview.negative('error_shown');
    _show('Error recorded: score reset, 48 hours of quiet');
  }

  void _show(String text) {
    messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _skip(Duration d) {
    clock.advance(d);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Spanish · Unit 3')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('$_lessons lessons finished', style: theme.textTheme.titleLarge),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _finishLesson,
            icon: const Icon(Icons.check),
            label: const Text('Finish lesson'),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _fail,
                  icon: const Icon(Icons.error_outline),
                  label: const Text('Error'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CheckoutPage(),
                    ),
                  ),
                  icon: const Icon(Icons.shopping_cart_outlined),
                  label: const Text('Checkout'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Demo time travel', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              ActionChip(
                label: const Text('+1 hour'),
                onPressed: () => _skip(const Duration(hours: 1)),
              ),
              ActionChip(
                label: const Text('+1 day'),
                onPressed: () => _skip(const Duration(days: 1)),
              ),
              ActionChip(
                label: const Text('New session'),
                onPressed: () {
                  SmartReview.controller.startSession();
                  setState(() {});
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Renders nothing in release builds.
          if (kDebugMode) const SmartReviewDebugPanel(),
        ],
      ),
    );
  }
}

/// While this page is open, no review is requested.
class CheckoutPage extends StatefulWidget {
  const CheckoutPage({super.key});

  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  @override
  void initState() {
    super.initState();
    SmartReview.block('checkout');
  }

  @override
  void dispose() {
    SmartReview.unblock('checkout');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Checkout')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Requests are blocked while this page is open.'),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () async {
            await SmartReview.negative('payment_failed');
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Payment failed (simulated)')),
              );
            }
          },
          child: const Text('Pay (fails)'),
        ),
        const SizedBox(height: 16),
        if (kDebugMode) const SmartReviewDebugPanel(),
      ],
    ),
  );
}
