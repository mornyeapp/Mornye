import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_provider_names.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopHairline;
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/lyrics_editor_sheet.dart'
    show canSavePlayerLyrics;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_choice_settle.dart';
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow;

final _log = AppLogger('LyricsPicker');

typedef LyricsProviderLoader = Future<List<String>> Function();
typedef LyricsProviderFetcher =
    Future<Map<String, dynamic>> Function(String provider);

/// What a lyrics result is, for its label in the picker.
enum LyricsResultKind {
  wordSynced,
  synced,
  plain,
  instrumental,
  none,
  unavailable,
}

/// One provider's answer in the picker.
class LyricsProviderResult {
  final String lyrics;
  final LyricsResultKind kind;

  const LyricsProviderResult(this.lyrics, this.kind);

  static const none = LyricsProviderResult('', LyricsResultKind.none);

  static final _wordTiming = RegExp(r'<\d+:\d+(?:[.:]\d+)?>');

  factory LyricsProviderResult.fromBridge(Map<String, dynamic> result) {
    if (result['unavailable'] == true) {
      return const LyricsProviderResult('', LyricsResultKind.unavailable);
    }
    final lyrics = result['lyrics']?.toString() ?? '';
    if (result['instrumental'] == true) {
      return LyricsProviderResult(lyrics, LyricsResultKind.instrumental);
    }
    if (lyricsPreviewLines(lyrics, limit: 1).isEmpty) return none;
    final synced = result['sync_type'] == 'LINE_SYNCED';
    return LyricsProviderResult(
      lyrics,
      !synced
          ? LyricsResultKind.plain
          : _wordTiming.hasMatch(lyrics)
          ? LyricsResultKind.wordSynced
          : LyricsResultKind.synced,
    );
  }

  bool get usable =>
      kind != LyricsResultKind.none && kind != LyricsResultKind.unavailable;
}

final _tags = RegExp(r'\[[^\]]*\]|<[^>]*>');

/// Multi-person lyrics mark each line's singer, as in `[00:01.00]v1:Words`.
final _voice = RegExp(r'^v\d+:');

/// The first [limit] lines of lyric text, without timestamps, word timing,
/// singer marks or header tags such as `[ar:...]`. A negative [limit]
/// returns every line.
List<String> lyricsPreviewLines(String lyrics, {int limit = 3}) {
  final lines = <String>[];
  for (final raw in lyrics.split('\n')) {
    final text = raw.replaceAll(_tags, '').trim().replaceFirst(_voice, '');
    if (text.isEmpty) continue;
    lines.add(text);
    if (limit >= 0 && lines.length >= limit) break;
  }
  return lines;
}

/// Whether the player offers other lyrics for [metadata]'s track: a song the
/// providers can look up, in a file the app can write.
bool canChoosePlayerLyrics(PlayerMetadataController metadata) =>
    metadata.canSearchOnline && canSavePlayerLyrics(metadata);

/// Lets the user pick other lyrics for the playing song and saves them the
/// way the lyrics editor does. The song is the one that played when the
/// sheet opened, even if playback moves on meanwhile.
Future<void> choosePlayerLyrics(
  BuildContext context,
  PlayerMetadataController metadata, {
  LyricsProviderLoader? loadProviders,
  LyricsProviderFetcher? fetch,
}) async {
  if (!canChoosePlayerLyrics(metadata)) return;
  final edit = metadata.beginLyricsEdit();
  if (edit == null) return;
  final l10n = context.l10n;
  final settings = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(settingsProvider.notifier);
  final replaces = !metadata.lyrics.isEmpty;
  // Only SMB and WebDAV network songs can be rewritten in place.
  if (edit.source.startsWith('network://') &&
      !await NetworkStorageService.instance.canEditFile(edit.source)) {
    if (context.mounted) {
      showAppSnackBar(context, content: Text(l10n.lyricsEditReadOnly));
    }
    return;
  }
  // The backend's provider list follows the lyrics settings.
  await settings.syncLyricsSettingsToBackend();
  if (!context.mounted) return;
  final chosen = await showLyricsProviderPicker(
    context,
    title: edit.item.title,
    // Keep all credits so providers can look up collaborations.
    artist: edit.item.artist?.trim() ?? '',
    durationMs: edit.item.duration?.inMilliseconds ?? 0,
    loadProviders: loadProviders,
    fetch: fetch,
    confirm: replaces
        ? (sheetContext) => showAppConfirmDialog(
            sheetContext,
            title: l10n.lyricsPickerReplaceTitle,
            message: l10n.lyricsPickerReplaceMessage,
            confirmLabel: l10n.lyricsPickerReplace,
          )
        : null,
  );
  if (chosen == null) return;
  String message;
  try {
    await metadata.saveEditedLyrics(
      // An instrumental answer without text is saved as the tag that says so.
      chosen.trim().isEmpty ? '[instrumental:true]' : chosen,
      edit: edit,
    );
    message = l10n.lyricsEditSaved;
  } catch (error) {
    _log.w('Could not save the chosen lyrics: $error');
    message = l10n.lyricsEditSaveFailed;
  }
  if (context.mounted) showAppSnackBar(context, content: Text(message));
}

/// Asks every enabled lyrics provider for this track and returns the lyrics
/// the user picks, or null when the sheet is dismissed. With [confirm], a
/// pick only counts once it answers true; otherwise the list stays open.
Future<String?> showLyricsProviderPicker(
  BuildContext context, {
  required String title,
  required String artist,
  String spotifyId = '',
  int durationMs = 0,
  LyricsProviderLoader? loadProviders,
  LyricsProviderFetcher? fetch,
  Future<bool> Function(BuildContext context)? confirm,
}) {
  final heading = context.l10n.lyricsPickerTitle;
  final song = [
    title,
    artist,
  ].where((value) => value.trim().isNotEmpty).join(' · ');
  Widget picker(BuildContext _) => LyricsProviderPicker(
    loadProviders: loadProviders ?? PlatformBridge.getEnabledLyricsProviders,
    fetch:
        fetch ??
        (provider) => PlatformBridge.getLyricsFromProvider(
          provider,
          trackName: title,
          artistName: artist,
          spotifyId: spotifyId,
          durationMs: durationMs,
        ),
    confirm: confirm,
  );
  return SheetFlow.choose<String>(
    context,
    (_) => AppBottomSheet(
      title: heading,
      subtitle: song,
      maxHeightFactor: 0.82,
      child: Builder(builder: picker),
    ),
    otherwise: () => showAppBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      title: heading,
      subtitle: song,
      maxHeightFactor: 0.82,
      builder: picker,
    ),
  );
}

/// Lists each enabled provider in priority order, filling in its result as
/// it arrives. Tapping a result closes the sheet with its lyrics.
class LyricsProviderPicker extends ConsumerStatefulWidget {
  final LyricsProviderLoader loadProviders;
  final LyricsProviderFetcher fetch;

  /// Asked before a pick closes the sheet.
  final Future<bool> Function(BuildContext context)? confirm;

  const LyricsProviderPicker({
    super.key,
    required this.loadProviders,
    required this.fetch,
    this.confirm,
  });

  @override
  ConsumerState<LyricsProviderPicker> createState() =>
      _LyricsProviderPickerState();
}

class _LyricsProviderPickerState extends ConsumerState<LyricsProviderPicker>
    with SingleTickerProviderStateMixin, SheetChoiceSettle {
  /// Searches at once; the rest wait their turn so a long provider list
  /// does not occupy every native worker.
  static const _concurrency = 4;
  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  List<String>? _providers;
  // A reply updates one row. Completed rows keep their preview and count.
  final _results = <ValueNotifier<LyricsProviderResult?>>[];

  /// The provider picked in the Material style, checked until the sheet
  /// closes.
  String? _chosen;

  Future<void> _choose(String provider, String lyrics) async {
    final confirm = widget.confirm;
    if (choiceSettling) return;
    if (confirm != null && !await confirm(context)) return;
    if (!mounted) return;
    settleThen(
      () => SheetFlow.answer(context, lyrics),
      show: () => _chosen = provider,
    );
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final result in _results) {
      result.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    List<String> providers;
    try {
      providers = await widget.loadProviders();
    } catch (_) {
      providers = const [];
    }
    if (!mounted) return;
    setState(() {
      _providers = providers;
      for (final _ in providers) {
        _results.add(ValueNotifier(null));
      }
    });
    var next = 0;
    Future<void> worker() async {
      while (mounted && next < providers.length) {
        final index = next++;
        LyricsProviderResult result;
        try {
          result = LyricsProviderResult.fromBridge(
            await widget.fetch(providers[index]),
          );
        } catch (_) {
          result = LyricsProviderResult.none;
        }
        if (!mounted) return;
        _results[index].value = result;
      }
    }

    await Future.wait([for (var i = 0; i < _concurrency; i++) worker()]);
  }

  String _status(BuildContext context, LyricsProviderResult result) {
    final l10n = context.l10n;
    final kind = switch (result.kind) {
      LyricsResultKind.wordSynced => l10n.lyricsPickerWordSynced,
      LyricsResultKind.synced => l10n.lyricsPickerSynced,
      LyricsResultKind.plain => l10n.lyricsPickerPlain,
      LyricsResultKind.instrumental => l10n.lyricsPickerInstrumental,
      LyricsResultKind.none => l10n.lyricsPickerNotFound,
      LyricsResultKind.unavailable => l10n.audioInfoUnavailable,
    };
    if (!result.usable || result.kind == LyricsResultKind.instrumental) {
      return kind;
    }
    final lines = lyricsPreviewLines(result.lyrics, limit: -1).length;
    return '$kind · ${l10n.lyricsPickerLineCount(lines)}';
  }

  @override
  Widget build(BuildContext context) {
    final providers = _providers;
    if (context.isMornye && isDesktopPlatform) {
      return _desktop(context, providers);
    }
    if (providers == null) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: AppLoadingIndicator()),
      );
    }
    final colorScheme = Theme.of(context).colorScheme;
    if (providers.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        child: Text(
          context.l10n.lyricsPickerNoProviders,
          textAlign: TextAlign.center,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      );
    }
    final extensionNames = <String, String>{
      for (final extension in ref.watch(extensionProvider).extensions)
        'extension:${extension.id.toLowerCase()}': extension.displayName,
    };
    final previewStyle = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        SettingsGroup(
          // Material wraps each row in its easing, still one row each.
          connected: materialRefreshedLayout(context) ? true : null,
          children: [
            for (var index = 0; index < providers.length; index++)
              ValueListenableBuilder(
                valueListenable: _results[index],
                builder: (context, result, _) => _tile(
                  providers[index],
                  result,
                  extensionNames: extensionNames,
                  previewStyle: previewStyle,
                  last: index == providers.length - 1,
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// The picker on a computer panel: plain ruled rows with a 13 pt name, an
  /// 11 pt gray status and preview, and a Cancel push button at the end.
  Widget _desktop(BuildContext context, List<String>? providers) {
    final colors = Theme.of(context).colorScheme;
    final quiet = TextStyle(
      fontSize: 12,
      height: 15 / 12,
      color: colors.onSurfaceVariant,
    );
    final extensionNames = <String, String>{
      for (final extension in ref.watch(extensionProvider).extensions)
        'extension:${extension.id.toLowerCase()}': extension.displayName,
    };
    final Widget body;
    if (providers == null) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: AppLoadingIndicator(size: 16, strokeWidth: 2)),
      );
    } else if (providers.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Text(
          context.l10n.lyricsPickerNoProviders,
          textAlign: TextAlign.center,
          style: quiet,
        ),
      );
    } else {
      body = Flexible(
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: [
            for (var index = 0; index < providers.length; index++)
              ValueListenableBuilder(
                valueListenable: _results[index],
                builder: (context, result, _) => _desktopRow(
                  context,
                  providers[index],
                  result,
                  extensionNames: extensionNames,
                  last: index == providers.length - 1,
                ),
              ),
          ],
        ),
      );
    }
    return Padding(
      key: const ValueKey('lyrics-picker-desktop'),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DesktopHairline(),
          body,
          DesktopSheetButtons(
            children: [
              DesktopPushButton(
                label: context.l10n.dialogCancel,
                onPressed: () => Navigator.maybePop(context),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _desktopRow(
    BuildContext context,
    String provider,
    LyricsProviderResult? result, {
    required Map<String, String> extensionNames,
    required bool last,
  }) {
    final colors = Theme.of(context).colorScheme;
    final preview = result == null || !result.usable
        ? const <String>[]
        : lyricsPreviewLines(result.lyrics);
    final usable = result != null && result.usable;
    final row = DesktopPlainRow(
      key: ValueKey('lyrics-provider-$provider'),
      icon: CupertinoIcons.quote_bubble,
      title: lyricsProviderDisplayName(provider, extensionNames),
      subtitle: result == null ? null : _status(context, result),
      footer: preview.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                preview.join('\n'),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  height: 14 / 11,
                  color: colors.onSurfaceVariant.withValues(alpha: 0.8),
                ),
              ),
            ),
      trailing: result == null
          ? const AppLoadingIndicator(size: 12, strokeWidth: 1.5)
          : usable
          ? Icon(
              CupertinoIcons.chevron_right,
              size: 12,
              color: colors.onSurfaceVariant,
            )
          : null,
      onTap: usable ? () => _choose(provider, result.lyrics) : null,
      rule: !last,
    );
    // Providers without lyrics stay listed, dimmed, as on a phone.
    return result != null && !usable ? Opacity(opacity: 0.5, child: row) : row;
  }

  Widget _tile(
    String provider,
    LyricsProviderResult? result, {
    required Map<String, String> extensionNames,
    required TextStyle? previewStyle,
    required bool last,
  }) {
    final preview = result == null || !result.usable
        ? const <String>[]
        : lyricsPreviewLines(result.lyrics);
    // A Material row applies on tap, so it has no page arrow: the spinner
    // gives way to an empty slot, which takes the check when picked.
    final refreshed = materialRefreshedLayout(context);
    final Widget? trailing;
    if (refreshed) {
      final swap = AppMotion.effectsFast(context, _still);
      trailing = AnimatedSwitcher(
        duration: swap.duration,
        switchInCurve: swap.curve,
        switchOutCurve: swap.leaving,
        child: result == null
            ? const AppLoadingIndicator(
                key: ValueKey('loading'),
                size: 20,
                strokeWidth: 2,
              )
            : SettingsChoiceMark(
                key: const ValueKey('mark'),
                selected: _chosen == provider,
              ),
      );
    } else {
      trailing = result == null
          ? const AppLoadingIndicator(size: 20, strokeWidth: 2)
          : null;
    }
    final item = SettingsItem(
      key: ValueKey('lyrics-provider-$provider'),
      title: lyricsProviderDisplayName(provider, extensionNames),
      subtitle: result == null ? null : _status(context, result),
      footer: preview.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                preview.join('\n'),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: previewStyle,
              ),
            ),
      trailing: trailing,
      selected: refreshed && result != null && result.usable
          ? _chosen == provider
          : null,
      onTap: result != null && result.usable
          ? () => _choose(provider, result.lyrics)
          : null,
      showDivider: !last,
    );
    if (refreshed) {
      // An answer grows the row and a provider without lyrics dims, both
      // eased, so the list settles instead of jumping as results come in.
      final dim = AppMotion.effects(context, _still);
      return AnimatedSize(
        duration: AppMotion.surface(context).duration,
        curve: AppMotion.surface(context).curve,
        alignment: Alignment.topCenter,
        child: AnimatedOpacity(
          duration: dim.duration,
          curve: dim.curve,
          opacity: result != null && !result.usable ? 0.5 : 1,
          child: item,
        ),
      );
    }
    // Providers without lyrics stay listed, dimmed, so the user sees
    // which ones were asked.
    return result != null && !result.usable
        ? Opacity(opacity: 0.5, child: item)
        : item;
  }
}
