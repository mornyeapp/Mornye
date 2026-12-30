import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/look_text.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/player_look/look_controls.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_words.dart';

double lookArtistSize(double size) => (size * .5).clamp(13.0, 34.0);

/// The size at which [text] fits into [lines] of [width], and its height.
({double size, double height}) lookFitTitle(
  String text,
  LookLetters letters, {
  required double width,
  required double size,
  required int lines,
  required TextDirection direction,
  TextScaler scaler = TextScaler.noScaling,
}) {
  var chosen = size;
  var height = 0.0;
  for (final share in const [1.0, .87, .75, .64]) {
    chosen = size * share;
    final painter = TextPainter(
      text: TextSpan(text: text.isEmpty ? ' ' : text, style: letters(chosen)),
      textDirection: direction,
      textScaler: scaler,
      maxLines: lines,
      ellipsis: '…',
    )..layout(maxWidth: math.max(1, width));
    height = painter.height;
    final fits = !painter.didExceedMaxLines;
    painter.dispose();
    if (fits) break;
  }
  return (size: chosen, height: height);
}

({double size, double height}) _fitted(
  BuildContext context,
  String text,
  LookTitle title,
  double width,
  double size,
  int lines,
) => lookFitTitle(
  text,
  (size) => lookTitleStyle(context, title, size),
  width: width,
  size: size,
  lines: lines,
  direction: Directionality.of(context),
  scaler: LookTextScaler.of(context),
);

/// How tall a title with its artist gets.
double lookTitleHeight(
  BuildContext context,
  String text,
  LookTitle title,
  double width,
  double size,
  int lines,
) =>
    _fitted(context, text, title, width, size, lines).height +
    LookTextScaler.of(context).scale(lookArtistSize(size)) * 1.6;

/// A song's title with its artist, which leave to the side as another song
/// comes in.
class LookTitleView extends StatefulWidget {
  const LookTitleView({
    super.key,
    required this.title,
    required this.width,
    required this.size,
    this.align = 0,
    this.lines = 3,
    this.time = false,
    this.lyric = false,
  });

  final LookTitle title;
  final double width;
  final double size;

  /// 0 left, .5 middle, 1 right.
  final double align;
  final int lines;

  /// The song's time under the artist.
  final bool time;

  /// The line being sung in place of the artist.
  final bool lyric;

  @override
  State<LookTitleView> createState() => _LookTitleViewState();
}

class _LookTitleViewState extends State<LookTitleView> {
  String? _song;
  int _index = 0;
  int _way = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final playback = LookPlayback.of(context);
    final song = playback.item?.id;
    if (song == _song) return;
    _way = playback.index >= _index ? 1 : -1;
    _song = song;
    _index = playback.index;
  }

  Widget _artist(BuildContext context, LookPlayback playback) {
    final scheme = Theme.of(context).colorScheme;
    final size = lookArtistSize(widget.size);
    final style = Theme.of(context).textTheme.titleMedium!.copyWith(
      fontSize: size,
      height: 1.3,
      letterSpacing: 0,
      fontWeight: FontWeight.w500,
      color: scheme.onSurfaceVariant,
    );
    Widget artist([Key? key]) => Text(
      playback.artist,
      key: key,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (!widget.lyric) return artist();
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
    );
    return LookLyricClock(
      builder: (context, lines, index, _) {
        final text = index < 0 || index >= lines.length
            ? ''
            : lines[index].text.trim();
        return AnimatedSwitcher(
          duration: fade.duration,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment(widget.align * 2 - 1, 0),
            children: [...previous, ?current],
          ),
          child: text.isEmpty
              ? artist(const ValueKey('artist'))
              : Text(
                  text,
                  key: ValueKey(index),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.copyWith(color: scheme.primary),
                ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final playback = LookPlayback.of(context);
    final scheme = Theme.of(context).colorScheme;
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration(milliseconds: 380), Curves.easeOutCubic),
    );
    final fitted = _fitted(
      context,
      playback.title,
      widget.title,
      widget.width,
      widget.size,
      widget.lines,
    );
    final align = Alignment(widget.align * 2 - 1, -1);
    final text = switch (widget.align) {
      < .25 => TextAlign.left,
      > .75 => TextAlign.right,
      _ => TextAlign.center,
    };
    final host = LookHost.of(context);
    final song = ValueKey(playback.item?.id);
    return LookTextScale(
      child: OverflowBox(
        alignment: align,
        minWidth: widget.width,
        maxWidth: widget.width,
        minHeight: 0,
        maxHeight: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: switch (text) {
            TextAlign.left => CrossAxisAlignment.start,
            TextAlign.right => CrossAxisAlignment.end,
            _ => CrossAxisAlignment.center,
          },
          children: [
            AnimatedSwitcher(
              duration: motion.duration,
              switchInCurve: motion.curve,
              switchOutCurve: motion.leaving,
              layoutBuilder: (current, previous) => Stack(
                alignment: align,
                clipBehavior: Clip.none,
                children: [
                  for (final child in previous)
                    Positioned(
                      key: child.key,
                      left: 0,
                      right: 0,
                      top: 0,
                      child: ExcludeSemantics(child: child),
                    ),
                  ?current,
                ],
              ),
              transitionBuilder: (child, animation) => AnimatedBuilder(
                animation: animation,
                child: child,
                builder: (context, inner) {
                  final away = 1 - animation.value;
                  return Opacity(
                    opacity: (1 - away * 1.6).clamp(0, 1),
                    child: Transform.translate(
                      offset: Offset(
                        away * 60 * (child.key == song ? _way : -_way),
                        0,
                      ),
                      child: inner,
                    ),
                  );
                },
              ),
              child: SizedBox(
                key: song,
                width: widget.width,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: align,
                      child: Text(
                        playback.title,
                        textAlign: text,
                        textWidthBasis: TextWidthBasis.longestLine,
                        maxLines: widget.lines,
                        overflow: TextOverflow.ellipsis,
                        style: lookTitleStyle(
                          context,
                          widget.title,
                          fitted.size,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment(widget.align * 2 - 1, 0),
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: lookArtistSize(widget.size) * .14,
                        ),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: host?.onArtist,
                          child: _artist(context, playback),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (widget.time)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: ValueListenableBuilder(
                  valueListenable: playback.second,
                  builder: (context, at, _) => Text(
                    '${formatClock(at.inSeconds)} / '
                    '${formatClock(playback.duration.inSeconds)}',
                    style: Theme.of(context).textTheme.labelLarge!.copyWith(
                      fontSize: 13,
                      letterSpacing: 0,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The song's format, between the times of the timeline.
class LookQuality extends ConsumerWidget {
  const LookQuality({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = LookPlayback.of(context);
    final simple = ref.watch(
      settingsProvider.select(
        (settings) =>
            settings.libraryQualityLabelMode ==
            AppSettings.libraryQualityLabelSimple,
      ),
    );
    return ListenableBuilder(
      listenable: playback.metadata,
      builder: (context, _) {
        final text = simple
            ? playback.metadata.simpleQualityLabel
            : playback.metadata.qualityLabel;
        final onTap = LookHost.of(context)?.onQuality;
        final label = Center(
          child: Text(
            text ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium!.copyWith(
              fontSize: 12.5,
              letterSpacing: 0,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        );
        if (onTap == null || text == null) return label;
        return Semantics(
          button: true,
          hint: context.l10n.nowPlayingDetails,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: label,
          ),
        );
      },
    );
  }
}
