/// Internal JSON parsing helpers for strict-typed ACP deserialization.
library;

/// Reads a required JSON object map from [value].
Map<String, Object?> requireJsonMap(Object? value, {required String context}) {
  if (value is Map<Object?, Object?>) {
    return <String, Object?>{
      for (final MapEntry(:key, :value) in value.entries)
        if (key is String) key: value,
    };
  }
  throw FormatException(
    'Expected JSON object for $context, got ${value.runtimeType}.',
  );
}

/// Reads an optional JSON object map from [value], returning `null` when absent.
Map<String, Object?>? optionalJsonMap(
  Object? value, {
  required String context,
}) {
  if (value == null) return null;
  return requireJsonMap(value, context: context);
}

/// Reads a required string field [key] from [map].
String requireString(
  Map<String, Object?> map,
  String key, {
  required String context,
}) {
  final value = map[key];
  if (value is String) return value;
  throw FormatException(
    'Expected string "$key" in $context, got ${value.runtimeType}.',
  );
}

/// Reads an optional string field [key] from [map].
String? optionalString(Map<String, Object?> map, String key) {
  final value = map[key];
  return value is String ? value : null;
}

/// Reads an optional bool field [key] from [map].
bool? optionalBool(Map<String, Object?> map, String key) {
  final value = map[key];
  return value is bool ? value : null;
}

/// Reads an optional integer field [key] from [map] (accepting whole `num`).
int? optionalInt(Map<String, Object?> map, String key) {
  final value = map[key];
  return switch (value) {
    final int v => v,
    final num v => v.toInt(),
    _ => null,
  };
}

/// Reads an optional double field [key] from [map].
double? optionalDouble(Map<String, Object?> map, String key) {
  final value = map[key];
  return value is num ? value.toDouble() : null;
}

/// Reads an optional list from [map], mapping each element via [parseItem].
List<T> optionalList<T>(
  Map<String, Object?> map,
  String key,
  T Function(Object? raw) parseItem,
) {
  final raw = map[key];
  if (raw == null) return const [];
  if (raw is! List<Object?>) {
    throw FormatException(
      'Expected JSON array for "$key", got ${raw.runtimeType}.',
    );
  }
  return List<T>.unmodifiable(raw.map(parseItem));
}
