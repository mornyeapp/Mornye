import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_parser.dart' show LyricLine;
import 'package:mornye/utils/lyrics_provider_names.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopGlyphButton, DesktopHairline;
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/lyrics_editor_sheet.dart'
    show canSavePlayerLyrics;
import 'package:mornye/widgets/lyrics_finder/lyrics_results.dart';
import 'package:mornye/widgets/scroll_edge_fade.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow;
import 'package:mornye/widgets/sheet_playback_time.dart';
import 'package:mornye/widgets/song_details/song_words.dart';

export 'package:mornye/widgets/lyrics_finder/lyrics_results.dart';

final _log = AppLogger('LyricsFinder');

/// The song lyrics are looked for.
@immutable
class LyricsFinderSong {
  const LyricsFinderSong({
    required this.title,
    required this.artist,
    this.spotifyId = '',
    this.durationMs = 0,
    this.row,
    this.open,
  });

  final String title;

  /// All credits, so providers can look up collaborations.
  final String artist;
  final String spotifyId;
  final int durationMs;

  /// The song in the player, to check the timing while it plays.
  final PlaybackRowKey? row;

  /// Starts the song where another one is playing.
  final Future<void> Function()? open;
}

/// Whether the player offers to change the lyrics of [metadata]'s track: a
/// song the providers can look up, in a file the app can write.
bool canChoosePlayerLyrics(PlayerMetadataController metadata) =>
    metadata.canSearchOnline && canSavePlayerLyrics(metadata);

/// Lets the person look over lyrics for the playing song and saves the ones
/// they chose the way the lyrics editor does. The song is the one that played
/// when the sheet opened, even if playback moves on meanwhile. Lyrics of a
/// song whose file cannot be written are only shown.
Future<void> choosePlayerLyrics(
  BuildContext context,
  PlayerMetadataController metadata, {
  LyricsProviderLoader? loadProviders,
  LyricsProviderFetcher? fetch,
}) async {
  if (!metadata.canSearchOnline) return;
  final edit = metadata.beginLyricsEdit();
  if (edit == null) return;
  final saves = canSavePlayerLyrics(metadata);
  final l10n = context.l10n;
  final replaces = saves && !metadata.lyrics.isEmpty;
  // Only SMB and WebDAV network songs can be rewritten in place.
  if (edit.source.startsWith('network://') &&
      !await NetworkStorageService.instance.canEditFile(edit.source)) {
    if (context.mounted) {
      showAppSnackBar(context, content: Text(l10n.lyricsEditReadOnly));
    }
    return;
  }
  if (!context.mounted) return;
  final found = await showLyricsFinder(
    context,
    LyricsFinderSong(
      title: edit.item.title,
      artist: edit.item.artist?.trim() ?? '',
      durationMs: edit.item.duration?.inMilliseconds ?? 0,
      row: (id: edit.item.id, path: edit.source),
    ),
    replaces: replaces,
    saves: saves,
    syncSettings: true,
    loadProviders: loadProviders,
    fetch: fetch,
  );
  if (found == null) return;
  if (!saves) return metadata.showFoundLyrics(found.text, edit: edit);
  String message;
  try {
    await metadata.saveEditedLyrics(found.text, edit: edit);
    message = l10n.lyricsEditSaved;
  } catch (error) {
    _log.w('Could not save the chosen lyrics: $error');
    message = l10n.lyricsEditSaveFailed;
  }
  if (context.mounted) showAppSnackBar(context, content: Text(message));
}

/// Looks for [song]'s lyrics with every enabled provider and shows them, so
/// the words and their timing can be checked against the song. Answers with
/// the lyrics the person agreed to, or null: nothing is written here.
///
/// [saves] is false where the lyrics are only taken over, such as into a form
/// that is saved later. [replaces] says that the song has lyrics already, and
/// [prefer] is the provider to show first.
Future<FoundLyrics?> showLyricsFinder(
  BuildContext context,
  LyricsFinderSong song, {
  bool saves = true,
  bool replaces = false,
  bool syncSettings = false,
  String? prefer,
  LyricsProviderLoader? loadProviders,
  LyricsProviderFetcher? fetch,
}) {
  // Open on the tap. Only the provider list needs the settings. Batch
  // actions already synced them before looking up the first song.
  final ready = syncSettings
      ? ProviderScope.containerOf(
          context,
          listen: false,
        ).read(settingsProvider.notifier).syncLyricsSettingsToBackend()
      : null;
  var closed = false;
  Future<List<String>> load() async {
    if (ready != null) await ready;
    if (closed) return const [];
    return (loadProviders ?? PlatformBridge.getEnabledLyricsProviders)();
  }

  Widget page(BuildContext _) => lyricsFinderPage(
    context,
    song,
    saves: saves,
    replaces: replaces,
    prefer: prefer,
    loadProviders: load,
    fetch: fetch,
  );
  return SheetFlow.choose<FoundLyrics>(
    context,
    page,
    otherwise: () => showAppModalBottomSheet<FoundLyrics>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      dialogSize: AppDialogSize.wide,
      builder: page,
    ),
  ).whenComplete(() => closed = true);
}

/// The sheet of [showLyricsFinder], as a page of a [SheetFlow].
Widget lyricsFinderPage(
  BuildContext context,
  LyricsFinderSong song, {
  bool saves = true,
  bool replaces = false,
  String? prefer,
  LyricsProviderLoader? loadProviders,
  LyricsProviderFetcher? fetch,
}) => AppBottomSheet(
  title: context.l10n.lyricsPickerTitle,
  subtitle: [
    song.title,
    song.artist,
  ].where((value) => value.trim().isNotEmpty).join(' · '),
  maxHeightFactor: LyricsFinder.sheetHeight,
  child: LyricsFinder(
    song: song,
    saves: saves,
    replaces: replaces,
    prefer: prefer,
    loadProviders: loadProviders ?? PlatformBridge.getEnabledLyricsProviders,
    fetch:
        fetch ??
        (provider) => PlatformBridge.getLyricsFromProvider(
          provider,
          trackName: song.title,
          artistName: song.artist,
          spotifyId: song.spotifyId,
          durationMs: song.durationMs,
        ),
  ),
);

/// The lyrics of one provider at a time, following the song, with the other
/// answers beside them or as chips above them on a phone.
class LyricsFinder extends ConsumerStatefulWidget {
  const LyricsFinder({
    super.key,
    required this.song,
    required this.loadProviders,
    required this.fetch,
    this.saves = true,
    this.replaces = false,
    this.prefer,
  });

  final LyricsFinderSong song;
  final LyricsProviderLoader loadProviders;
  final LyricsProviderFetcher fetch;
  final bool saves;
  final bool replaces;
  final String? prefer;

  static const sheetHeight = 0.92;

  /// From this width on the answers are a list beside the words.
  static const wideFrom = 600.0;

  @override
  ConsumerState<LyricsFinder> createState() => _LyricsFinderState();
}

class _LyricsFinderState extends ConsumerState<LyricsFinder> {
  late final _search = LyricsSearch(
    load: widget.loadProviders,
    fetch: widget.fetch,
    prefer: widget.prefer,
    preferBestTiming: ref.read(settingsProvider).lyricsPreferBestTiming,
  );

  // Results that arrive later update their chip or row. Keep the song's
  // scroll position, highlighted words and playback controls out of that work.
  (List<String>?, int?, bool) _preview = (null, null, false);

  void _answer() {
    final shown = _search.shown;
    final next = (_search.providers, shown, shown == null && _search.done);
    if (_preview != next) setState(() => _preview = next);
  }

  /// Whether the song can play here. Decided once, so the controls stay when
  /// the player moves on to its next song.
  late final bool _listens = switch (widget.song.row) {
    null => false,
    final row =>
      widget.song.open != null ||
          ref.read(mediaItemPlaybackUiProvider(row)).isCurrent,
  };

  @override
  void initState() {
    super.initState();
    _search.addListener(_answer);
    unawaited(_search.start());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool get _pushButtons => context.isMornye && isDesktopPlatform;

  double get _side => context.tokens.gapXl;

  @override
  Widget build(BuildContext context) {
    final names = _extensionNames;
    return LayoutBuilder(
      builder: (context, constraints) {
        final providers = _search.providers;
        final wide = constraints.maxWidth >= LyricsFinder.wideFrom;
        final empty = providers != null && providers.isEmpty;
        final choices = ListenableBuilder(
          listenable: _search,
          builder: (context, _) =>
              wide ? _list(context, names) : _chips(context, names),
        );
        return Column(
          key: const ValueKey('lyrics-finder'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: empty
                  ? SingleChildScrollView(
                      primary: false,
                      child: _noProviders(context),
                    )
                  : _answers(context, choices, wide: wide),
            ),
            _footer(context, names),
          ],
        );
      },
    );
  }

  // Keep the actions and the warning in view. Let a long translation
  // scroll before it takes all the space away from the preview.
  Widget _answers(BuildContext context, Widget choices, {required bool wide}) {
    final body = wide ? _wide(context, choices) : _reading(choices);
    if (!widget.replaces) return body;
    return LayoutBuilder(
      builder: (context, room) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(child: body),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: room.maxHeight / 2),
            child: SingleChildScrollView(
              primary: false,
              child: _replaceNote(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _reading([Widget? chips]) => LayoutBuilder(
    builder: (context, room) {
      // Leave space for the status, its hint and two lines of the song.
      // In a shorter window let the whole column scroll together.
      final line = MediaQuery.textScalerOf(context).scale(22);
      final controls = (chips == null ? 0 : 48) + (_listens ? 60 : 4);
      final compact = room.maxHeight < controls + 4 * line + 12;
      final column = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?chips,
          _status(context),
          Flexible(child: _words(context, tall: chips != null)),
          _player(context),
        ],
      );
      return compact
          ? SingleChildScrollView(primary: false, child: column)
          : column;
    },
  );

  Map<String, String> get _extensionNames => {
    for (final extension in ref.watch(
      extensionProvider.select((s) => s.extensions),
    ))
      'extension:${extension.id.toLowerCase()}': extension.displayName,
  };

  Widget _noProviders(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(_side, 16, _side, 24),
    child: Text(
      context.l10n.lyricsPickerNoProviders,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: _pushButtons ? 12 : null,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  /// Every provider keeps its place from the start, so an answer moves none.
  Widget _chips(BuildContext context, Map<String, String> names) {
    final providers = _search.providers;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: _side),
      child: AppChoiceChipGroup(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              for (final (index, provider) in (providers ?? const []).indexed)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: AppChoiceChip(
                    key: ValueKey('lyrics-provider-$provider'),
                    label: Text(lyricsProviderDisplayName(provider, names)),
                    selected: _search.shown == index,
                    singleChoice: true,
                    leading: _search.resultAt(index) == null
                        ? const AppLoadingIndicator(size: 14, strokeWidth: 2)
                        : null,
                    onSelected: _search.resultAt(index)?.usable ?? false
                        ? (_) => _search.show(index)
                        : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _wide(BuildContext context, Widget choices) => Padding(
    padding: EdgeInsetsDirectional.only(start: _side, end: _side),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 232, child: choices),
        const SizedBox(width: 20),
        Expanded(child: _reading()),
      ],
    ),
  );

  Widget _list(BuildContext context, Map<String, String> names) {
    final providers = _search.providers;
    if (providers == null) return const SizedBox.shrink();
    final rows = [
      for (final (index, provider) in providers.indexed)
        _row(
          context,
          index,
          provider,
          lyricsProviderDisplayName(provider, names),
          last: index == providers.length - 1,
        ),
    ];
    return SingleChildScrollView(
      child: _pushButtons
          ? Column(children: rows)
          : SettingsGroup(
              margin: EdgeInsets.zero,
              connected: materialRefreshedLayout(context) ? true : null,
              children: rows,
            ),
    );
  }

  Widget _row(
    BuildContext context,
    int index,
    String provider,
    String name, {
    required bool last,
  }) {
    final result = _search.resultAt(index);
    final selected = _search.shown == index;
    final onTap = result?.usable ?? false ? () => _search.show(index) : null;
    final key = ValueKey('lyrics-provider-$provider');
    // The status keeps its line while the provider is asked.
    final status = result == null ? '' : describeLyrics(context.l10n, result);
    final Widget row = _pushButtons
        ? DesktopPlainRow(
            key: key,
            icon: CupertinoIcons.quote_bubble,
            title: name,
            subtitle: status,
            selected: selected,
            trailing: result == null
                ? const AppLoadingIndicator(size: 12, strokeWidth: 1.5)
                : selected
                ? Icon(
                    CupertinoIcons.checkmark_alt,
                    size: 14,
                    color: Theme.of(context).colorScheme.primary,
                  )
                : null,
            onTap: onTap,
            rule: !last,
          )
        : SettingsItem(
            key: key,
            title: name,
            subtitle: status,
            selected: selected,
            trailing: result == null
                ? const AppLoadingIndicator(size: 20, strokeWidth: 2)
                : SettingsChoiceMark(selected: selected),
            onTap: onTap,
            showDivider: !last,
          );
    // A provider without lyrics stays listed, so it is clear it was asked.
    return result != null && !result.usable
        ? Opacity(opacity: 0.5, child: row)
        : row;
  }

  /// What the lyrics on show are, and what can be checked about them.
  Widget _status(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final result = _search.result;
    final title = result != null
        ? describeLyrics(l10n, result)
        : _search.done
        ? ''
        : l10n.findLyricsProgress;
    final hint = switch (result?.kind) {
      LyricsResultKind.plain => l10n.lyricsPickerUntimed,
      final kind? when kind.timed && _listens => l10n.lyricsPickerPlayToCheck,
      _ => '',
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(_side, 4, _side, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              title,
              style: _pushButtons
                  ? theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    )
                  : theme.textTheme.titleSmall,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            // Keeps its line, so the words stay where they are.
            hint.isEmpty ? ' ' : hint,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: _pushButtons ? 11 : null,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _words(BuildContext context, {required bool tall}) {
    final screen = MediaQuery.sizeOf(context).height;
    final result = _search.result;
    final words = result?.words;
    return SizedBox(
      height: (screen * 0.46).clamp(160, tall ? 440 : 360),
      child: words == null
          ? _notice(context, result)
          : ScrollEdgeFade(
              fadeContent: true,
              leading: true,
              size: 28,
              child: _following(context, words),
            ),
    );
  }

  Widget _following(BuildContext context, SongLyrics words) {
    final row = widget.song.row;
    Widget lines(
      ValueListenable<SungLine?> sung, {
      ValueChanged<LyricLine>? onLine,
    }) => FollowingWords(
      lyrics: words,
      sung: sung,
      size: WordsSize.card,
      padding: EdgeInsets.fromLTRB(_side, 6, _side, 20),
      onLine: onLine,
    );
    if (!_listens || row == null) {
      return lines(const AlwaysStoppedAnimation<SungLine?>(null));
    }
    return SungLineFollower(
      lyrics: words,
      plays: ref.watch(mediaItemPlaybackUiProvider(row)).isPlaying,
      builder: (context, sung) =>
          lines(sung, onLine: (line) => unawaited(_play(at: line.time))),
    );
  }

  /// Stands in for the words while there are none.
  Widget _notice(BuildContext context, LyricsProviderResult? result) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    if (result == null && !_search.done) {
      return const Center(child: AppLoadingIndicator());
    }
    final style =
        (_pushButtons ? theme.textTheme.bodyMedium : theme.textTheme.bodyLarge)
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final retry = _pushButtons
        ? DesktopPushButton(
            label: l10n.dialogRetry,
            onPressed: () => unawaited(_search.start()),
          )
        : ExpressiveButton(
            tonal: true,
            onPressed: () => unawaited(_search.start()),
            child: Text(l10n.dialogRetry),
          );
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: _side),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
              result == null ? Icons.lyrics_outlined : Icons.music_note,
              size: _pushButtons ? 28 : 36,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              result != null
                  ? l10n.lyricsPickerInstrumental
                  : _search.unreachable
                  ? l10n.nowPlayingLyricsSearchFailed
                  : l10n.lyricsPickerNotFound,
              textAlign: TextAlign.center,
              style: style,
            ),
            if (result == null) ...[const SizedBox(height: 16), retry],
          ],
        ),
      ),
    );
  }

  Future<void> _play({Duration? at}) =>
      playSongFrom(ref, widget.song.row!, open: widget.song.open, at: at);

  /// Plays the song under the words, to hear whether they fit.
  Widget _player(BuildContext context) {
    final row = widget.song.row;
    if (!_listens || row == null) return const SizedBox(height: 4);
    final l10n = context.l10n;
    final now = ref.watch(mediaItemPlaybackUiProvider(row));
    final player = ref.read(musicPlayerControllerProvider);
    final label = now.isPlaying ? l10n.actionPause : l10n.tooltipPlay;
    final onPressed = now.isCurrent
        ? () => unawaited(player.togglePlayPause(now.isPlaying))
        : widget.song.open == null
        ? null
        : () => unawaited(_play());
    return Padding(
      padding: EdgeInsets.fromLTRB(_side, 4, _side, 4),
      child: Row(
        children: [
          if (_pushButtons)
            DesktopGlyphButton(
              icon: now.isPlaying
                  ? CupertinoIcons.pause_fill
                  : CupertinoIcons.play_fill,
              label: label,
              size: DesktopPushButton.height,
              onPressed: onPressed,
            )
          else
            AppIconButton.filledTonal(
              tooltip: label,
              isSelected: now.isPlaying,
              onPressed: onPressed,
              icon: AppIcon.adaptive(
                context.isMornye ? CupertinoIcons.play_fill : Icons.play_arrow,
              ),
              selectedIcon: AppIcon.adaptive(
                context.isMornye ? CupertinoIcons.pause_fill : Icons.pause,
              ),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: SheetPlaybackTime(
              songId: row.id,
              duration: Duration(milliseconds: widget.song.durationMs),
              active: now.isCurrent,
              playing: now.isPlaying,
              onSeek: (position) async {
                if (ref.read(mediaItemPlaybackUiProvider(row)).isCurrent) {
                  await player.seek(position);
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _replaceNote(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(_side, 4, _side, 0),
    child: Text(
      context.l10n.lyricsPickerReplaceMessage,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        fontSize: _pushButtons ? 11 : null,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  Widget _footer(BuildContext context, Map<String, String> names) =>
      LyricsFinderFooter(
        label: widget.saves
            ? context.l10n.lyricsPickerSave
            : context.l10n.lyricsPickerUse,
        saves: widget.saves,
        onTake: switch ((_search.shown, _search.result)) {
          (final shown?, final result?) => () {
            final provider = _search.providers![shown];
            SheetFlow.answer(
              context,
              FoundLyrics(
                result,
                provider: provider,
                source: lyricsProviderDisplayName(provider, names),
              ),
            );
          },
          _ => null,
        },
      );
}

/// What [result] is and how long: "Synced · 42 lines".
String describeLyrics(AppLocalizations l10n, LyricsProviderResult result) {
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
  return '$kind · ${l10n.lyricsPickerLineCount(result.lineCount)}';
}

/// Cancel, and the step that takes the lyrics over; it waits for lyrics.
class LyricsFinderFooter extends StatelessWidget {
  const LyricsFinderFooter({
    super.key,
    required this.label,
    required this.onTake,
    this.saves = true,
  });

  final String label;
  final VoidCallback? onTake;

  /// Whether the step writes them, for its icon.
  final bool saves;

  static const takeKey = ValueKey('lyrics-finder-take');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final side = context.tokens.gapXl;
    void cancel() => SheetFlow.answer(context);
    if (context.isMornye && isDesktopPlatform) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: side),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            const DesktopHairline(),
            DesktopSheetButtons(
              children: [
                DesktopPushButton(label: l10n.dialogCancel, onPressed: cancel),
                DesktopPushButton(
                  key: takeKey,
                  label: label,
                  accent: true,
                  onPressed: onTake,
                ),
              ],
            ),
          ],
        ),
      );
    }
    final dismiss = context.isMornye
        ? AppActionButton(
            outlined: true,
            glass: false,
            onPressed: cancel,
            icon: const SizedBox.shrink(),
            label: Text(l10n.dialogCancel),
          )
        : ExpressiveButton(
            text: true,
            onPressed: cancel,
            child: Text(l10n.dialogCancel),
          );
    final take = AppActionButton(
      key: takeKey,
      onPressed: onTake,
      icon: AppIcon(saves ? Icons.save_outlined : Icons.check),
      label: Text(label),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(side, 12, side, 16),
      child: LayoutBuilder(
        builder: (context, room) => Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            // Keep a large Cancel label from squeezing Save to one letter
            // per line. A shorter label still takes just its own width.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: room.maxWidth * .4),
              child: dismiss,
            ),
            const SizedBox(width: 8),
            if (isDesktopPlatform)
              Flexible(child: take)
            else
              Expanded(child: take),
          ],
        ),
      ),
    );
  }
}
