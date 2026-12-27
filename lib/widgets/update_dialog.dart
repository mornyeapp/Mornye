import 'dart:async';
import 'dart:io' show exit;

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/services/update_checker.dart';
import 'package:mornye/services/apk_downloader.dart';
import 'package:mornye/services/desktop_diagnostics.dart';
import 'package:mornye/services/desktop_updater.dart';
import 'package:mornye/services/media_kit_playback_deck.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/update_progress_notifications.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialPhoneLayout, materialWideLayout;
import 'package:mornye/widgets/desktop/desktop_alert_panel.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';

class UpdateDialog extends StatefulWidget {
  final UpdateInfo updateInfo;
  final VoidCallback onDismiss;
  final VoidCallback onDisableUpdates;

  /// When true the dialog cannot be dismissed: the installed version is too
  /// many releases behind and updating is mandatory.
  final bool forced;

  /// Starts the download at once, for a notice whose Download was pressed.
  final bool startNow;

  const UpdateDialog({
    super.key,
    required this.updateInfo,
    required this.onDismiss,
    required this.onDisableUpdates,
    this.forced = false,
    this.startNow = false,
  });

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  /// The dialog on screen, which the buttons of update notices reach.
  static _UpdateDialogState? _open;

  /// The last finished download, which outlives its dialog.
  static ({String version, String path})? _ready;

  @override
  void initState() {
    super.initState();
    _open = this;
    if (widget.startNow) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _goOn());
    }
  }

  @override
  void dispose() {
    if (_open == this) _open = null;
    super.dispose();
  }

  /// Does what comes next: downloads, tries again, or installs.
  void _goOn() {
    if (!mounted || _isDownloading || _desktopFinish != null) return;
    unawaited(_downloadedPath == null ? _downloadAndInstall() : _install());
  }

  bool _isDownloading = false;
  double _progress = 0;
  String _statusText = '';

  /// Why the last attempt failed. Shown in the dialog, as a page message
  /// would sit behind it.
  String? _notice;

  // The phone sheet's own states: bytes in plain numbers, a download it can
  // stop, a failure it retries and a file it can hand to the installer again.
  int _received = 0;
  int _total = 0;
  bool _failed = false;
  bool _stopRequested = false;
  http.Client? _client;
  String? _downloadedPath;

  /// Room for a release's written notes; a bare commit list is cut here.
  static const int _changelogLimit = 8096;
  static final RegExp _whatsNewPattern = RegExp(
    r"###?\s*What'?s\s*New\s*\n",
    caseSensitive: false,
  );
  static final RegExp _cutoffPattern = RegExp(
    r'\n---|\n###?\s*Downloads',
    caseSensitive: false,
  );
  static final RegExp _sectionPattern = RegExp(r'^#{1,3}\s*(.+)$');
  static final RegExp _listPattern = RegExp(r'^[-*]\s+(.+)$');
  static final RegExp _subListPattern = RegExp(r'^\s+[-*]\s+(.+)$');
  static final RegExp _boldPattern = RegExp(r'\*\*([^*]+)\*\*');
  // *Emphasis*, but not a lone asterisk such as in "2 * 3".
  static final RegExp _emphasisPattern = RegExp(
    r'(?<![*\w])\*([^*\s][^*]*)\*(?![*\w])',
  );
  static final RegExp _codePattern = RegExp(r'`([^`]+)`');

  /// Set once a desktop update needs one more step from the user: quitting
  /// (macOS) or restarting (Linux AppImage).
  _DesktopFinish? _desktopFinish;

  bool get _opensReleasePage {
    final info = widget.updateInfo;
    if (info.installKind == UpdateInstallKind.apk) {
      return info.apkDownloadUrl == null;
    }
    return !info.hasDesktopPackage;
  }

  Future<void> _openReleasePage() async {
    setState(() => _notice = null);
    final uri = Uri.tryParse(widget.updateInfo.downloadUrl);
    var opened = false;
    try {
      opened =
          uri != null &&
          await canLaunchUrl(uri) &&
          await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!mounted) return;
    if (!opened) {
      setState(() => _notice = context.l10n.announcementUnableToOpenLink);
    } else if (!widget.forced) {
      Navigator.pop(context);
    }
  }

  Future<void> _downloadAndInstall() async {
    if (_opensReleasePage) {
      await _openReleasePage();
      return;
    }
    if (widget.updateInfo.hasDesktopPackage) {
      await _downloadAndInstallDesktop();
      return;
    }
    final apkUrl = widget.updateInfo.apkDownloadUrl!;
    final phone = materialPhoneLayout(context);

    setState(() {
      _isDownloading = true;
      _progress = 0;
      _received = 0;
      _total = 0;
      _failed = false;
      _statusText = context.l10n.updateStartingDownload;
      _notice = null;
    });

    final notificationService = NotificationService();
    // Closing the client is how Cancel stops the transfer; the part file
    // stays, so the next attempt resumes.
    final client = http.Client();
    _client = client;

    // Without a foreground service the download freezes when the screen
    // turns off; its notification then carries the progress.
    await notificationService.beginUpdateDownloadWork(
      version: widget.updateInfo.version,
    );
    final progressNotifications = UpdateProgressNotifications(
      (received, total) => notificationService.showUpdateDownloadProgress(
        version: widget.updateInfo.version,
        received: received,
        total: total,
      ),
    );
    final String? filePath;
    try {
      filePath = await ApkDownloader.downloadApk(
        url: apkUrl,
        version: widget.updateInfo.version,
        expectedSha256: widget.updateInfo.apkSha256,
        client: client,
        onProgress: (received, total) {
          if (mounted) {
            setState(() {
              _received = received;
              _total = total;
              _progress = total > 0 ? received / total : 0;
              final receivedMB = formatMegabytes(received);
              final totalMB = formatMegabytes(total);
              _statusText = '$receivedMB / $totalMB MB';
            });
          }
          progressNotifications.update(received, total);
        },
      );
    } finally {
      client.close();
      _client = null;
      await progressNotifications.finish();
      await notificationService.endBackgroundWork(
        NotificationService.updateDownloadWorkKind,
      );
    }
    final stopped = _stopRequested;
    _stopRequested = false;

    // A file finished just as Cancel came is not installed either.
    if (filePath != null && !stopped) {
      _ready = (version: widget.updateInfo.version, path: filePath);
      await notificationService.cancelUpdateNotification();

      await notificationService.showUpdateDownloadComplete(
        version: widget.updateInfo.version,
      );

      if (mounted) {
        if (phone) {
          // The sheet stays behind the installer: backing out of it finds
          // Install, not a second download.
          setState(() {
            _isDownloading = false;
            _downloadedPath = filePath;
          });
        } else if (widget.forced) {
          // Keep the mandatory dialog up behind the installer so backing out
          // of the install cannot bypass it; allow a retry.
          setState(() {
            _isDownloading = false;
            _statusText = '';
          });
        } else {
          Navigator.pop(context);
        }
      }

      await ApkDownloader.installApk(filePath);
    } else if (stopped) {
      await notificationService.cancelUpdateNotification();
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _statusText = '';
        });
      }
    } else {
      await notificationService.cancelUpdateNotification();

      await notificationService.showUpdateDownloadFailed(
        version: widget.updateInfo.version,
      );

      if (mounted) {
        setState(() {
          _isDownloading = false;
          _failed = true;
          _statusText = context.l10n.updateDownloadFailed;
          _notice = context.l10n.updateFailedMessage;
        });
      }
    }
  }

  /// Stops the download: the phone sheet returns to its first state, a
  /// dialog is closing.
  void _stopDownload() {
    _stopRequested = true;
    _client?.close();
  }

  Future<void> _install() async {
    final path = _downloadedPath;
    if (path != null) await ApkDownloader.installApk(path);
  }

  Future<void> _downloadAndInstallDesktop() async {
    final info = widget.updateInfo;
    // As on Android, closing the client is how Cancel stops the transfer;
    // the updater then removes its part file.
    final client = http.Client();
    _client = client;
    final updater = DesktopUpdater(client: client);
    setState(() {
      _isDownloading = true;
      _progress = 0;
      _statusText = context.l10n.updateStartingDownload;
      _notice = null;
    });

    try {
      final file = await updater
          .download(
            info,
            onProgress: (received, total) {
              if (!mounted) return;
              setState(() {
                _progress = total > 0 ? received / total : 0;
                _statusText =
                    '${formatMegabytes(received)} / ${formatMegabytes(total)} MB';
              });
            },
          )
          .whenComplete(() {
            client.close();
            _client = null;
          });
      if (_stopRequested || !mounted) {
        _stopRequested = false;
        return;
      }

      switch (info.installKind) {
        case UpdateInstallKind.windowsInstaller:
          setState(() => _statusText = context.l10n.updateStartingInstaller);
          await updater.startWindowsInstaller(file);
          // The installer waits for this process to close its files. A
          // planned quit, so the next launch reports no crash.
          await _quitForUpdate();
        case UpdateInstallKind.macosDiskImage:
          await updater.openDiskImage(file);
          if (mounted) {
            setState(() {
              _isDownloading = false;
              _desktopFinish = _DesktopFinish.quit;
            });
          }
        case UpdateInstallKind.linuxAppImage:
          await updater.replaceAppImage(file, info.appImagePath!);
          if (mounted) {
            setState(() {
              _isDownloading = false;
              _desktopFinish = _DesktopFinish.restart;
            });
          }
        case UpdateInstallKind.apk:
        case UpdateInstallKind.releasePage:
          break;
      }
    } catch (_) {
      // DesktopUpdater logs the cause.
      final stopped = _stopRequested;
      _stopRequested = false;
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _statusText = stopped ? '' : context.l10n.updateDownloadFailed;
        if (!stopped) _notice = context.l10n.updateFailedMessage;
      });
    }
  }

  Future<void> _finishDesktopUpdate() async {
    if (_desktopFinish == _DesktopFinish.restart) {
      await DesktopUpdater().restartAppImage(widget.updateInfo.appImagePath!);
    }
    await _quitForUpdate();
  }

  /// `exit` asks nobody, so the audio device is given back here.
  Future<Never> _quitForUpdate() async {
    if (isDesktopPlatform) {
      await MediaKitPlaybackDeck.releaseOutputs();
      DesktopDiagnostics.instance?.endSession();
    }
    exit(0);
  }

  /// The main action's label and press, shared by both layouts.
  String _primaryLabel(BuildContext context) => switch (_desktopFinish) {
    _DesktopFinish.restart => context.l10n.updateRestartNow,
    _DesktopFinish.quit => context.l10n.updateQuitApp,
    null =>
      _opensReleasePage
          ? context.l10n.updateViewRelease
          : context.l10n.updateDownloadInstall,
  };

  VoidCallback get _primaryAction =>
      _desktopFinish != null ? _finishDesktopUpdate : _downloadAndInstall;

  void _later() {
    widget.onDismiss();
    Navigator.pop(context);
  }

  void _dontRemind() {
    widget.onDisableUpdates();
    Navigator.pop(context);
  }

  /// A column that moves to its new height when the prompt says something
  /// else, instead of jumping there.
  Widget _eased(List<Widget> children) {
    final motion = AppMotion.surface(context);
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
    return AnimatedSize(
      duration: motion.duration,
      curve: motion.curve,
      alignment: Alignment.topCenter,
      child: SizedBox(width: double.infinity, child: column),
    );
  }

  /// A Mornye computer shows the update as an alert panel: the app mark, a
  /// small title and note, the notes in a thin-bordered box and push buttons.
  Widget _buildDesktopPanel(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(
      fontSize: 11,
      color: colorScheme.onSurfaceVariant,
    );
    final border = Border.all(
      color: colorScheme.onSurface.withValues(alpha: 0.15),
    );
    final Widget body;
    if (_isDownloading) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.l10n.updateDownloading, style: small),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: AppProgressIndicator.linear(
              value: _progress,
              minHeight: 4,
              trackColor: colorScheme.onSurface.withValues(alpha: 0.1),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: Text(_statusText, style: small)),
              Text('${(_progress * 100).toInt()}%', style: small),
            ],
          ),
        ],
      );
    } else if (_desktopFinish != null) {
      body = Text(
        _desktopFinish == _DesktopFinish.restart
            ? context.l10n.updateReadyToRestart
            : context.l10n.updateMacInstallHint,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontSize: 12,
          color: colorScheme.onSurface,
        ),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.updateWhatsNew,
            style: small?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Container(
            constraints: const BoxConstraints(maxHeight: 180),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: border,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: SizedBox(
                width: double.infinity,
                child: Text(
                  _formatChangelog(
                    widget.updateInfo.changelog,
                    context.l10n.updateSeeReleaseNotes,
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    height: 1.4,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    final versions =
        'v${AppInfo.displayVersion} → v${widget.updateInfo.version}';
    return PopScope(
      canPop: !widget.forced,
      child: DesktopAlertPanel(
        icon: const DesktopAlertAppMark(),
        title: widget.forced
            ? context.l10n.updateRequiredTitle
            : context.l10n.updateAvailable,
        message: widget.forced
            ? context.l10n.updateRequiredNotice(
                widget.updateInfo.releasesBehind,
              )
            : '${context.l10n.updateNewVersionReady}\n$versions',
        messageColor: widget.forced ? colorScheme.error : null,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.forced) ...[
              Text(versions, style: small),
              const SizedBox(height: 12),
            ],
            _eased([
              body,
              if (!_isDownloading && _notice != null) ...[
                const SizedBox(height: 8),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _notice!,
                    style: small?.copyWith(color: colorScheme.error),
                  ),
                ),
              ],
            ]),
          ],
        ),
        leadingActions: [
          if (!widget.forced && !_isDownloading && _desktopFinish == null)
            DesktopPushButton(
              label: context.l10n.updateDontRemind,
              onPressed: _dontRemind,
            ),
        ],
        actions: [
          if (_isDownloading) ...[
            if (!widget.forced)
              DesktopPushButton(
                label: context.l10n.dialogCancel,
                onPressed: () => Navigator.pop(context),
              ),
          ] else ...[
            if (!widget.forced)
              DesktopPushButton(
                label: context.l10n.updateLater,
                onPressed: _later,
              ),
            DesktopPushButton(
              accent: true,
              label: _primaryLabel(context),
              onPressed: _primaryAction,
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (materialPhoneLayout(context)) return _buildPhoneSheet(context);
    // Closing a dialog mid-download stops the download, whether by Cancel,
    // Escape or a click beside it; a required update cannot be closed.
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _client != null) _stopDownload();
      },
      child: _buildDialog(context),
    );
  }

  Widget _buildDialog(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (isDesktopPlatform && context.isMornye) {
      return _buildDesktopPanel(context);
    }
    if (materialPhoneLayout(context)) return _buildPhoneSheet(context);
    if (materialWideLayout(context)) return _buildWidePrompt(context);
    final notice = Text(
      widget.forced
          ? context.l10n.updateRequiredNotice(widget.updateInfo.releasesBehind)
          : context.l10n.updateNewVersionReady,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: widget.forced ? colorScheme.error : colorScheme.onSurfaceVariant,
      ),
    );
    final title = Text(
      widget.forced
          ? context.l10n.updateRequiredTitle
          : context.l10n.updateAvailable,
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
    );

    return PopScope(
      canPop: !widget.forced,
      child: AppDialogSurface(
        backgroundColor: colorScheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        child: ConstrainedBox(
          // Keeps the changelog column readable on tablets/landscape.
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _eased([
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      Icons.system_update_rounded,
                      color: colorScheme.onPrimaryContainer,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [title, const SizedBox(height: 2), notice],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                // Material's version chips carry their own containers, so
                // the row is not boxed a second time.
                decoration: context.isMornye
                    ? BoxDecoration(
                        color: MornyeTheme.controlFill(context),
                        borderRadius: BorderRadius.circular(16),
                      )
                    : null,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: _VersionChip(
                        version: AppInfo.displayVersion,
                        label: context.l10n.updateCurrent,
                        colorScheme: colorScheme,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 20,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: _VersionChip(
                        version: widget.updateInfo.version,
                        label: context.l10n.updateNew,
                        colorScheme: colorScheme,
                        isNew: true,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              if (_isDownloading) ...[
                Container(
                  padding: context.isMornye
                      ? const EdgeInsets.all(16)
                      : EdgeInsets.zero,
                  decoration: context.isMornye
                      ? BoxDecoration(
                          color: MornyeTheme.controlFill(context),
                          borderRadius: BorderRadius.circular(16),
                        )
                      : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          AppLoadingIndicator(
                            size: 20,
                            strokeWidth: 2,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          Text(
                            context.l10n.updateDownloading,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: AppProgressIndicator.linear(
                          value: _progress,
                          minHeight: 6,
                          trackColor: colorScheme.surfaceContainerHighest,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _statusText,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                          Text(
                            '${(_progress * 100).toInt()}%',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ] else if (_desktopFinish != null) ...[
                Text(
                  _desktopFinish == _DesktopFinish.restart
                      ? context.l10n.updateReadyToRestart
                      : context.l10n.updateMacInstallHint,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ] else ...[
                Text(
                  context.l10n.updateWhatsNew,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Container(
                  constraints: const BoxConstraints(maxHeight: 180),
                  // The scroll well uses the next tonal step above the
                  // dialog surface.
                  decoration: BoxDecoration(
                    color: context.isMornye
                        ? MornyeTheme.controlFill(context)
                        : colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      _formatChangelog(
                        widget.updateInfo.changelog,
                        context.l10n.updateSeeReleaseNotes,
                      ),
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(height: 1.5),
                    ),
                  ),
                ),
              ],
              if (!_isDownloading && _notice != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _notice!,
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: colorScheme.error),
                  ),
                ),
              ],
              const SizedBox(height: 24),

              if (_isDownloading)
                SizedBox(
                  width: double.infinity,
                  child: widget.forced
                      ? const SizedBox.shrink()
                      : AppDialogAction(
                          outlined: true,
                          onPressed: () => Navigator.pop(context),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          child: Text(context.l10n.dialogCancel),
                        ),
                )
              else
                Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: AppActionButton(
                        onPressed: _desktopFinish != null
                            ? _finishDesktopUpdate
                            : _downloadAndInstall,
                        icon: Icon(switch (_desktopFinish) {
                          _DesktopFinish.restart => Icons.restart_alt_rounded,
                          _DesktopFinish.quit => Icons.exit_to_app_rounded,
                          null =>
                            _opensReleasePage
                                ? Icons.open_in_new_rounded
                                : Icons.download_rounded,
                        }, size: 20),
                        label: Text(switch (_desktopFinish) {
                          _DesktopFinish.restart =>
                            context.l10n.updateRestartNow,
                          _DesktopFinish.quit => context.l10n.updateQuitApp,
                          null =>
                            _opensReleasePage
                                ? context.l10n.updateViewRelease
                                : context.l10n.updateDownloadInstall,
                        }),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                    if (!widget.forced) const SizedBox(height: 8),
                    if (!widget.forced)
                      Row(
                        children: [
                          Expanded(
                            child: AppDialogAction(
                              onPressed: () {
                                widget.onDisableUpdates();
                                Navigator.pop(context);
                              },
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                              ),
                              child: Text(
                                context.l10n.updateDontRemind,
                                style: TextStyle(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: AppDialogAction(
                              outlined: true,
                              onPressed: () {
                                widget.onDismiss();
                                Navigator.pop(context);
                              },
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                              ),
                              child: Text(context.l10n.updateLater),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
            ]),
          ),
        ),
      ),
    );
  }

  /// A Material update prompt on a tablet or a computer: the phone sheet's
  /// badge, version step and headed notes, its actions at the end with
  /// the install filled. Enter installs; Escape closes it unless required.
  Widget _buildWidePrompt(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final colorScheme = Theme.of(context).colorScheme;
    final forced = widget.forced;
    final finish = _desktopFinish;
    final notice = _isDownloading ? null : _notice;
    final Widget body;
    if (_isDownloading) {
      body = PromptProgress(
        value: _progress > 0 ? _progress : null,
        label: _statusText,
        semanticsLabel: l10n.updateDownloading,
      );
    } else if (finish != null) {
      body = Text(
        finish == _DesktopFinish.restart
            ? l10n.updateReadyToRestart
            : l10n.updateMacInstallHint,
      );
    } else {
      // The notes scroll in their own room, so the actions stay in view.
      body = ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 320),
        child: SingleChildScrollView(
          child: _ReleaseNotes(
            sections: _changelogSections(widget.updateInfo.changelog),
          ),
        ),
      );
    }
    return PopScope(
      canPop: !forced,
      child: AppAlertDialog(
        icon: Icon(
          notice != null
              ? Icons.error_outline_rounded
              : finish != null
              ? Icons.download_done_rounded
              : Icons.system_update_rounded,
          color: forced || notice != null ? colorScheme.error : null,
        ),
        title: Text(forced ? l10n.updateRequiredTitle : l10n.updateAvailable),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              forced
                  ? l10n.updateRequiredNotice(widget.updateInfo.releasesBehind)
                  : l10n.updateNewVersionReady,
            ),
            SizedBox(height: tokens.gapLg),
            _VersionStep(
              current: AppInfo.displayVersion,
              next: widget.updateInfo.version,
            ),
            SizedBox(height: tokens.gapXl),
            Flexible(
              child: _eased([
                Flexible(child: body),
                if (notice != null) ...[
                  SizedBox(height: tokens.gapLg),
                  PromptNotice(notice),
                ],
              ]),
            ),
          ],
        ),
        actions: [
          if (_isDownloading) ...[
            if (!forced)
              AppDialogAction(
                onPressed: () => Navigator.pop(context),
                child: Text(l10n.dialogCancel),
              ),
          ] else ...[
            if (!forced) ...[
              AppDialogAction(
                onPressed: _dontRemind,
                style: TextButton.styleFrom(
                  foregroundColor: colorScheme.onSurfaceVariant,
                ),
                child: Text(l10n.updateDontRemind),
              ),
              AppDialogAction(onPressed: _later, child: Text(l10n.updateLater)),
            ],
            AppDialogAction(
              filled: true,
              isDefault: true,
              onPressed: _primaryAction,
              child: Text(_primaryLabel(context)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPhoneSheet(BuildContext context) => UpdatePromptSheet(
    info: widget.updateInfo,
    forced: widget.forced,
    phase: _isDownloading
        ? UpdateSheetPhase.downloading
        : _downloadedPath != null
        ? UpdateSheetPhase.ready
        : _failed
        ? UpdateSheetPhase.failed
        : UpdateSheetPhase.offer,
    offerLabel: _primaryLabel(context),
    onPrimary: _downloadedPath != null ? _install : _primaryAction,
    received: _received,
    total: _total,
    notice: _notice,
    onCancel: _stopDownload,
    onLater: _later,
    onDontRemind: _dontRemind,
  );

  /// The release's own notes, after "What's New" and before the downloads.
  static List<String> _changelogLines(String changelog) {
    var content = changelog;

    final whatsNewMatch = _whatsNewPattern.firstMatch(content);
    if (whatsNewMatch != null) {
      content = content.substring(whatsNewMatch.end);
    }

    final cutoffMatch = _cutoffPattern.firstMatch(content);
    if (cutoffMatch != null) {
      content = content.substring(0, cutoffMatch.start);
    }
    return content.split('\n');
  }

  static String _plainItem(String text) => text
      .replaceAllMapped(_boldPattern, (m) => m.group(1) ?? '')
      .replaceAllMapped(_emphasisPattern, (m) => m.group(1) ?? '')
      .replaceAllMapped(_codePattern, (m) => m.group(1) ?? '');

  /// The notes as headed lists, such as Added, Improved and Fixed.
  static List<_NotesSection> _changelogSections(String changelog) {
    final sections = <_NotesSection>[];
    var length = 0;
    for (var line in _changelogLines(changelog)) {
      line = line.trim();
      if (line.isEmpty) continue;
      final sectionMatch = _sectionPattern.firstMatch(line);
      if (sectionMatch != null) {
        final section = sectionMatch.group(1)?.trim();
        if (section != null && section.isNotEmpty) {
          sections.add((title: section, items: []));
        }
        continue;
      }
      final listMatch = _listPattern.firstMatch(line);
      if (listMatch == null) continue;
      final item = _plainItem(listMatch.group(1) ?? '');
      length += item.length;
      if (length > _changelogLimit) break;
      if (sections.isEmpty) sections.add((title: null, items: []));
      sections.last.items.add(item);
    }
    return [
      for (final section in sections)
        if (section.items.isNotEmpty) section,
    ];
  }

  String _formatChangelog(String changelog, String emptyFallback) {
    final lines = _changelogLines(changelog);
    final formattedLines = <String>[];

    for (var line in lines) {
      line = line.trim();
      if (line.isEmpty) continue;

      final sectionMatch = _sectionPattern.firstMatch(line);
      if (sectionMatch != null) {
        final section = sectionMatch.group(1)?.trim();
        if (section != null && section.isNotEmpty) {
          if (formattedLines.isNotEmpty) formattedLines.add('');
          formattedLines.add(section);
        }
        continue;
      }

      final listMatch = _listPattern.firstMatch(line);
      if (listMatch != null) {
        var itemText = listMatch.group(1) ?? '';
        itemText = itemText.replaceAllMapped(
          _boldPattern,
          (m) => m.group(1) ?? '',
        );
        itemText = itemText.replaceAllMapped(
          _emphasisPattern,
          (m) => m.group(1) ?? '',
        );
        itemText = itemText.replaceAllMapped(
          _codePattern,
          (m) => m.group(1) ?? '',
        );
        formattedLines.add('• $itemText');
        continue;
      }

      final subListMatch = _subListPattern.firstMatch(line);
      if (subListMatch != null) {
        var itemText = subListMatch.group(1) ?? '';
        itemText = itemText.replaceAllMapped(
          _boldPattern,
          (m) => m.group(1) ?? '',
        );
        formattedLines.add('  - $itemText');
        continue;
      }
    }

    var formatted = formattedLines.join('\n').trim();
    if (formatted.length > _changelogLimit) {
      formatted = '${formatted.substring(0, _changelogLimit)}...';
    }

    return formatted.isEmpty ? emptyFallback : formatted;
  }
}

enum _DesktopFinish { quit, restart }

class _VersionChip extends StatelessWidget {
  final String version;
  final String label;
  final ColorScheme colorScheme;
  final bool isNew;

  const _VersionChip({
    required this.version,
    required this.label,
    required this.colorScheme,
    this.isNew = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: context.isMornye
                ? Colors.transparent
                : isNew
                ? colorScheme.primaryContainer
                : colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            'v$version',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: context.isMornye && isNew
                  ? colorScheme.primary
                  : isNew
                  ? colorScheme.onPrimaryContainer
                  : colorScheme.onSurfaceVariant,
              fontWeight: isNew ? FontWeight.bold : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

/// What the phone update sheet shows.
enum UpdateSheetPhase { offer, downloading, failed, ready }

/// The update as a Material phone prompt sheet: the badge, the version step
/// and the notes scroll; the progress and the actions stay pinned. A [forced]
/// sheet offers no way to leave it.
class UpdatePromptSheet extends StatelessWidget {
  const UpdatePromptSheet({
    super.key,
    required this.info,
    required this.phase,
    required this.offerLabel,
    required this.onPrimary,
    this.forced = false,
    this.received = 0,
    this.total = 0,
    this.notice,
    this.onCancel,
    this.onLater,
    this.onDontRemind,
  });

  final UpdateInfo info;
  final UpdateSheetPhase phase;

  /// The main action while [phase] is [UpdateSheetPhase.offer].
  final String offerLabel;
  final VoidCallback onPrimary;
  final bool forced;

  /// Bytes so far and in all; a zero [total] is an unknown length.
  final int received;
  final int total;
  final String? notice;
  final VoidCallback? onCancel;
  final VoidCallback? onLater;
  final VoidCallback? onDontRemind;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final colorScheme = Theme.of(context).colorScheme;
    final failed = phase == UpdateSheetPhase.failed;
    final ready = phase == UpdateSheetPhase.ready;
    final notice = this.notice;

    Widget? footer;
    final List<Widget> actions;
    if (phase == UpdateSheetPhase.downloading) {
      final known = total > 0;
      footer = PromptProgress(
        value: known ? received / total : null,
        label: known
            ? '${formatMegabytes(received)} / ${formatMegabytes(total)} MB'
            : received > 0
            ? '${formatMegabytes(received)} MB'
            : l10n.updateStartingDownload,
        semanticsLabel: l10n.updateDownloading,
      );
      actions = [
        AppDialogAction(onPressed: onCancel, child: Text(l10n.dialogCancel)),
      ];
    } else {
      if (notice != null && !failed) footer = PromptNotice(notice);
      actions = [
        AppDialogAction(
          filled: true,
          onPressed: onPrimary,
          child: Text(
            ready
                ? l10n.updateInstall
                : failed
                ? l10n.dialogRetry
                : offerLabel,
          ),
        ),
        if (!forced)
          _QuietPair(
            labels: (l10n.updateDontRemind, l10n.updateLater),
            start: AppDialogAction(
              onPressed: onDontRemind,
              style: TextButton.styleFrom(
                foregroundColor: colorScheme.onSurfaceVariant,
              ),
              child: Text(l10n.updateDontRemind),
            ),
            end: AppDialogAction(
              onPressed: onLater,
              child: Text(l10n.updateLater),
            ),
          ),
      ];
    }

    return PopScope(
      canPop: !forced,
      child: PromptSheet(
        icon: failed
            ? Icons.error_outline_rounded
            : ready
            ? Icons.download_done_rounded
            : Icons.system_update_rounded,
        error: failed || forced,
        title: failed
            ? l10n.updateDownloadFailed
            : forced
            ? l10n.updateRequiredTitle
            : l10n.updateAvailable,
        message: forced
            ? l10n.updateRequiredNotice(info.releasesBehind)
            : ready
            ? l10n.updateNewVersionReady
            : null,
        showHandle: !forced,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _VersionStep(current: AppInfo.displayVersion, next: info.version),
            SizedBox(height: tokens.gapXl),
            _ReleaseNotes(
              sections: _UpdateDialogState._changelogSections(info.changelog),
            ),
          ],
        ),
        footer: footer,
        actions: actions,
      ),
    );
  }
}

/// Two quiet actions side by side, stacked instead when a label would wrap
/// in half the width (long translations, large text).
class _QuietPair extends StatelessWidget {
  const _QuietPair({
    required this.labels,
    required this.start,
    required this.end,
  });

  final (String, String) labels;
  final Widget start;
  final Widget end;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final style = Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    double width(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final result = painter.width;
      painter.dispose();
      return result;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Room for the button's own side padding around each label.
        final room = (constraints.maxWidth - tokens.gapSm) / 2 - 2 * 24;
        final (first, second) = labels;
        if (width(first) <= room && width(second) <= room) {
          return Row(
            children: [
              Expanded(child: start),
              SizedBox(width: tokens.gapSm),
              Expanded(child: end),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            end,
            SizedBox(height: tokens.gapSm),
            start,
          ],
        );
      },
    );
  }
}

typedef _NotesSection = ({String? title, List<String> items});

/// "v5.5.5 → v5.6.0" in one quiet pill, the new version in the accent.
class _VersionStep extends StatelessWidget {
  const _VersionStep({required this.current, required this.next});

  final String current;
  final String next;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final style = theme.textTheme.labelLarge;
    return Semantics(
      label:
          '${context.l10n.updateCurrent} v$current, '
          '${context.l10n.updateNew} v$next',
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: tokens.gapMd,
          vertical: tokens.gapSm,
        ),
        decoration: ShapeDecoration(
          color: colorScheme.surfaceContainerHighest,
          shape: const StadiumBorder(),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                'v$current',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ),
            SizedBox(width: tokens.gapSm),
            AppIcon(
              Icons.arrow_forward_rounded,
              size: 16,
              color: colorScheme.onSurfaceVariant,
            ),
            SizedBox(width: tokens.gapSm),
            Flexible(
              child: Text(
                'v$next',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The release notes as short headed lists in the sheet's own scroll, with
/// no box around them.
class _ReleaseNotes extends StatelessWidget {
  const _ReleaseNotes({required this.sections});

  final List<_NotesSection> sections;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final item = theme.textTheme.bodyMedium?.copyWith(
      height: 1.4,
      color: colorScheme.onSurface,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            context.l10n.updateWhatsNew,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        SizedBox(height: tokens.gapMd),
        if (sections.isEmpty)
          Text(
            context.l10n.updateSeeReleaseNotes,
            style: item?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        for (final (index, section) in sections.indexed) ...[
          if (index > 0) SizedBox(height: tokens.gapLg),
          if (section.title case final title?)
            Padding(
              padding: EdgeInsets.only(bottom: tokens.gapSm),
              child: Text(
                title,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          for (final text in section.items)
            Padding(
              padding: EdgeInsets.only(bottom: tokens.gapXs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Text(
                      '•',
                      style: item?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  SizedBox(width: tokens.gapSm),
                  Expanded(child: Text(text, style: item)),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

Future<void> showUpdateDialog(
  BuildContext context, {
  required UpdateInfo updateInfo,
  required VoidCallback onDisableUpdates,
  bool forced = false,
  bool startNow = false,
}) async {
  // The check at the start and a tapped notice can both come here.
  if (_UpdateDialogState._open case final open?) {
    if (startNow) open._goOn();
    return;
  }
  // A phone takes the update as a sheet from the bottom edge; a required one
  // cannot be dragged, tapped or backed away.
  if (materialPhoneLayout(context)) {
    return showPromptSheet<void>(
      context: context,
      dismissible: !forced,
      builder: (context) => UpdateDialog(
        updateInfo: updateInfo,
        onDismiss: () {},
        onDisableUpdates: onDisableUpdates,
        forced: forced,
        startNow: startNow,
      ),
    );
  }
  return showAppDialog<void>(
    context: context,
    barrierDismissible: !forced,
    builder: (context) => UpdateDialog(
      updateInfo: updateInfo,
      onDismiss: () {},
      onDisableUpdates: onDisableUpdates,
      forced: forced,
      startNow: startNow,
    ),
  );
}

/// Installs [version] if its download is still at hand.
Future<bool> installReadyUpdate(String? version) async {
  final ready = _UpdateDialogState._ready;
  if (ready == null || ready.version != version) return false;
  await ApkDownloader.installApk(ready.path);
  return true;
}
