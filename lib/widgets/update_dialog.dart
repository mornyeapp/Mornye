import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/services/release_notes.dart';
import 'package:mornye/services/update_checker.dart';
import 'package:mornye/services/update_download.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/desktop/desktop_alert_panel.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/eased_size.dart';
import 'package:mornye/widgets/update_sheet.dart';
import 'package:mornye/theme/mornye_theme.dart';

/// A new version in the Mornye style and on a TV; the Material style has the
/// `UpdateSheet`.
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

  final _download = UpdateDownload.instance;
  bool _installing = false;

  @override
  void initState() {
    super.initState();
    _open = this;
    _download.addListener(_changed);
    if (widget.startNow) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _goOn());
    }
  }

  @override
  void dispose() {
    _download.removeListener(_changed);
    if (_open == this) _open = null;
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Does what comes next: downloads, tries again, or installs.
  void _goOn() {
    if (!mounted || _isDownloading || _desktopFinish != null) return;
    unawaited(_downloadAndInstall());
  }

  UpdatePhase get _phase => _download.phaseOf(widget.updateInfo.version);
  bool get _isDownloading => _installing || _phase == UpdatePhase.downloading;
  double get _progress => _download.share ?? 0;
  String get _statusText => _installing
      ? context.l10n.updateStartingInstaller
      : _download.total <= 0
      ? context.l10n.updateStartingDownload
      : '${formatMegabytes(_download.received)} / '
            '${formatMegabytes(_download.total)} MB';

  /// Why the last attempt failed. Shown in the dialog, as a page message
  /// would sit behind it.
  String? _notice;

  /// Room for a release's written notes; a bare commit list is cut here.
  static const int _changelogLimit = 8096;
  static final RegExp _sectionPattern = RegExp(r'^#{1,3}\s*(.+)$');
  static final RegExp _listPattern = RegExp(r'^[-*]\s+(.+)$');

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
    setState(() => _notice = null);
    if (_phase != UpdatePhase.ready) await _download.start(widget.updateInfo);
    if (!mounted) return;
    if (_phase == UpdatePhase.ready) {
      await _install();
    } else if (_phase == UpdatePhase.failed) {
      setState(() => _notice = context.l10n.updateFailedMessage);
    }
  }

  Future<void> _install() async {
    final kind = widget.updateInfo.installKind;
    if (kind == UpdateInstallKind.apk) {
      // A mandatory dialog stays up behind the installer, so backing out of
      // the install cannot bypass it.
      if (!widget.forced) Navigator.pop(context);
      await _download.apply();
      return;
    }
    setState(() => _installing = true);
    try {
      await _download.apply();
      switch (kind) {
        // The installer waits for this process to close its files.
        case UpdateInstallKind.windowsInstaller:
          await _download.leave();
        case UpdateInstallKind.linuxAppImage:
          _desktopFinish = _DesktopFinish.restart;
        case _:
          _desktopFinish = _DesktopFinish.quit;
      }
    } catch (_) {
      if (mounted) _notice = context.l10n.updateFailedMessage;
    }
    if (mounted) setState(() => _installing = false);
  }

  String _primaryLabel(BuildContext context) => switch (_desktopFinish) {
    _DesktopFinish.restart => context.l10n.updateRestartNow,
    _DesktopFinish.quit => context.l10n.updateQuitApp,
    null =>
      _opensReleasePage
          ? context.l10n.updateViewRelease
          : context.l10n.updateDownloadInstall,
  };

  VoidCallback get _primaryAction =>
      _desktopFinish != null ? _download.leave : _downloadAndInstall;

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
  Widget _eased(List<Widget> children) => EasedSize(
    child: SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );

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
    // Closing it mid-download stops the download, whether by Cancel, Escape
    // or a click beside it; a required update cannot be closed.
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _download.stop();
      },
      child: _buildDialog(context),
    );
  }

  Widget _buildDialog(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (isDesktopPlatform && context.isMornye) {
      return _buildDesktopPanel(context);
    }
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
                        onPressed: _primaryAction,
                        icon: Icon(switch (_desktopFinish) {
                          _DesktopFinish.restart => Icons.restart_alt_rounded,
                          _DesktopFinish.quit => Icons.exit_to_app_rounded,
                          null =>
                            _opensReleasePage
                                ? Icons.open_in_new_rounded
                                : Icons.download_rounded,
                        }, size: 20),
                        label: Text(_primaryLabel(context)),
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

  String _formatChangelog(String changelog, String emptyFallback) {
    final formattedLines = <String>[];

    for (var line in ReleaseNotes.linesOf(changelog)) {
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
        formattedLines.add('• ${ReleaseNotes.plain(listMatch.group(1)!)}');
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

/// Tells of [updateInfo]. A [quiet] one on a Material computer is a small
/// card in the window's corner first.
Future<void> showUpdateDialog(
  BuildContext context, {
  required UpdateInfo updateInfo,
  required VoidCallback onDisableUpdates,
  bool forced = false,
  bool startNow = false,
  bool quiet = false,
}) async {
  // The check at the start and a tapped notice can both come here.
  if (_UpdateDialogState._open case final open?) {
    if (startNow) open._goOn();
    return;
  }
  if (materialRefreshedLayout(context)) {
    return showUpdateSheet(
      context,
      info: updateInfo,
      forced: forced,
      startNow: startNow,
      quiet: quiet,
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
  final download = UpdateDownload.instance;
  if (version == null || download.phaseOf(version) != UpdatePhase.ready) {
    return false;
  }
  await download.apply();
  return true;
}
