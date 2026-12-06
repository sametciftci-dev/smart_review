import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'review_state.dart';

/// Where [SmartReview] keeps its [ReviewState] between launches.
///
/// Implement this to store the state in your own database. The default is
/// [SharedPreferencesReviewStorage].
abstract interface class ReviewStorage {
  /// The saved state, or `null` on first launch.
  Future<ReviewState?> load();

  /// Saves [state], replacing the previous one.
  Future<void> save(ReviewState state);

  /// Deletes the saved state.
  Future<void> clear();
}

/// Keeps the state in memory only. Useful in tests and previews.
class InMemoryReviewStorage implements ReviewStorage {
  /// Creates an empty storage, or one holding [state].
  InMemoryReviewStorage([this.state]);

  /// The stored state.
  ReviewState? state;

  @override
  Future<ReviewState?> load() async => state;

  @override
  Future<void> save(ReviewState state) async => this.state = state;

  @override
  Future<void> clear() async => state = null;
}

/// Stores the state as one JSON string in shared_preferences.
class SharedPreferencesReviewStorage implements ReviewStorage {
  /// Creates a storage that uses [key].
  const SharedPreferencesReviewStorage({this.key = 'smart_review.state'});

  /// The shared_preferences key.
  final String key;

  @override
  Future<ReviewState?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, Object?>) return null;
      return ReviewState.fromJson(json);
    } catch (_) {
      // A corrupt value starts over rather than crashing the app.
      return null;
    }
  }

  @override
  Future<void> save(ReviewState state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(state.toJson()));
  }

  @override
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}
