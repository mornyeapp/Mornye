import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/music_playback_deck.dart'
    show UsbDsdUnavailable;
import 'package:mornye/services/music_player_runtime.dart' show UnplayableSong;
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;

/// Why the playing song stopped. A Material phone names a direct USB output
/// problem as its settings row does, else says the song failed.
String _playbackErrorText(BuildContext context, String message) {
  final l10n = context.l10n;
  if (message.contains('software_volume_dsd')) return l10n.usbSoftwareVolumeDsd;
  if (message.contains('software_volume_failed')) {
    return l10n.usbSoftwareVolumeFailed;
  }
  if (!materialPhoneLayout(context)) {
    return l10n.snackbarCannotOpenFile(context.friendlyError(message));
  }
  // The deck's own messages for an unavailable USB output.
  if (message.contains(UsbDsdUnavailable().message)) {
    return l10n.usbDsdUnsupported;
  }
  if (message.contains('DAC hardware volume unavailable')) {
    return l10n.usbVolumeUnavailable;
  }
  if (message.contains('Direct USB output changed')) {
    return l10n.usbBitPerfectRouteChanged;
  }
  return l10n.snackbarPlaybackFailed(context.friendlyError(message));
}

/// Receives transient playback feedback across all foreground app routes.
class PlaybackFeedback extends ConsumerStatefulWidget {
  const PlaybackFeedback({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<PlaybackFeedback> createState() => _PlaybackFeedbackState();
}

class _PlaybackFeedbackState extends ConsumerState<PlaybackFeedback> {
  StreamSubscription<void>? _subscription;
  StreamSubscription<UnplayableSong>? _unplayableSubscription;
  StreamSubscription<String>? _missingSubscription;
  int _subscriptionRevision = 0;
  Timer? _errorTimer;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _errorNotice;

  /// Names the format of the song playback stopped on; that failure needs
  /// no other notice while it shows.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _formatNotice;

  /// The error notice may still wait behind another message's exit, where
  /// its own `close` would hide the wrong message.
  void _closeErrorNotice() {
    final notice = _errorNotice;
    _errorNotice = null;
    if (notice != null) closeAppSnackBar(context, notice);
  }

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      playbackStateProvider.select((state) => state.value?.errorMessage),
      (previous, message) {
        if (message == previous || !mounted) return;
        _errorTimer?.cancel();
        _closeErrorNotice();
        if (message == null) return;
        // A quick track change can replace a failed preparation immediately.
        // Report only an error that still belongs to the current playback.
        _errorTimer = Timer(const Duration(milliseconds: 350), () {
          if (!mounted ||
              _formatNotice != null ||
              WidgetsBinding.instance.lifecycleState !=
                  AppLifecycleState.resumed ||
              ref.read(playbackStateProvider).value?.errorMessage != message) {
            return;
          }
          final notice = _errorNotice = showAppSnackBar(
            context,
            content: Text(_playbackErrorText(context, message)),
          );
          unawaited(
            notice.closed.then((_) {
              if (identical(_errorNotice, notice)) _errorNotice = null;
            }),
          );
        });
      },
    );
    ref.listenManual(musicPlayerRuntimeProvider, (_, runtime) {
      final revision = ++_subscriptionRevision;
      unawaited(_subscription?.cancel());
      _subscription = runtime.mutedPlaybackEvents.listen((_) {
        if (!mounted ||
            revision != _subscriptionRevision ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) {
          return;
        }
        showAppSnackBar(
          context,
          content: Text(context.l10n.snackbarPlaybackMuted),
        );
      });
      unawaited(_unplayableSubscription?.cancel());
      _unplayableSubscription = runtime.unplayableSongs.listen((song) {
        if (!mounted ||
            revision != _subscriptionRevision ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) {
          return;
        }
        _errorTimer?.cancel();
        _closeErrorNotice();
        final l10n = context.l10n;
        final notice = showAppSnackBar(
          context,
          content: Text(
            song.skipped
                ? l10n.snackbarPlaybackFormatUnsupportedSkipped(song.format)
                : l10n.snackbarPlaybackFormatUnsupported(song.format),
          ),
        );
        // A skipped song leaves no error; the next one may report its own.
        _formatNotice = song.skipped ? null : notice;
        unawaited(
          notice.closed.then((_) {
            if (identical(_formatNotice, notice)) _formatNotice = null;
          }),
        );
      });
      unawaited(_missingSubscription?.cancel());
      _missingSubscription = runtime.missingSongs.listen((title) {
        if (!mounted ||
            revision != _subscriptionRevision ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) {
          return;
        }
        showAppSnackBar(
          context,
          content: Text(context.l10n.snackbarPlaybackFileMissing(title)),
        );
      });
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _subscriptionRevision++;
    _errorTimer?.cancel();
    unawaited(_subscription?.cancel());
    unawaited(_unplayableSubscription?.cancel());
    unawaited(_missingSubscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
