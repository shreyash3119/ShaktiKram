import 'dart:convert';

/// Outcome of parsing configuration text: either a [value] or an explicit [error]; never an exception.
class ConfigResult<T> {
  const ConfigResult.success(T this.value) : error = null;
  const ConfigResult.failure(String this.error) : value = null;

  final T? value;
  final String? error;

  bool get ok => value != null;
}

/// Decodes JSON text, runs [build], and turns any [FormatException] into a failure message.
ConfigResult<T> parseConfigText<T>(String name, String text, T Function(Object? json) build) {
  try {
    return ConfigResult<T>.success(build(jsonDecode(text)));
  } on FormatException catch (e) {
    return ConfigResult<T>.failure('$name: ${e.message}');
  }
}
