import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/providers/word_timing_provider.dart';
import 'package:mornye/services/word_timing/word_times.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/utils/text_direction.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart'
    show DesktopPushButtonScope;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/lyrics_editor_sheet.dart';
import 'package:mornye/widgets/lyrics_options_activity.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:mornye/widgets/lyrics_text_scale.dart';
import 'package:mornye/widgets/settings_group.dart' show materialWideLayout;
import 'package:mornye/widgets/transition_tap_guard.dart';
import 'package:mornye/widgets/word_timing/word_timing_light.dart';

/// Below this height the synced lines next to the centred one reach the
/// options button, so they end above it.
const _dockOptionsBelow = 360.0;

/// The directions of plain lyrics' lines, worked out once for each lyrics.
final _plainLyricDirections =
    Expando<({List<TextDirection?> text, List<TextDirection?> lines})>();

class PlayerLyricsSection extends ConsumerWidget {
  const PlayerLyricsSection({
    super.key,
    required this.metadata,
    required this.seekPreview,
    required this.colorScheme,
    required this.isActive,
    this.animateWords = true,
    this.options,
    this.onShareLyrics,
  });

  final PlayerMetadataController metadata;
  final PlaybackSeekPreview seekPreview;
  final ColorScheme colorScheme;
  final bool isActive;
  final bool animateWords;

  /// Its corner button, which stays while songs and their lyrics change.
  final Widget? options;

  /// Long-pressing lyrics opens sharing, preselecting a timed line.
  final ValueChanged<LyricLine?>? onShareLyrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visibility = ref.watch(
      settingsProvider.select(
        (settings) =>
            (settings.playerShowPronunciation, settings.playerShowTranslation),
      ),
    );
    // The AI translation is keyed by these; a change picks another one.
    ref.watch(
      settingsProvider.select(
        (settings) => (
          settings.lyricsAiProvider,
          settings.lyricsAiModel,
          settings.lyricsAiBaseUrl,
          settings.lyricsTranslationLanguage,
          settings.locale,
          settings.lyricsAutoTranslate,
          settings.lyricsAiWordSync,
          settings.lyricsRomanize,
          settings.lyricsRomanizedMainLine,
          settings.lyricsTimeWords,
        ),
      ),
    );
    ref.watch(lyricsTranslationProvider.select((state) => state.results));
    final fresh = ref.watch(wordTimingProvider.select((state) => state.fresh));
    final translation = ref.read(lyricsTranslationProvider.notifier);
    return ListenableBuilder(
      listenable: metadata,
      child: options,
      builder: (context, options) {
        ref.read(wordTimingProvider.notifier).seen(metadata);
        final lyrics = _LyricsStateFade(
          // A new song gets its own wait even if the old loading state
          // is still fading out when the next read starts.
          state: (
            metadata.item?.id,
            metadata.loading || metadata.searchingOnline
                ? null
                : metadata.lyrics.isEmpty,
          ),
          child: _buildLyricsSection(
            context,
            visibility,
            translation.shown(metadata.lyrics),
          ),
        );
        return LyricsOptionsActivity(
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              lyrics,
              Positioned.fill(
                child: WordTimingLight(
                  song: metadata.lyrics,
                  timed:
                      fresh != null && fresh == wordTimesKey(metadata.lyrics),
                  colors: colorScheme,
                ),
              ),
              if (options != null)
                PositionedDirectional(
                  end: context.isMornye ? mornyeLyricsContentInset : 24,
                  bottom: 8,
                  child: options,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLyricsSection(
    BuildContext context,
    (bool, bool) visibility,
    ParsedLyrics lyrics,
  ) {
    // Center in the part the player's controls leave visible. Only these
    // states depend on it, so a lyric list does not rebuild as they fade.
    if (metadata.loading || metadata.searchingOnline) {
      return Builder(
        builder: (context) => Padding(
          padding: LyricsRoomAbove.clearOf(context),
          child: const Center(child: _LateLoading()),
        ),
      );
    }
    if (metadata.lyrics.isEmpty) {
      // Scrolls when a short screen leaves too little room above the
      // controls, so the search button stays reachable.
      return LayoutBuilder(
        builder: (_, constraints) {
          final clear = LyricsRoomAbove.clearOf(context);
          final covered = clear.vertical;
          return SingleChildScrollView(
            padding: clear,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: constraints.maxWidth,
                minHeight: constraints.hasBoundedHeight
                    ? (constraints.maxHeight - covered).clamp(
                        0.0,
                        double.infinity,
                      )
                    : 0,
              ),
              child: Center(
                child: _noLyrics(
                  context,
                  room: constraints.hasBoundedHeight
                      ? constraints.maxHeight - covered
                      : null,
                ),
              ),
            ),
          );
        },
      );
    }
    return _lyricsContent(context, visibility, lyrics);
  }

  String _noLyricsText(BuildContext context) => metadata.instrumental
      ? context.l10n.trackInstrumental
      : metadata.onlineSearchFailed
      ? context.l10n.nowPlayingLyricsSearchFailed
      : metadata.onlineSearchMissed
      ? context.l10n.nowPlayingNoLyricsOnline
      : context.l10n.nowPlayingNoLyrics;

  Future<void> _searchOnline(BuildContext context) async {
    await metadata.searchOnline();
    if (context.mounted && metadata.onlineLyricsSaveFailed) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.snackbarFailedToEmbedLyrics),
      );
    }
  }

  // A computer says it in one gray line with small capsules under it.
  Widget _desktopNoLyrics(BuildContext context) {
    final search = metadata.canSearchOnline && !metadata.instrumental;
    final write = canEditPlayerLyrics(metadata);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _noLyricsText(context),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
              fontSize: 13,
              height: 16 / 13,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (search || write) ...[
            const SizedBox(height: 12),
            // The capsules take the player's colors, not the page's.
            Theme(
              data: Theme.of(context).copyWith(colorScheme: colorScheme),
              child: DesktopPushButtonScope(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (search)
                      ExpressiveButton(
                        tonal: true,
                        onPressed: () => _searchOnline(context),
                        child: Text(context.l10n.nowPlayingSearchLyricsOnline),
                      ),
                    if (write)
                      ExpressiveButton(
                        key: const ValueKey('lyrics-write'),
                        tonal: true,
                        onPressed: () => openLyricsEditor(context, metadata),
                        child: Text(context.l10n.lyricsEditWrite),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _noLyrics(BuildContext context, {double? room}) =>
      context.isMornye && isDesktopPlatform
      ? _desktopNoLyrics(context)
      : _phoneNoLyrics(context, icon: _noLyricsIconFits(context, room));

  /// Whether a Material phone's [room] holds the whole message with its
  /// icon; a short one leads with the words instead.
  bool _noLyricsIconFits(BuildContext context, double? room) {
    if (room == null || context.isMornye) return true;
    final scaler = MediaQuery.textScalerOf(context);
    final line = Theme.of(context).textTheme.bodyMedium;
    final buttons = [
      if (metadata.canSearchOnline && !metadata.instrumental) 16 + 48.0,
      if (canEditPlayerLyrics(metadata)) 8 + 48.0,
    ].fold(0.0, (sum, height) => sum + height);
    final text = scaler.scale((line?.fontSize ?? 14) * (line?.height ?? 1.43));
    return room >= 32 + 40 + 12 + text + buttons;
  }

  Widget _phoneNoLyrics(BuildContext context, {bool icon = true}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon) ...[
          AppIcon(
            metadata.instrumental ? Icons.music_note : Icons.lyrics_outlined,
            size: 40,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
        ],
        Text(
          _noLyricsText(context),
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        if (metadata.canSearchOnline && !metadata.instrumental) ...[
          const SizedBox(height: 16),
          ExpressiveButton(
            tonal: true,
            onPressed: () => _searchOnline(context),
            icon: const Icon(Icons.manage_search),
            child: Text(context.l10n.nowPlayingSearchLyricsOnline),
          ),
        ],
        if (canEditPlayerLyrics(metadata)) ...[
          const SizedBox(height: 8),
          ExpressiveButton(
            key: const ValueKey('lyrics-write'),
            text: true,
            // The accent is hard to read on the cover's colours.
            style: context.isMornye
                ? TextButton.styleFrom(foregroundColor: colorScheme.onSurface)
                : null,
            onPressed: () => openLyricsEditor(context, metadata),
            icon: const Icon(Icons.edit_note),
            child: Text(context.l10n.lyricsEditWrite),
          ),
        ],
      ],
    ),
  );

  Widget _lyricsContent(
    BuildContext context,
    (bool, bool) visibility,
    ParsedLyrics lyrics,
  ) {
    final above = LyricsRoomAbove.heightOf(context);
    if (metadata.lyrics.synced) {
      final view = SyncedLyricsView(
        lyrics: lyrics,
        seekPreview: seekPreview,
        credits: _lyricsCredits(),
        colorScheme: colorScheme,
        isActive: isActive,
        animateWords: animateWords,
        showPronunciation: visibility.$1,
        showTranslation: visibility.$2,
        onLongPressLine: onShareLyrics,
        songKey: songLyricsOffsetKeyOf(metadata.item),
      );
      return LayoutBuilder(
        // A short section on a tablet or a computer, as in a small window
        // or at a large interface size, ends the lines above the button.
        builder: (context, constraints) => Padding(
          padding: EdgeInsets.only(
            bottom:
                options != null &&
                    constraints.maxHeight - above < _dockOptionsBelow &&
                    materialWideLayout(context)
                ? kMinInteractiveDimension + 16
                : 0,
          ),
          child: view,
        ),
      );
    }
    return CustomScrollView(
      // Leaves room for the options button over the end of the text.
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            24,
            16 + above,
            24,
            options == null ? 32 : 80,
          ),
          sliver: SliverMainAxisGroup(
            slivers: [
              LyricsTextScale(child: _plainLyrics(context, visibility, lyrics)),
              if (_lyricsCredits() case final credits?)
                SliverToBoxAdapter(
                  child: LyricEdgeFade(
                    topFade: plainLyricsTopFade,
                    child: credits,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Lyrics without timing, with each line's pronunciation and translation
  /// under it while they are shown.
  Widget _plainLyrics(
    BuildContext context,
    (bool, bool) visibility,
    ParsedLyrics lyrics,
  ) {
    final style = Theme.of(context).textTheme.titleMedium?.copyWith(
      height: 1.6,
      color: colorScheme.onSurface,
    );
    String? shown(String? value, bool visible) =>
        visible && value?.trim().isNotEmpty == true ? value!.trim() : null;
    final hasSupplements = lyrics.lines.any(
      (line) =>
          shown(line.romanization, visibility.$1) != null ||
          shown(line.translation, visibility.$2) != null,
    );
    final ambientDirection = Directionality.of(context);
    Widget shareable(Widget child) => LyricEdgeFade(
      topFade: plainLyricsTopFade,
      child: GestureDetector(
        onLongPress: onShareLyrics == null
            ? null
            : () {
                HapticFeedback.mediumImpact();
                onShareLyrics!(null);
              },
        child: child,
      ),
    );
    final directions = _plainLyricDirections[lyrics] ??= (
      text: lyricLineDirections(lyrics.plainText.split('\n')),
      lines: lyricLineDirections(lyrics.lines.map((line) => line.text)),
    );
    if (!hasSupplements) {
      // Each line reads in its own direction. One text has one, so lyrics
      // mixing both directions get a text a line, laid out the same.
      final first = directions.text.firstOrNull;
      if (directions.text.every((direction) => direction == first)) {
        return SliverToBoxAdapter(
          child: shareable(
            Text(
              lyrics.plainText,
              textDirection: first ?? ambientDirection,
              style: style,
              textAlign: TextAlign.start,
            ),
          ),
        );
      }
      final lines = lyrics.plainText.split('\n');
      return SliverList.builder(
        itemCount: lines.length,
        itemBuilder: (_, index) => shareable(
          Text(
            lines[index],
            textDirection: directions.text[index] ?? ambientDirection,
            style: style,
            textAlign: TextAlign.start,
          ),
        ),
      );
    }
    final supplementStyle = Theme.of(context).textTheme.bodyLarge?.copyWith(
      height: 1.4,
      color: colorScheme.onSurfaceVariant,
    );
    return SliverList.builder(
      itemCount: lyrics.lines.length,
      itemBuilder: (_, index) {
        final line = lyrics.lines[index];
        return shareable(
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  line.text,
                  textDirection: directions.lines[index] ?? ambientDirection,
                  style: style,
                  textAlign: TextAlign.start,
                ),
                for (final supplement in [
                  shown(line.romanization, visibility.$1),
                  shown(line.translation, visibility.$2),
                ])
                  if (supplement != null)
                    Text(
                      supplement,
                      textDirection:
                          strongTextDirection(supplement) ??
                          directions.lines[index] ??
                          ambientDirection,
                      style: supplementStyle,
                      textAlign: TextAlign.start,
                    ),
              ],
            ),
          ),
        );
      },
    );
  }

  LyricsCredits? _lyricsCredits() {
    final (:writers, :provider) = metadata.credits;
    if (writers == null && provider == null) return null;
    return LyricsCredits(writers: writers, provider: provider);
  }
}

/// Fades from one song's lyrics to the next one's, and between lyrics, their
/// loading and the note that there are none. The second field is null
/// while loading and otherwise says whether the lyrics are empty.
class _LyricsStateFade extends StatelessWidget {
  const _LyricsStateFade({required this.state, required this.child});

  final (String?, bool?) state;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
    );
    return AnimatedSwitcher(
      duration: motion.duration,
      switchInCurve: motion.curve,
      switchOutCurve: motion.leaving,
      layoutBuilder: (current, previous) => Stack(
        // The scroll views and the centred notes keep the section's room.
        fit: StackFit.passthrough,
        children: [
          for (final child in [...previous, ?current])
            TransitionTapGuard(
              key: child.key,
              ignoring: child != current,
              child: ExcludeFocus(
                excluding: child != current,
                // The switcher owns the fade. A previous song no longer
                // needs its own ticks or a waiting indicator.
                child: TickerMode(enabled: child == current, child: child),
              ),
            ),
        ],
      ),
      child: KeyedSubtree(key: ValueKey(state), child: child),
    );
  }
}

/// The spinner of lyrics that take a while: a file's own come sooner than
/// it could be made out.
class _LateLoading extends StatefulWidget {
  const _LateLoading();

  @override
  State<_LateLoading> createState() => _LateLoadingState();
}

class _LateLoadingState extends State<_LateLoading> {
  static const _wait = Duration(milliseconds: 250);
  static const _fade = Duration(milliseconds: 150);
  late final Timer _timer;
  late final Duration _due;
  double? _start;

  @override
  void initState() {
    super.initState();
    _due = WidgetsBinding.instance.currentFrameTimeStamp + _wait;
    _timer = Timer(_wait, () {
      // Another song may be loading on the same metadata controller.
      // Only the active child can start its own indicator.
      if (TickerMode.getValuesNotifier(context).value.enabled) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_start == null &&
        (!TickerMode.valuesOf(context).enabled || _timer.isActive)) {
      return const Opacity(
        opacity: 0,
        child: TickerMode(enabled: false, child: AppLoadingIndicator()),
      );
    }
    // Count any delay to the first frame towards the same 150 ms fade.
    final elapsed = WidgetsBinding.instance.currentFrameTimeStamp - _due;
    final start = _start ??= (elapsed.inMicroseconds / _fade.inMicroseconds)
        .clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: start, end: 1),
      duration: _fade * (1 - start),
      builder: (context, shown, child) => Opacity(opacity: shown, child: child),
      child: const AppLoadingIndicator(),
    );
  }
}
