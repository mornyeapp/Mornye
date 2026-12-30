import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/app_crash_report.dart';
import 'package:mornye/providers/app_crash_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart'
    show HeaderFilledButton;
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cross_extension_share_sheet.dart'
    show shareOriginOf;
import 'package:mornye/widgets/error_card.dart' show StateBadge;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialPhoneLayout, settingsGroupColor;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Home notice for a crash saved by the previous session. Styled like
/// `ErrorCard`; the full report opens in a sheet instead of expanding inline,
/// so Home never nests a second scroll area.
class AppCrashBanner extends ConsumerStatefulWidget {
  const AppCrashBanner({super.key, this.diagnostic = false});

  /// Allows opening the latest saved report even after its Home notice was seen.
  final bool diagnostic;

  @override
  ConsumerState<AppCrashBanner> createState() => _AppCrashBannerState();
}

class _AppCrashBannerState extends ConsumerState<AppCrashBanner> {
  String? _shownId;
  bool _exporting = false;

  @override
  Widget build(BuildContext context) {
    final crash = widget.diagnostic
        ? ref.watch(latestAppCrashProvider).value
        : ref.watch(appCrashProvider).value;
    if (crash == null) return const SizedBox.shrink();
    final noticeVisible =
        !widget.diagnostic &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (noticeVisible && _shownId != crash.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !widget.diagnostic &&
            _shownId != crash.id &&
            TickerMode.valuesOf(context).enabled &&
            (ModalRoute.isCurrentOf(context) ?? true)) {
          _shownId = crash.id;
          ref.read(appCrashProvider.notifier).markShown(crash.id);
        }
      });
    }
    if (!widget.diagnostic && context.isMornye && isDesktopPlatform) {
      return _buildDesktopNotice(context, crash);
    }
    if (materialPhoneLayout(context)) return _buildPhoneNotice(context, crash);
    final tokens = context.tokens;
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final inset = 16 + wideListInset(context);
    return Padding(
      // Aligned with the Home search bar, including the tablet inset.
      padding: EdgeInsets.fromLTRB(inset, 8, inset, 16),
      child: AppContentCard(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: colorScheme.errorContainer,
        mornyeSurface: false,
        shape: RoundedRectangleBorder(borderRadius: tokens.borderRadiusCard),
        child: Padding(
          padding: EdgeInsets.all(tokens.gapLg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIcon.adaptive(
                Icons.error_outline,
                color: colorScheme.onErrorContainer,
              ),
              SizedBox(width: tokens.gapMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      crash.isAnr ? l10n.appAnrTitle : l10n.appCrashTitle,
                      style: TextStyle(
                        color: colorScheme.onErrorContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: tokens.gapXs),
                    Text(
                      crash.isAnr ? l10n.appAnrMessage : l10n.appCrashMessage,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onErrorContainer,
                      ),
                    ),
                    SizedBox(height: tokens.gapSm),
                    Text(
                      crash.description.isEmpty
                          ? crash.reason
                          : crash.description,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onErrorContainer,
                      ),
                    ),
                    SizedBox(height: tokens.gapMd),
                    Wrap(
                      spacing: tokens.gapSm,
                      runSpacing: tokens.gapSm,
                      children: [
                        ExpressiveButton(
                          tonal: true,
                          icon: const Icon(Icons.copy, size: 18),
                          onPressed: () => _copy(context, crash),
                          child: Text(l10n.appCrashCopy),
                        ),
                        _fileButton(crash, save: isDesktopPlatform),
                        ExpressiveButton(
                          text: true,
                          onPressed: () => _showReport(context, crash),
                          child: Text(l10n.appCrashDetails),
                        ),
                        if (!widget.diagnostic)
                          ExpressiveButton(
                            text: true,
                            onPressed: () => _dismiss(context, ref, crash),
                            child: Text(l10n.appCrashDismiss),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A Material phone's notice: one boxed row like a section's failed state,
  /// the report behind its two actions and Dismiss as a close button.
  Widget _buildPhoneNotice(BuildContext context, AppCrashReport crash) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = context.l10n;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        tokens.gapLg,
        tokens.gapSm,
        tokens.gapLg,
        16,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: settingsGroupColor(context),
          borderRadius: BorderRadius.circular(tokens.radiusCard),
        ),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            tokens.gapLg,
            tokens.gapLg,
            widget.diagnostic ? tokens.gapLg : tokens.gapXs,
            tokens.gapLg,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const StateBadge(
                icon: Icons.error_outline,
                failure: true,
                size: StateBadge.inlineSize,
              ),
              SizedBox(width: tokens.gapLg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      crash.isAnr ? l10n.appAnrTitle : l10n.appCrashTitle,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      crash.isAnr ? l10n.appAnrMessage : l10n.appCrashMessage,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    SizedBox(height: tokens.gapMd),
                    Wrap(
                      spacing: tokens.gapSm,
                      runSpacing: tokens.gapSm,
                      children: [
                        ExpressiveButton(
                          tonal: true,
                          icon: const Icon(Icons.copy, size: 18),
                          onPressed: () => _copy(context, crash),
                          child: Text(l10n.appCrashCopy),
                        ),
                        _fileButton(crash, save: isDesktopPlatform),
                        ExpressiveButton(
                          text: true,
                          style: ButtonStyle(
                            foregroundColor: WidgetStatePropertyAll(
                              colors.onSurfaceVariant,
                            ),
                          ),
                          onPressed: () => _showReport(context, crash),
                          child: Text(l10n.appCrashDetails),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!widget.diagnostic)
                AppIconButton(
                  tooltip: l10n.appCrashDismiss,
                  icon: const AppIcon(Icons.close),
                  onPressed: () => _dismiss(context, ref, crash),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The Mornye desktop notice: no red card, a red glyph beside the text on
  /// the page, aligned with Home's headings, and compact buttons.
  Widget _buildDesktopNotice(BuildContext context, AppCrashReport crash) {
    final colorScheme = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    final l10n = context.l10n;
    final start = 24 + homeContentInset(context);
    TextStyle? text(double size, Color color, [FontWeight? weight]) =>
        type.bodyMedium?.copyWith(
          fontSize: size,
          height: (size + 3) / size,
          letterSpacing: 0,
          fontWeight: weight,
          color: color,
        );
    Widget link(String label, VoidCallback onPressed) => CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      minimumSize: const Size(0, 28),
      onPressed: onPressed,
      child: Text(label, style: text(13, colorScheme.primary)),
    );
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(start, 4, start, 20),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIcon.adaptive(
                Icons.error_outline,
                size: 16,
                color: colorScheme.error,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      crash.isAnr ? l10n.appAnrTitle : l10n.appCrashTitle,
                      style: text(13, colorScheme.onSurface, FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      crash.isAnr ? l10n.appAnrMessage : l10n.appCrashMessage,
                      style: text(12, colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      crash.description.isEmpty
                          ? crash.reason
                          : crash.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text(11, colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        HeaderFilledButton(
                          icon: Icons.copy,
                          label: l10n.appCrashCopy,
                          tonal: true,
                          onPressed: () => _copy(context, crash),
                        ),
                        link(
                          l10n.appCrashSaveFile,
                          () => _export(context, crash, save: true),
                        ),
                        link(
                          l10n.appCrashDetails,
                          () => _showReport(context, crash),
                        ),
                        link(
                          l10n.appCrashDismiss,
                          () => _dismiss(context, ref, crash),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showReport(BuildContext context, AppCrashReport crash) {
    final tokens = context.tokens;
    final colorScheme = Theme.of(context).colorScheme;
    showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.appCrashDetails,
      dialogSize: AppDialogSize.wide,
      builder: (context, controller) => SingleChildScrollView(
        controller: controller,
        padding: EdgeInsets.fromLTRB(
          tokens.gapXl,
          tokens.gapSm,
          tokens.gapXl,
          tokens.gapXl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: tokens.gapSm,
              runSpacing: tokens.gapSm,
              children: [
                if (!isDesktopPlatform) _fileButton(crash, save: false),
                _fileButton(crash, save: true),
              ],
            ),
            SizedBox(height: tokens.gapMd),
            SelectableText(
              crash.report,
              style: TextStyle(
                fontSize: 13,
                fontFamily: 'monospace',
                color: colorScheme.onSurface,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fileButton(AppCrashReport crash, {required bool save}) => Builder(
    builder: (context) => ExpressiveButton(
      tonal: true,
      icon: AppIcon.adaptive(save ? Icons.save_alt : Icons.share, size: 18),
      onPressed: () => _export(context, crash, save: save),
      child: Text(
        save ? context.l10n.appCrashSaveFile : context.l10n.appCrashShareFile,
      ),
    ),
  );

  Future<void> _export(
    BuildContext context,
    AppCrashReport crash, {
    required bool save,
  }) async {
    if (_exporting) return;
    _exporting = true;
    Directory? staging;
    try {
      // Use exactly the redacted report shown in the sheet, never the raw trace.
      final bytes = utf8.encode(crash.report);
      final kind = crash.isAnr ? 'anr' : 'crash';
      final name = 'Mornye-$kind-${crash.timestamp.millisecondsSinceEpoch}.txt';
      const mime = 'text/plain';
      if (save) {
        await FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: mime);
      } else {
        final origin = shareOriginOf(context);
        // Android shares its own copy. Own the source file so repeated shares
        // don't leave an extra report in the cache each time.
        final cache = await getTemporaryDirectory();
        staging = await cache.createTemp('share_report_');
        final file = File.fromUri(staging.uri.resolve(name));
        await file.writeAsBytes(bytes);
        if (!context.mounted) return;
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: mime)],
            sharePositionOrigin: origin,
          ),
        );
      }
    } catch (_) {
      if (context.mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.appCrashExportFailed),
        );
      }
    } finally {
      _exporting = false;
      try {
        await staging?.delete(recursive: true);
      } on FileSystemException {
        // Android may already have reclaimed the temporary directory.
      }
    }
  }

  Future<void> _dismiss(
    BuildContext context,
    WidgetRef ref,
    AppCrashReport crash,
  ) async {
    try {
      await ref.read(appCrashProvider.notifier).dismiss(crash.id);
    } catch (_) {
      if (context.mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.appCrashDismissFailed),
        );
      }
    }
  }

  Future<void> _copy(BuildContext context, AppCrashReport crash) async {
    final l10n = context.l10n;
    try {
      await Clipboard.setData(ClipboardData(text: crash.report));
      if (context.mounted) {
        showAppSnackBar(context, content: Text(l10n.logCopied));
      }
    } catch (_) {
      if (context.mounted) {
        showAppSnackBar(context, content: Text(l10n.appCrashCopyFailed));
      }
    }
  }
}
