/// Tolerant readers for server JSON.
///
/// openIMIS deployments differ in how they serialise the same field (Decimal
/// as `"1500.00"` or `1500`, IDs as numbers or strings, nulls vs missing
/// keys). DTOs read through these helpers so a representation change does not
/// crash the app with a TypeError.
library;

Map<String, dynamic>? jsonMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

List<Map<String, dynamic>> jsonMapList(Object? value) => value is List
    ? value.whereType<Map>().map(Map<String, dynamic>.from).toList()
    : const [];

String? jsonString(Object? value) {
  if (value == null) return null;
  final text = value.toString();
  return text.isEmpty ? null : text;
}

int? jsonInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) {
    return int.tryParse(value.trim()) ?? double.tryParse(value.trim())?.toInt();
  }
  return null;
}

double? jsonDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

bool jsonBool(Object? value) =>
    value == true || value == 1 || value?.toString().toLowerCase() == 'true';

DateTime? jsonDate(Object? value) {
  final text = jsonString(value);
  return text == null ? null : DateTime.tryParse(text);
}

/// Relay connection helper: `{edges: [{node: {...}}]}` -> list of nodes.
List<Map<String, dynamic>> relayNodes(Object? connection) =>
    jsonMapList(jsonMap(connection)?['edges'])
        .map((edge) => jsonMap(edge['node']))
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
