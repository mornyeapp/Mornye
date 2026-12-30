import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/batch_progress_dialog.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart'
    show desktopInfoNoteStyle;
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopHairline;
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/lyrics_finder/lyrics_finder.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow;

/// A song lyrics are looked for, and what was found for it.
class LyricsBatchSong {
  LyricsBatchSong(this.item, this.song, {this.found, this.source = ''});

  /// [item] as a song of this device, which the finder can play.
  factory LyricsBatchSong.local(
    ProviderContainer container,
    LocalLibraryItem item, {
    String spotifyId = '',
  }) {
    final duration = item.duration ?? 0;
    final plays = container.read(settingsProvider).playerMode == 'internal';
    return LyricsBatchSong(
      item,
      LyricsFinderSong(
        title: item.trackName,
        artist: item.artistName,
        spotifyId: spotifyId,
        durationMs: duration * 1000,
        row: (id: item.id, path: item.filePath),
        open: !plays
            ? null
            : () => container
                  .read(playbackProvider.notifier)
                  .playLocalPath(
                    path: item.filePath,
                    title: item.trackName,
                    artist: item.artistName,
                    album: item.albumName,
                    coverUrl: item.coverPath ?? '',
                    duration: duration > 0 ? Duration(seconds: duration) : null,
                  ),
      ),
    );
  }

  final LocalLibraryItem item;
  final LyricsFinderSong song;

  LyricsProviderResult? found;

  /// The provider the lyrics come from, by name.
  String source;

  /// Its id, once the person picked it.
  String? provider;

  /// Whether its lyrics are to be saved.
  bool wanted = true;

  void take(FoundLyrics lyrics) {
    found = lyrics.result;
    provider = lyrics.provider;
    source = lyrics.source;
    wanted = true;
  }
}

typedef LyricsLookup =
    Future<Map<String, dynamic>> Function(LyricsFinderSong song);

Future<Map<String, dynamic>> _lookUp(LyricsFinderSong song) =>
    PlatformBridge.getLyricsLRCWithSource(
      song.spotifyId,
      song.title,
      song.artist,
      durationMs: song.durationMs,
    ).timeout(const Duration(seconds: 45));

/// What a person agreed to: the songs whose lyrics are to be saved, how many
/// had [missing] lyrics online, and how many were [kept] as they have some.
typedef LyricsBatchAnswer = ({
  List<LyricsBatchSong> agreed,
  int missing,
  int kept,
});

/// Looks for the lyrics of [songs] and shows them before anything is written:
/// one song in the finder, several in a list whose rows open it. [save] gets
/// what was agreed to, in the flow it was agreed to in: a search whose sheet
/// was closed opens a new one with what it found. False when it was given up.
///
/// [hasLyrics] leaves out songs that have some already, and [onHide] runs
/// when the sheet is closed while it still looks.
Future<bool> findLyricsForSongs(
  BuildContext context,
  SheetFlow flow,
  List<LyricsBatchSong> songs, {
  required Future<void> Function(SheetFlow flow, LyricsBatchAnswer answer) save,
  Future<bool> Function(LocalLibraryItem item)? hasLyrics,
  VoidCallback? onHide,
  LyricsLookup? lookUp,
}) async {
  if (songs case [final only]) {
    if (hasLyrics != null && await hasLyrics(only.item)) {
      await save(flow, (agreed: const [], missing: 0, kept: 1));
      return true;
    }
    if (!context.mounted) return false;
    final found = await flow
        .step<FoundLyrics>(
          (_) => lyricsFinderPage(context, only.song),
          otherwise: () => showLyricsFinder(context, only.song),
        )
        .ask();
    if (found == null || !context.mounted) return false;
    only.take(found);
    await save(flow, (agreed: [only], missing: 0, kept: 0));
    return true;
  }
  final result = await _search(
    context,
    flow,
    songs,
    hasLyrics: hasLyrics,
    onHide: onHide,
    lookUp: lookUp ?? _lookUp,
  );
  if (result == null || !context.mounted) return false;
  Future<bool> review(SheetFlow flow) async {
    var agreed = result.found;
    if (agreed.isNotEmpty) {
      final answer = await flow
          .step<List<LyricsBatchSong>>(
            (_) => _page(context, result),
            otherwise: () => showAppModalBottomSheet<List<LyricsBatchSong>>(
              context: context,
              useRootNavigator: true,
              isScrollControlled: true,
              dialogSize: AppDialogSize.wide,
              builder: (_) => _page(context, result),
            ),
          )
          .ask();
      if (answer == null || !context.mounted) return false;
      agreed = answer;
    }
    await save(flow, (
      agreed: agreed,
      missing: result.missing,
      kept: result.kept,
    ));
    return true;
  }

  if (flow.isOpen) return review(flow);
  return SheetFlow.run(context, review, dialogSize: AppDialogSize.wide);
}

typedef _Searched = ({List<LyricsBatchSong> found, int missing, int kept});

/// Songs looked up at once. Each lookup asks several providers itself.
const _concurrency = 3;

Future<_Searched?> _search(
  BuildContext context,
  SheetFlow flow,
  List<LyricsBatchSong> songs, {
  required Future<bool> Function(LocalLibraryItem item)? hasLyrics,
  required VoidCallback? onHide,
  required LyricsLookup lookUp,
}) => BatchProgressDialog.find<_Searched>(
  context: context,
  flow: flow,
  title: context.l10n.findLyricsProgress,
  total: songs.length,
  icon: Icons.lyrics_outlined,
  onHide: onHide,
  action: (work) async {
    final l10n = context.l10n;
    var next = 0;
    var answered = 0;
    var kept = 0;
    bool stopped() => work.cancelled || !context.mounted;
    Future<void> worker() async {
      while (!stopped() && next < songs.length) {
        final entry = songs[next++];
        try {
          if (hasLyrics != null && await hasLyrics(entry.item)) {
            kept++;
          } else if (!stopped()) {
            final answer = await lookUp(entry.song);
            final result = LyricsProviderResult.fromBridge(answer);
            if (result.usable) {
              entry
                ..found = result
                ..source = answer['source']?.toString() ?? '';
            }
          }
        } catch (_) {
          // Nothing found, or no provider reached: it counts as missing.
        }
        if (stopped()) return;
        work.update(
          current: ++answered,
          detail: '${entry.song.title} - ${entry.song.artist}',
          cover: entry.item.coverPath,
        );
      }
    }

    await Future.wait([for (var i = 0; i < _concurrency; i++) worker()]);
    if (!context.mounted) work.markStopped();
    if (work.cancelled) return null;
    // In the order they were picked, whichever was answered first.
    final found = [
      for (final song in songs)
        if (song.found != null) song,
    ];
    final missing = songs.length - found.length - kept;
    work.summary = found.isEmpty
        ? l10n.findLyricsNotFound(missing)
        : l10n.lyricsReviewTitle;
    return (found: found, missing: missing, kept: kept);
  },
);

Widget _page(BuildContext context, _Searched result) => AppBottomSheet(
  title: context.l10n.lyricsReviewTitle,
  maxHeightFactor: LyricsFinder.sheetHeight,
  child: LyricsReview(
    songs: result.found,
    notes: [
      if (result.missing > 0) context.l10n.findLyricsNotFound(result.missing),
      if (result.kept > 0) context.l10n.findLyricsSkipped(result.kept),
    ],
  ),
);

/// The lyrics found for several songs, each with a switch. A tap on a song
/// opens the finder, to read them all, hear them, or choose others.
class LyricsReview extends StatefulWidget {
  const LyricsReview({super.key, required this.songs, this.notes = const []});

  final List<LyricsBatchSong> songs;
  final List<String> notes;

  @override
  State<LyricsReview> createState() => _LyricsReviewState();
}

class _LyricsReviewState extends State<LyricsReview> {
  bool get _computer => context.isMornye && isDesktopPlatform;

  Future<void> _open(LyricsBatchSong song) async {
    final found = await showLyricsFinder(
      context,
      song.song,
      saves: false,
      prefer: song.provider,
    );
    if (found == null || !mounted) return;
    setState(() => song.take(found));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final side = context.tokens.gapXl;
    final wanted = [
      for (final song in widget.songs)
        if (song.wanted) song,
    ];
    final note = _computer
        ? desktopInfoNoteStyle(context)
        : Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          );
    Widget text(String value) => Padding(
      padding: EdgeInsets.fromLTRB(side, 0, side, 8),
      child: Text(value, style: note),
    );
    final last = widget.songs.length - 1;
    final list = ListView.builder(
      shrinkWrap: widget.songs.length <= 12,
      padding: EdgeInsets.symmetric(
        horizontal: _computer ? side : context.tokens.gapLg,
        vertical: _computer ? 0 : 4,
      ),
      itemCount: widget.songs.length,
      itemBuilder: (context, index) => _row(
        context,
        widget.songs[index],
        first: index == 0,
        last: index == last,
      ),
    );
    return Column(
      key: const ValueKey('lyrics-review'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        text(l10n.lyricsReviewHint),
        if (_computer)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: const DesktopHairline(),
          ),
        Flexible(child: list),
        if (widget.notes.isNotEmpty) ...[
          const SizedBox(height: 8),
          text(widget.notes.join('\n')),
        ],
        LyricsFinderFooter(
          label: l10n.lyricsReviewSave(wanted.length),
          onTake: wanted.isEmpty
              ? null
              : () => SheetFlow.answer(context, wanted),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    LyricsBatchSong song, {
    required bool first,
    required bool last,
  }) {
    final theme = Theme.of(context);
    final result = song.found!;
    final preview = lyricsPreviewLines(result.lyrics, limit: 2).join('\n');
    final about = [
      if (song.source.isNotEmpty) song.source,
      describeLyrics(context.l10n, result),
    ].join(' · ');
    final toggle = AppSwitch(
      value: song.wanted,
      onChanged: (value) => setState(() => song.wanted = value),
    );
    final quiet = _computer
        ? desktopInfoNoteStyle(context)
        : theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          );
    final words = Padding(
      padding: EdgeInsets.only(top: _computer ? 4 : 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(about, style: quiet),
          if (preview.isNotEmpty)
            Text(
              preview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: quiet,
            ),
        ],
      ),
    );
    final key = ValueKey('lyrics-review-${song.item.id}');
    if (_computer) {
      return DesktopPlainRow(
        key: key,
        icon: CupertinoIcons.quote_bubble,
        title: song.song.title,
        subtitle: song.song.artist,
        footer: words,
        trailing: toggle,
        onTap: () => unawaited(_open(song)),
        rule: !last,
      );
    }
    final mornye = context.isMornye;
    return Padding(
      padding: EdgeInsets.only(top: mornye || first ? 0 : 2),
      child: Material(
        color: settingsGroupColor(context),
        clipBehavior: Clip.antiAlias,
        borderRadius: mornye
            ? BorderRadius.vertical(
                top: first ? SettingsGroup.mornyeCorner : Radius.zero,
                bottom: last ? SettingsGroup.mornyeCorner : Radius.zero,
              )
            : connectedRowRadius(context, first: first, last: last),
        child: SettingsItem(
          key: key,
          title: song.song.title,
          subtitle: song.song.artist,
          footer: words,
          trailing: toggle,
          onTap: () => unawaited(_open(song)),
          showDivider: mornye && !last,
        ),
      ),
    );
  }
}
