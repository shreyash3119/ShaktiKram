import 'dart:convert';

import '../errors/user_facing_error.dart';

enum ReportErrorKind {
  /// `REPORT_API_URL` is missing or invalid in this build.
  notConfigured,

  /// No connection, or the service is not running.
  unreachable,
  timeout,

  /// 401: no token or the sign-in was not accepted.
  unauthorized,

  /// 403: a valid account that is not the owner.
  notOwner,

  /// 422: a period value the service refused.
  invalidRequest,

  /// 413.
  tooLarge,

  /// 503: the service is up but not ready (sign-in check or media not configured).
  serviceUnavailable,

  /// Any other 4xx or 5xx.
  server,

  /// The answer could not be read.
  badResponse,

  /// The file could not be saved or read on this phone.
  fileProblem,

  /// The secure (TLS) connection could not be made: a bad certificate or a wrong address scheme.
  tls,

  /// The connection broke part-way through a download. Nothing partial is kept.
  interrupted,
}

/// An error from the reporting service (FastAPI). Its messages are written for the person using the app.
/// FastAPI reports problems as `{"detail": "text"}` or, for badly formed values, `{"detail": [{"loc": [...], "msg": "text"}]}`.
class ReportError implements UserFacingError {
  const ReportError(this.kind, this.message, {this.statusCode});

  const ReportError.notConfigured([String? why])
    : this(
        ReportErrorKind.notConfigured,
        why ??
            'The reporting service is not set up in this build. Set REPORT_API_URL and rebuild the app.',
      );

  final ReportErrorKind kind;
  @override
  final String message;
  final int? statusCode;

  /// True when there is simply no connection (so an older saved answer is still the best there is).
  bool get isOffline =>
      kind == ReportErrorKind.unreachable || kind == ReportErrorKind.timeout;

  /// Builds the error for an HTTP answer that was not a success.
  factory ReportError.fromResponse(int status, String body) {
    final detail = detailText(body);
    switch (status) {
      case 401:
        return ReportError(
          ReportErrorKind.unauthorized,
          _unauthorizedMessage(detail),
          statusCode: status,
        );
      case 403:
        return ReportError(
          ReportErrorKind.notOwner,
          'This account is not the owner account, so it cannot use reports or backups.',
          statusCode: status,
        );
      case 413:
        return ReportError(
          ReportErrorKind.tooLarge,
          'That file is too large for the reporting service.',
          statusCode: status,
        );
      case 422:
        return ReportError(
          ReportErrorKind.invalidRequest,
          detail == null
              ? 'The reporting service did not accept that request.'
              : 'The reporting service did not accept that request: $detail',
          statusCode: status,
        );
      case 503:
        return ReportError(
          ReportErrorKind.serviceUnavailable,
          _unavailableMessage(detail),
          statusCode: status,
        );
      default:
        return ReportError(
          ReportErrorKind.server,
          'The reporting service had a problem ($status). Try again later.',
          statusCode: status,
        );
    }
  }

  /// 401. The reporting service now says why (`token_rejected: <code>`). Signing out is only the last resort: a
  /// stale token is refreshed by the app, and a refused session can often be renewed with Check sign-in.
  static String _unauthorizedMessage(String? detail) {
    if (detail == null || detail == 'Sign in required') {
      return 'The reporting service did not receive a sign-in. Open Settings and use Check sign-in, then try again.';
    }
    if (detail.contains('session_not_found')) {
      return 'Supabase no longer recognises this sign-in session. Use Settings > Check sign-in; if that fails, sign in again.';
    }
    if (detail.contains('token_rejected')) {
      return 'The reporting service could not accept this sign-in (${detail.replaceFirst('token_rejected: ', '')}). '
          'Use Settings > Check sign-in, then try again.';
    }
    return 'The reporting service did not accept this sign-in. Use Settings > Check sign-in, then try again.';
  }

  /// 503. These come from the laptop's own setup, not from the phone, so say that.
  static String _unavailableMessage(String? detail) {
    if (detail == null) return 'The reporting service is not ready yet.';
    if (detail.startsWith('service_misconfigured')) {
      return 'The reporting service on the laptop cannot check sign-ins: its Supabase address or key is wrong. '
          'Fix SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY in the reporting service settings and restart it. '
          'Your sign-in on this phone is fine.';
    }
    if (detail.startsWith('auth_unreachable')) {
      return 'The reporting service on the laptop cannot reach Supabase to check your sign-in. '
          'Check that Supabase is running on the laptop.';
    }
    return 'The reporting service is not ready: $detail';
  }

  /// The text FastAPI put in `detail`, or null.
  static String? detailText(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final detail = decoded['detail'];
      if (detail is String) return detail.trim().isEmpty ? null : detail.trim();
      if (detail is List) {
        final parts = <String>[];
        for (final item in detail) {
          if (item is Map && item['msg'] is String) {
            final loc = item['loc'];
            final where = loc is List && loc.isNotEmpty ? '${loc.last}: ' : '';
            parts.add('$where${item['msg']}');
          } else if (item is String) {
            parts.add(item);
          }
        }
        return parts.isEmpty ? null : parts.join('; ');
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  @override
  String toString() => 'ReportError(${kind.name}: $message)';
}
