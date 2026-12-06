import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_review/smart_review.dart';

void main() {
  final state = ReviewState(
    installedAt: DateTime.utc(2026),
    sessionCount: 3,
    score: 2,
    scoreUpdatedAt: DateTime.utc(2026, 1, 2),
  );

  test('in-memory storage keeps the state', () async {
    final storage = InMemoryReviewStorage();
    expect(await storage.load(), isNull);
    await storage.save(state);
    expect(await storage.load(), state);
    await storage.clear();
    expect(await storage.load(), isNull);
    expect(await InMemoryReviewStorage(state).load(), state);
  });

  group('SharedPreferencesReviewStorage', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('saves, loads and clears', () async {
      const storage = SharedPreferencesReviewStorage();
      expect(await storage.load(), isNull);
      await storage.save(state);
      expect(await storage.load(), state);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('smart_review.state'),
        contains('"sessionCount":3'),
      );
      await storage.clear();
      expect(await storage.load(), isNull);
    });

    test('uses its own key', () async {
      const a = SharedPreferencesReviewStorage(key: 'a');
      const b = SharedPreferencesReviewStorage(key: 'b');
      await a.save(state);
      expect(await b.load(), isNull);
      expect(await a.load(), state);
    });

    test('starts over on a corrupt value', () async {
      for (final raw in [
        '{not json',
        '[1,2]',
        '{"sessionCount": 1}',
        '{"installedAt":"2026-01-01T00:00:00Z","recentEvents":'
            '[{"name":"x","kind":"odd","at":"2026-01-01T00:00:00Z"}]}',
      ]) {
        SharedPreferences.setMockInitialValues({'smart_review.state': raw});
        expect(
          await const SharedPreferencesReviewStorage().load(),
          isNull,
          reason: raw,
        );
      }
    });
  });
}
