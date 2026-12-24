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

    test('leaves the technical details of a platform error out', () {
      for (final (raw, plain) in [
        (
          'PlatformException(AndroidAudioError, Android could not play this '
              'audio., MEDIA_ERROR_UNKNOWN {what:1}, '
              'MEDIA_ERROR_UNSUPPORTED, null)',
          'Android could not play this audio.',
        ),
        (
          'PlatformException(open, No access to A, B (live).flac, '
              'java.io.IOException: denied, null)',
          'No access to A, B (live).flac',
        ),
        (
          'PlatformException(open, No access, null, java.lang.Error: x\n'
              '\tat a.b.C.d(C.kt:1))',
          'No access',
        ),
        (
          'Could not open: PlatformException(read_failed, null, null, null)',
          'Could not open: Read failed',
        ),
        ('PlatformException(AudioFocusDenied, null)', 'Audio focus denied'),
      ]) {
        expect(userFacingErrorMessage(raw), plain, reason: raw);
      }
    });

    test('says what an exception of the app holds', () {
      for (final (raw, plain) in [
        ('SampleException(unavailable: No phone is near)', 'No phone is near'),
        ('SampleException(decodeFailed)', 'Decode failed'),
        ('SampleException(decodeFailed, song.flac)', 'Decode failed'),
        (
          'Kept at song.flac: SampleException: disk full',
          'Kept at song.flac: disk full',
        ),
      ]) {
        expect(userFacingErrorMessage(raw), plain, reason: raw);
      }
      expect(
        userFacingErrorMessage(
          PlatformException(
            code: 'channel-error',
            message: 'Unable to establish connection on channel: "a.b".',
          ),
          fallback: 'Could not save',
        ),
        'Could not save',
      );
    });

    test('names the keyring for every failure of the Linux keyring', () {
      const lookup = 'secret_password_lookupv_sync: user interaction failed';
      for (final error in <Object>[
        PlatformException(code: 'Libsecret error', message: lookup),
        PlatformException(code: 'KeyringLocked', message: 'KeyringLocked'),
        PlatformException(code: 'Libsecret error', message: lookup).toString(),
        lookup,
      ]) {
        expect(userFacingErrorMessage(error), keyringErrorMessage);
      }
      expect(isKeyringErrorMessage('The client secret is wrong'), isFalse);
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

  test('a log line keeps its own words around a plain error', () {
    const audio =
        'Playback failed: PlatformException(AndroidAudioError, Android could '
        'not play this audio., MEDIA_ERROR_UNKNOWN {what:1}, '
        'MEDIA_ERROR_UNSUPPORTED, null) after 2 tries';
    expect(
      plainErrorText(audio),
      'Playback failed: Android could not play this audio. after 2 tries',
    );
    expect(
      plainErrorText(audio, withDetails: true),
      'Playback failed: Android could not play this audio. '
      '[AndroidAudioError, MEDIA_ERROR_UNKNOWN {what:1}, '
      'MEDIA_ERROR_UNSUPPORTED] after 2 tries',
    );
    for (final (raw, plain) in [
      (
        'Uncaught zone error: Bad state: No element', // The zone's own words.
        'Uncaught zone error: No element',
      ),
      (
        "Read failed: FileSystemException: Cannot open file, path = '/a' "
            '(OS Error: No such file, errno = 2)',
        "Read failed: Cannot open file, path = '/a' (No such file)",
      ),
      (
        'Lookup: TimeoutException after 0:00:10.000000: Future not completed',
        'Lookup: Timed out after 0:00:10',
      ),
      ('Cut off: PlatformException(code, The rest is', 'Cut off: The rest is'),
      ('Post-processing error: disk full', 'Post-processing error: disk full'),
      ('HTTP Error: 404', 'HTTP Error: 404'),
      ('Queue restored (12 songs)', 'Queue restored (12 songs)'),
    ]) {
      expect(plainErrorText(raw), plain, reason: raw);
    }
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
