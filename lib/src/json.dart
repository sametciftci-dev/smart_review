// Internal helpers for reading JSON with clear errors.
// ignore_for_file: public_member_api_docs

T readField<T>(Map<String, Object?> json, String key, {T? fallback}) {
  final value = json[key];
  if (value == null) {
    if (fallback != null || null is T) return fallback as T;
    throw FormatException('Missing "$key"');
  }
  if (T == double && value is num) return value.toDouble() as T;
  if (T == int && value is num && value == value.roundToDouble()) {
    return value.toInt() as T;
  }
  if (value is T) return value as T;
  throw FormatException('"$key" must be $T, got ${value.runtimeType}');
}

DateTime readTime(Map<String, Object?> json, String key) =>
    DateTime.parse(readField<String>(json, key)).toUtc();

DateTime? readOptionalTime(Map<String, Object?> json, String key) {
  final value = readField<String?>(json, key);
  return value == null ? null : DateTime.parse(value).toUtc();
}

List<Map<String, Object?>> readObjects(Map<String, Object?> json, String key) {
  final list = readField<List<Object?>>(json, key, fallback: const []);
  return [
    for (final item in list)
      if (item is Map)
        item.cast<String, Object?>()
      else
        throw FormatException('"$key" must hold objects'),
  ];
}
