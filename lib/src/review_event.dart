import 'package:flutter/foundation.dart';

import 'json.dart';

/// Whether an event makes a review request more or less fitting.
enum ReviewEventKind {
  /// A success moment, such as a finished lesson or a completed order.
  positive,

  /// A bad experience, such as an error or a failed payment.
  negative,
}

/// A recorded signal, kept for the debug panel and analytics.
@immutable
class ReviewEvent {
  /// Creates an event.
  ReviewEvent({
    required this.name,
    required this.kind,
    required DateTime at,
    this.weight = 0,
  }) : at = at.toUtc();

  /// Reads an event from [toJson] output.
  factory ReviewEvent.fromJson(Map<String, Object?> json) => ReviewEvent(
    name: readField<String>(json, 'name'),
    kind: ReviewEventKind.values.byName(readField<String>(json, 'kind')),
    at: readTime(json, 'at'),
    weight: readField<double>(json, 'weight', fallback: 0),
  );

  /// The name given by the app, such as `lesson_completed`.
  final String name;

  /// Positive or negative.
  final ReviewEventKind kind;

  /// When it happened (UTC).
  final DateTime at;

  /// The weight added to the score; 0 for negative events.
  final double weight;

  /// The event as JSON.
  Map<String, Object?> toJson() => {
    'name': name,
    'kind': kind.name,
    'at': at.toIso8601String(),
    'weight': weight,
  };

  @override
  bool operator ==(Object other) =>
      other is ReviewEvent &&
      other.name == name &&
      other.kind == kind &&
      other.at == at &&
      other.weight == weight;

  @override
  int get hashCode => Object.hash(name, kind, at, weight);

  @override
  String toString() => 'ReviewEvent(${kind.name} $name, weight $weight, $at)';
}
