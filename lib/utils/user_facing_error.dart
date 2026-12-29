import 'package:flutter/services.dart';

const defaultUserFacingErrorMessage =
    'The operation could not be completed. Please try again.';
const connectionErrorMessage =
    'Unable to connect. Check your internet connection.';
const timedOutErrorMessage = 'The request timed out. Please try again.';
const cancelledErrorMessage = 'The operation was cancelled.';
const noPlayableAudioMessage =
    'No playable audio found. Check the file or copy it again.';
const keyringErrorMessage =
    'The system keyring could not be opened. Unlock it and try again.';

final _keyringPattern = RegExp(
  r'libsecret|keyringlocked|\bsecret_(?:password|service|collection)_',
  caseSensitive: false,
);

/// Whether [message] comes from the Linux keyring: locked, missing, or the
/// desktop could not ask for its password.
bool isKeyringErrorMessage(String message) => _keyringPattern.hasMatch(message);

final _rateLimitPattern = RegExp(
  r'\b429\b|rate limit|too many requests',
  caseSensitive: false,
);

/// Whether [message] says a service refused too many requests. The digits
/// 429 inside a longer number or id do not count.
bool isRateLimitMessage(String message) => _rateLimitPattern.hasMatch(message);

/// Converts an internal exception or backend error into text that is safe to
/// render in the UI. The original error should still be sent to the app logger
/// before this function is called when diagnostic detail is needed.
String userFacingErrorMessage(
  Object? error, {
  String fallback = defaultUserFacingErrorMessage,
}) {
  final safeFallback = fallback.trim().isEmpty
      ? defaultUserFacingErrorMessage
      : fallback.trim();

  if (error == null) return safeFallback;

  if (error is PlatformException) {
    if (isKeyringErrorMessage(error.code)) return keyringErrorMessage;
    final message = error.message?.trim();
    if (_isMeaningful(message)) {
      return _sanitizeText(message!, fallback: safeFallback);
    }
    return _messageFromCode(error.code, fallback: safeFallback);
  }

  return _sanitizeText(error.toString(), fallback: safeFallback);
}

/// The errors inside [text] in plain words, without the class names and empty
/// fields Dart prints around them: "PlatformException(code, Reason., null,
/// null)" reads "Reason.". The rest of [text] stays, so this suits log lines.
/// [withDetails] keeps an error's code and details, in brackets after it.
String plainErrorText(String text, {bool withDetails = false}) {
  if (!_errorSyntax.hasMatch(text)) return text;
  var plain = _unwrapExceptions(
    text,
    fromCode: (code) => _messageFromCode(code, fallback: 'Unknown error'),
    withDetails: withDetails,
  );
  plain = plain
      .replaceAll(_wrapperInText, '')
      .replaceAllMapped(_timeoutInText, (m) => 'Timed out after ${m[1]}')
      .replaceAll('(OS Error: ', '(');
  if (!withDetails) plain = plain.replaceAll(_errnoInText, '');
  plain = plain.trimRight();
  return plain.isEmpty ? text : plain;
}

final _errorSyntax = RegExp(
  r'Exception|Error: |Bad state: |Invalid argument\(s\): ',
);
const _errorClass = r'(?:[a-z]\w*\.)*[A-Z]\w*(?:Exception|Error)';
final _wrapperInText = RegExp(
  '(?<![\\w.\$/])(?:$_errorClass|Exception|Bad state|'
  r'Invalid argument\(s\)):\s+',
);
final _leadingWrapper = RegExp(
  '^(?:$_errorClass|'
  r'[Ee]xception|[Ee]rror|ERROR|Bad state|Invalid argument\(s\))\s*:\s*',
);
final _timeoutInText = RegExp(
  r'TimeoutException after (\d+:\d+:\d+)(?:\.\d+)?(?:: Future not completed)?',
);
final _errnoInText = RegExp(r', errno = \d+');

String _sanitizeText(String raw, {required String fallback}) {
  if (!_isMeaningful(raw)) return fallback;
  if (isKeyringErrorMessage(raw)) return keyringErrorMessage;

  var message = _unwrapExceptions(
    raw.trim(),
    fromCode: (code) => _messageFromCode(code, fallback: fallback),
  );
  if (message == fallback) return fallback;

  final lower = message.toLowerCase();
  if (lower.contains('socketexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('connection refused') ||
      lower.contains('network is unreachable')) {
    return connectionErrorMessage;
  }
  if (lower.contains('timeoutexception') ||
      lower.contains('timed out') ||
      lower.contains('timeout') ||
      lower.contains('deadline exceeded')) {
    return timedOutErrorMessage;
  }
  if (lower.contains('missingpluginexception') ||
      lower.contains('no implementation found for method') ||
      lower.contains('channel-error') ||
      lower.contains('unable to establish connection on channel') ||
      lower.contains('null check operator used on a null value') ||
      lower.contains('lateinitializationerror') ||
      lower.contains('nosuchmethoderror') ||
      lower.contains('is not a subtype of') ||
      lower.contains("instance of '")) {
    return fallback;
  }

  final stackStart = message.indexOf(
    RegExp(r'\n\s*(?:#\d+|at\s+\S+|<asynchronous suspension>)'),
  );
  if (stackStart >= 0) message = message.substring(0, stackStart);

  message = message
      .replaceFirst(RegExp(r'\s*\(OS Error:.*$', dotAll: true), '')
      .replaceFirst(
        RegExp(
          r',\s*(?:path|source|target|uri)\s*=\s*.*$',
          caseSensitive: false,
          dotAll: true,
        ),
        '',
      )
      .replaceFirst(
        RegExp(r',\s*errno\s*=\s*\d+.*$', caseSensitive: false),
        '',
      );

  message = _stripLeadingWrappers(
    message.replaceAll(_wrapperInText, ''),
  ).replaceAll(RegExp(r'\s+'), ' ').trim();
  message = message.replaceFirst(RegExp(r'^[,;:\s]+'), '').trim();

  if (!_isMeaningful(message) ||
      message.toLowerCase().contains('platformexception')) {
    return fallback;
  }

  const maxLength = 240;
  if (message.length > maxLength) {
    final shortened = message.substring(0, maxLength);
    final lastSpace = shortened.lastIndexOf(' ');
    message =
        '${shortened.substring(0, lastSpace > 160 ? lastSpace : maxLength)}…';
  }
  return message;
}

final _exceptionCall = RegExp(r'(?<![\w.])([A-Z]\w*Exception)\(');

/// Puts what each "SomeException(...)" in [text] says in its place. A platform
/// error without a message reads as [fromCode] of its code.
String _unwrapExceptions(
  String text, {
  required String Function(String code) fromCode,
  bool withDetails = false,
}) {
  final out = StringBuffer();
  var from = 0;
  for (final match in _exceptionCall.allMatches(text)) {
    // Part of the exception before it.
    if (match.start < from) continue;
    out.write(text.substring(from, match.start));
    var depth = 1;
    var end = match.end;
    for (; end < text.length && depth > 0; end++) {
      final char = text[end];
      if (char == '(') depth++;
      if (char == ')') depth--;
    }
    // A cut off text has no closing bracket.
    final body = text.substring(match.end, depth == 0 ? end - 1 : end);
    final parts = match[1] == 'PlatformException'
        ? _platformParts(body)
        : _ownExceptionParts(body);
    final message = parts.message;
    out.write(
      message == null
          ? fromCode(parts.code)
          : _unwrapExceptions(
              message,
              fromCode: fromCode,
              withDetails: withDetails,
            ),
    );
    if (withDetails) {
      final details = [
        if (message != null && parts.code.isNotEmpty) parts.code,
        ?parts.details,
      ];
      if (details.isNotEmpty) out.write(' [${details.join(', ')}]');
    }
    from = end;
  }
  out.write(text.substring(from));
  return out.toString();
}

typedef _ErrorParts = ({String code, String? message, String? details});

final _trailingNulls = RegExp(r'(?:,\s*null)+$');

/// Where a platform error's message ends and its details start. Both are
/// free text, so this takes a finished sentence, or details that look like
/// data, a class name or a CONSTANT. Other commas belong to the message.
final _detailsStart = RegExp(
  r'(?<=[.!?]),\s+|'
  r',\s+(?=[{\[]|null,|(?:[a-z]\w*\.)+[A-Z]|[A-Z][A-Z0-9]*_[A-Z0-9_]+\b)',
);

/// The parts of "code, message, details, stack trace".
_ErrorParts _platformParts(String body) {
  final comma = body.indexOf(',');
  if (comma < 0) return (code: body.trim(), message: null, details: null);
  final rest = body
      .substring(comma + 1)
      .trim()
      .replaceFirst(_trailingNulls, '');
  final split = _detailsStart.firstMatch(rest);
  final message = split == null ? rest : rest.substring(0, split.start);
  final details = split == null
      ? ''
      : rest.substring(split.end).replaceFirst(RegExp(r'^null,\s*'), '').trim();
  return (
    code: body.substring(0, comma).trim(),
    message: _isMeaningful(message) ? message.trim() : null,
    details: details.isEmpty ? null : details,
  );
}

/// The parts of the app's own exceptions: "kind", "kind: message" or
/// "kind, details". Anything else is a message.
_ErrorParts _ownExceptionParts(String body) {
  final match = RegExp(
    r'^([a-z]\w*)(?:(:|,)\s*(.*))?$',
    dotAll: true,
  ).firstMatch(body.trim());
  if (match == null) return (code: '', message: body.trim(), details: null);
  final rest = match[3];
  return (
    code: match[1]!,
    message: match[2] == ':' && _isMeaningful(rest) ? rest : null,
    details: match[2] == ',' ? rest : null,
  );
}

String _messageFromCode(String code, {required String fallback}) {
  final normalized = code
      .trim()
      .replaceAll(RegExp(r'''^["']|["']$'''), '')
      .replaceAllMapped(RegExp('([a-z])([A-Z])'), (m) => '${m[1]}_${m[2]}')
      .toLowerCase()
      .replaceAll('-', '_');
  const genericCodes = {
    '',
    'error',
    'err',
    'failed',
    'failure',
    'unknown',
    'exception',
    'internal',
    'internal_error',
    'platform_error',
    'channel_error',
    'unavailable',
    '_1',
  };
  if (genericCodes.contains(normalized) ||
      RegExp(r'^\d+$').hasMatch(normalized)) {
    return fallback;
  }
  if (normalized.contains('cancel')) return cancelledErrorMessage;

  final words = normalized
      .replaceFirst(RegExp(r'^(?:error|err)_'), '')
      .replaceAll(RegExp(r'_+'), ' ')
      .trim();
  if (words.isEmpty) return fallback;
  return '${words[0].toUpperCase()}${words.substring(1)}';
}

String _stripLeadingWrappers(String value) {
  var message = value.trim();
  while (_leadingWrapper.hasMatch(message)) {
    message = message.replaceFirst(_leadingWrapper, '').trim();
  }
  return message;
}

bool _isMeaningful(String? value) {
  if (value == null) return false;
  final normalized = value.trim().toLowerCase();
  return normalized.isNotEmpty &&
      normalized != 'null' &&
      normalized != 'none' &&
      normalized != 'unknown' &&
      normalized != 'error';
}
