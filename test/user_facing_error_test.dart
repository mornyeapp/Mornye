import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/user_facing_error.dart';

void main() {
  test('only a 429 of its own means too many requests', () {
    for (final message in [
      'HTTP 429',
      'status 429: slow down',
      'Rate limit reached',
      'Too Many Requests',
    ]) {
      expect(isRateLimitMessage(message), isTrue, reason: message);
    }
    for (final message in ['Song 1429077 not found', 'File 5a429f is gone']) {
      expect(isRateLimitMessage(message), isFalse, reason: message);
    }
  });

  group('userFacingErrorMessage', () {
    test('hides an empty generic PlatformException', () {
      expect(
        userFacingErrorMessage(
          PlatformException(code: 'ERROR'),
          fallback: 'Could not save metadata',
        ),
        'Could not save metadata',
      );
      expect(
        userFacingErrorMessage(
          'PlatformException(ERROR, null, null, null)',
          fallback: 'Could not save metadata',
        ),
        'Could not save metadata',
      );
    });

    test('keeps a meaningful PlatformException message', () {
      expect(
        userFacingErrorMessage(
          PlatformException(
            code: 'write_failed',
            message: 'The selected file is not writable',
          ),
        ),
        'The selected file is not writable',
      );
      expect(
        userFacingErrorMessage(
          'PlatformException(ERROR, The selected file is not writable, null, null)',
        ),
        'The selected file is not writable',
      );
    });

    test('turns a meaningful platform code into readable text', () {
      expect(
        userFacingErrorMessage(PlatformException(code: 'permission_denied')),
        'Permission denied',
      );
    });

    test('removes exception wrappers, paths, and stack traces', () {
      expect(
        userFacingErrorMessage(
          "Exception: FileSystemException: Cannot open file, path = '/secret/song.flac'\n#0 internalCall",
        ),
        'Cannot open file',
      );
    });

    test('maps connectivity and internal implementation errors', () {
      expect(
        userFacingErrorMessage('SocketException: Failed host lookup: api.test'),
        'Unable to connect. Check your internet connection.',
      );
      expect(
        userFacingErrorMessage('Exception: context deadline exceeded'),
        'The request timed out. Please try again.',
      );
      expect(
        userFacingErrorMessage(
          'MissingPluginException(No implementation found for method save)',
          fallback: 'Could not save metadata',
        ),
        'Could not save metadata',
      );
    });

    test('preserves an ordinary backend error', () {
      expect(
        userFacingErrorMessage('Song not found on any service'),
        'Song not found on any service',
      );
    });
  });

  test('common failures are told in the language of the app', () {
    final l10n = lookupAppLocalizations(const Locale('id'));
    expect(
      l10n.errorMessage('SocketException: Failed host lookup: api.test'),
      l10n.errorNoConnection,
    );
    expect(
      l10n.errorMessage('context deadline exceeded'),
      l10n.networkErrorTimeout,
    );
    expect(l10n.errorMessage(null), l10n.errorOperationFailed);
    expect(
      l10n.errorMessage(PlatformException(code: 'CANCELLED')),
      l10n.errorCancelled,
    );
    expect(
      l10n.errorMessage(null, fallback: 'Could not save'),
      'Could not save',
    );
    expect(l10n.errorMessage('Song not found'), 'Song not found');
  });
}
