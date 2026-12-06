abstract final class JsonReader {
  static Map<String, dynamic> object(Object? value, String field) {
    if (value is! Map) {
      throw FormatException('$field must be a JSON object.');
    }

    final result = <String, dynamic>{};

    for (final entry in value.entries) {
      if (entry.key is! String) {
        throw FormatException('$field contains a non-string key.');
      }

      result[entry.key as String] = entry.value;
    }

    return result;
  }

  static List<Object?> list(Object? value, String field) {
    if (value is! List) {
      throw FormatException('$field must be a JSON array.');
    }

    return value.cast<Object?>();
  }

  static String string(Object? value, String field) {
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('$field must be a non-empty string.');
    }

    return value.trim();
  }

  static String? optionalString(Object? value, String field) {
    if (value == null) return null;

    if (value is! String) {
      throw FormatException('$field must be a string or null.');
    }

    final result = value.trim();
    return result.isEmpty ? null : result;
  }

  static DateTime dateTime(Object? value, String field) {
    final input = string(value, field);
    final result = DateTime.tryParse(input);

    if (result == null) {
      throw FormatException('$field contains an invalid date.');
    }

    return result;
  }

  static int integer(Object? value, String field) {
    if (value is! int || value < 0) {
      throw FormatException('$field must be a non-negative integer.');
    }

    return value;
  }

  static bool booleanOrFalse(Object? value, String field) {
    if (value == null) return false;

    if (value is! bool) {
      throw FormatException('$field must be a boolean.');
    }

    return value;
  }
}
