import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/lyrics_text_scale.dart';
import 'package:mornye/widgets/settings_previews.dart';

double _lerp(double a, double b, double t) => lerpDouble(a, b, t)!;

Offset _lerpOffset(Offset a, Offset b, double t) => Offset.lerp(a, b, t)!;

/// A lyric line as the Material lyrics view draws it on a phone.
TextStyle _lineStyle(BuildContext context) =>
    (Theme.of(context).textTheme.headlineSmall ?? const TextStyle()).copyWith(
      height: context.tokens.lyricsLineHeight,
      fontWeight: FontWeight.bold,
    );

/// A romanization or translation under a lyric line.
TextStyle _supplementStyle(BuildContext context, {required bool translation}) =>
    (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).copyWith(
      fontSize: translation ? 14 : 16,
      height: 1.35,
      fontWeight: FontWeight.w500,
    );

/// [text] with its first [sung] share lit, as a line being sung: words, or
/// characters in a script written without spaces. Each part's color is
/// [plain] mixed toward lit or pending by [timed].
TextSpan _sungSpan(
  String text, {
  required double sung,
  required Color lit,
  required Color pending,
  Color? plain,
  double timed = 1,
}) {
  final parts = text.contains(' ')
      ? text.split(RegExp(r'(?<= )'))
      : [for (final rune in text.runes) String.fromCharCode(rune)];
  final count = (parts.length * sung).round();
  return TextSpan(
    children: [
      for (final (index, part) in parts.indexed)
        TextSpan(
          text: part,
          style: TextStyle(
            color: Color.lerp(
              plain ?? (index < count ? lit : pending),
              index < count ? lit : pending,
              timed,
            ),
          ),
        ),
    ],
  );
}

/// The height of one line of [style], which always sets its line height here.
double _heightOf(TextStyle style) => style.fontSize! * style.height!;

/// Room under a last line in Latin letters: its descenders reach the
/// line's bottom, while a first line's letters start below its top.
const _descenderRoom = 4.0;

/// Holds a line of [style] to exactly [_heightOf] it, even where another
/// script's font would make it taller.
StrutStyle _strut(TextStyle style) => StrutStyle.fromTextStyle(
  style,
  forceStrutHeight: true,
  leadingDistribution: TextLeadingDistribution.even,
);

/// Lines keep the drawing's size whatever the system text size, so the box
/// fits them; even leading keeps the letters mid-line.
Widget _drawnText(Widget child) => MediaQuery.withNoTextScaling(
  child: DefaultTextHeightBehavior(
    textHeightBehavior: const TextHeightBehavior(
      leadingDistribution: TextLeadingDistribution.even,
    ),
    child: child,
  ),
);

/// A [child] that grows in from nothing as [shown] goes from 0 to 1.
Widget _grow(
  double shown,
  Widget child, {
  AlignmentGeometry alignment = AlignmentDirectional.topStart,
}) => ClipRect(
  child: Align(
    alignment: alignment,
    heightFactor: shown.clamp(0.0, 1.0),
    child: Opacity(opacity: shown.clamp(0.0, 1.0), child: child),
  ),
);

enum _Line { active, after }

/// Places the line being sung at the top and the next line under it, which
/// the window's edge cuts once the text is large.
class _ActiveLineLayout extends MultiChildLayoutDelegate {
  _ActiveLineLayout({required this.gap});

  final double gap;

  @override
  void performLayout(Size size) {
    final row = BoxConstraints.tightFor(width: size.width);
    final active = layoutChild(_Line.active, row);
    layoutChild(_Line.after, row);
    final top = gap / 2;
    positionChild(_Line.active, Offset(0, top));
    positionChild(_Line.after, Offset(0, top + active.height + gap));
  }

  @override
  bool shouldRelayout(_ActiveLineLayout oldDelegate) => oldDelegate.gap != gap;
}

/// A window on the lyrics view: the line being sung at the chosen text
/// [scale], half sung, over the next line.
class LyricsViewPreview extends StatelessWidget with SettingsDrawing {
  const LyricsViewPreview({super.key, required this.scale});

  final double scale;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final style = _lineStyle(context);
    final inset = context.tokens.gapLg;
    return SettingsPreviewRow(
      height: 112,
      child: SettingsPreviewMotion<double>(
        value: scale,
        lerp: _lerp,
        builder: (context, scale) {
          final media = MediaQuery.of(context);
          // An outline like the phones in other drawings, not a second box.
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(context.tokens.radiusCover),
              border: Border.all(color: colors.outlineVariant, width: 1.5),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(context.tokens.radiusCover),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                child: MediaQuery(
                  data: media.copyWith(
                    textScaler: LyricsTextScaler(media.textScaler, scale),
                  ),
                  child: CustomMultiChildLayout(
                    delegate: _ActiveLineLayout(
                      gap: context.tokens.lyricsLinePaddingV * 2,
                    ),
                    children: [
                      LayoutId(
                        id: _Line.active,
                        child: Text.rich(
                          _sungSpan(
                            l10n.lyricsSampleLine,
                            sung: 0.5,
                            lit: colors.onSurface,
                            pending: colors.onSurfaceVariant.withValues(
                              alpha: 0.6,
                            ),
                          ),
                          style: style,
                        ),
                      ),
                      LayoutId(
                        id: _Line.after,
                        // One line fading out, not a wrapped one cut short.
                        child: Text(
                          l10n.lyricsSampleLineAfter,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.fade,
                          style: style.copyWith(
                            color: colors.onSurfaceVariant.withValues(
                              alpha: 0.8,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A Japanese line with how it is sung under it once [romanize] is on,
/// swapped for the [mainLine]; its box grows with the second line.
class RomanizationPreview extends StatelessWidget with SettingsDrawing {
  const RomanizationPreview({
    super.key,
    required this.romanize,
    required this.mainLine,
  });

  final bool romanize;
  final bool mainLine;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final main = _lineStyle(context).copyWith(color: colors.onSurface);
    final under = _supplementStyle(
      context,
      translation: false,
    ).copyWith(color: colors.onSurface.withValues(alpha: 0.8));
    const gap = 6.0;
    Widget pair(String first, String second, double shown) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          first,
          style: main,
          strutStyle: _strut(main),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
        _grow(
          shown,
          alignment: Alignment.topCenter,
          Padding(
            padding: const EdgeInsets.only(top: gap),
            child: Text(
              second,
              style: under,
              strutStyle: _strut(under),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
    // Swapping needs a romanization to swap with.
    return SettingsPreviewMotion<Offset>(
      value: Offset(romanize ? 1 : 0, romanize && mainLine ? 1 : 0),
      lerp: _lerpOffset,
      builder: (context, value) {
        final room = _descenderRoom * value.dx * (1 - value.dy);
        return SettingsPreviewRow(
          height: _heightOf(main) + value.dx * (gap + _heightOf(under)) + room,
          child: _drawnText(
            Padding(
              padding: EdgeInsets.only(bottom: room),
              child: Stack(
                children: [
                  Opacity(
                    opacity: 1 - value.dy,
                    child: pair(
                      l10n.lyricsSampleKana,
                      l10n.lyricsSampleRomanized,
                      value.dx,
                    ),
                  ),
                  if (value.dy > 0)
                    Opacity(
                      opacity: value.dy,
                      child: pair(
                        l10n.lyricsSampleRomanized,
                        l10n.lyricsSampleKana,
                        value.dx,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The song's sound as bars with the beat where a line starts, and the
/// line's marker shown [offsetMs] later or earlier than that beat.
class LyricsTimingPreview extends StatelessWidget with SettingsDrawing {
  const LyricsTimingPreview({
    super.key,
    required this.offsetMs,
    required this.maxOffsetMs,
  });

  final int offsetMs;
  final int maxOffsetMs;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SettingsPreviewRow(
      height: 56,
      child: SettingsPreviewMotion<double>(
        value: (offsetMs / maxOffsetMs).clamp(-1.0, 1.0),
        lerp: _lerp,
        builder: (context, shift) => CustomPaint(
          size: Size.infinite,
          painter: _TimingPainter(
            shift: shift,
            direction: Directionality.of(context),
            sound: colors.onSurfaceVariant.withValues(alpha: 0.45),
            beat: colors.onSurface,
            guide: colors.outlineVariant,
            line: colors.primary,
          ),
        ),
      ),
    );
  }
}

class _TimingPainter extends CustomPainter {
  _TimingPainter({
    required this.shift,
    required this.direction,
    required this.sound,
    required this.beat,
    required this.guide,
    required this.line,
  });

  /// -1 for the earliest timing, 1 for the latest.
  final double shift;
  final TextDirection direction;
  final Color sound;
  final Color beat;
  final Color guide;
  final Color line;

  static const _heights = [
    0.3, 0.5, 0.36, 0.62, 0.44, 0.28, 0.54, 0.4, 0.66, 0.34, //
    0.48, 0.3, 1.0, 0.58, 0.42, 0.7, 0.36, 0.5, 0.32, 0.6,
    0.44, 0.3, 0.52, 0.38, 0.64, 0.34, 0.46, 0.3, 0.56, 0.4,
  ];
  static const _beat = 12;

  @override
  void paint(Canvas canvas, Size size) {
    const barWidth = 4.0;
    const markerHeight = 12.0;
    final ltr = direction == TextDirection.ltr;
    double x(double from) => ltr ? from : size.width - from;
    final count = _heights.length;
    final step = (size.width - barWidth) / (count - 1);
    final soundTop = markerHeight + 8;
    final center = (soundTop + size.height) / 2;
    final reach = (size.height - soundTop) / 2;
    final beatX = _beat * step + barWidth / 2;
    for (var index = 0; index < count; index++) {
      final half = reach * _heights[index];
      final left = index * step;
      canvas.drawRRect(
        RRect.fromLTRBR(
          math.min(x(left), x(left + barWidth)),
          center - half,
          math.max(x(left), x(left + barWidth)),
          center + half,
          const Radius.circular(barWidth / 2),
        ),
        Paint()..color = index == _beat ? beat : sound,
      );
    }
    // Where the line belongs: the beat it starts on.
    canvas.drawLine(
      Offset(x(beatX), 0),
      Offset(x(beatX), size.height),
      Paint()
        ..color = guide
        ..strokeWidth = 1.5,
    );
    // The line's start, later to the right of the beat in reading order.
    final markerX = beatX + shift * size.width * 0.3;
    final width = math.min(72.0, size.width * 0.22);
    final paint = Paint()..color = line;
    canvas.drawRRect(
      RRect.fromLTRBR(
        math.min(x(markerX), x(markerX + width)),
        0,
        math.max(x(markerX), x(markerX + width)),
        markerHeight,
        const Radius.circular(markerHeight / 2),
      ),
      paint,
    );
    canvas.drawLine(
      Offset(x(markerX + 1), markerHeight / 2),
      Offset(x(markerX + 1), center),
      paint..strokeWidth = 2,
    );
    canvas.drawCircle(Offset(x(markerX + 1), center), 3.5, paint);
  }

  @override
  bool shouldRepaint(_TimingPainter old) =>
      old.shift != shift ||
      old.direction != direction ||
      old.sound != sound ||
      old.beat != beat ||
      old.guide != guide ||
      old.line != line;
}

/// What a small phone shows.
enum _Screen { player, lock, notification, home }

/// One small phone. [use] is how much it is the one in use; [line] how far
/// the line being sung shows in it, in the title's place or, with [slot] at
/// 1, in the second line's.
class _PhonePainter extends CustomPainter {
  _PhonePainter({
    required this.screen,
    required this.use,
    required this.line,
    this.slot = 0,
    required this.colors,
  });

  final _Screen screen;
  final double use;
  final double line;
  final double slot;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final emphasis = 0.35 + 0.65 * use;
    final outer = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(math.min(10, size.width * 0.18)),
    );
    canvas.drawRRect(outer, Paint()..color = colors.surface);
    canvas.save();
    canvas.clipRRect(outer);
    final w = size.width;
    final h = size.height;
    Paint fill(Color color, [double alpha = 1]) =>
        Paint()..color = color.withValues(alpha: color.a * alpha * emphasis);
    void bar(double left, double top, double width, double thick, Paint p) =>
        canvas.drawRRect(
          RRect.fromLTRBR(
            left,
            top,
            left + width,
            top + thick,
            Radius.circular(thick / 2),
          ),
          p,
        );
    // Two text bars beside or under a cover; the line takes one of them.
    void lines(double left, double top, double width) {
      final first = line * (1 - slot);
      final second = line * slot;
      bar(
        left,
        top,
        width * (0.62 + 0.3 * first),
        3,
        Paint()
          ..color = Color.lerp(
            colors.onSurface.withValues(alpha: 0.75 * emphasis),
            colors.primary.withValues(alpha: emphasis),
            first,
          )!,
      );
      bar(
        left,
        top + 6,
        width * (0.42 + 0.48 * second),
        3,
        Paint()
          ..color = Color.lerp(
            colors.onSurfaceVariant.withValues(alpha: 0.6 * emphasis),
            colors.primary.withValues(alpha: emphasis),
            second,
          )!,
      );
    }

    void card(double top, double height) {
      canvas.drawRRect(
        RRect.fromLTRBR(4, top, w - 4, top + height, const Radius.circular(5)),
        fill(colors.surfaceContainerHighest),
      );
      final cover = height - 8;
      canvas.drawRRect(
        RRect.fromLTRBR(
          8,
          top + 4,
          8 + cover,
          top + 4 + cover,
          const Radius.circular(3),
        ),
        fill(colors.primary, 0.85),
      );
      lines(8 + cover + 5, top + height / 2 - 4.5, w - cover - 25);
    }

    switch (screen) {
      case _Screen.player:
        // The phone player: a full-bleed cover fading into the page, the
        // title and artist at the start, the seek bar and boxed controls.
        final coverEnd = h * 0.45;
        final step = h * 0.05;
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w, coverEnd),
          fill(colors.primary, 0.85),
        );
        canvas.drawRect(
          Rect.fromLTWH(0, coverEnd, w, step),
          fill(colors.primary, 0.85 * 0.55),
        );
        canvas.drawRect(
          Rect.fromLTWH(0, coverEnd + step, w, step),
          fill(colors.primary, 0.85 * 0.22),
        );
        final inset = w * 0.1;
        final span = w - inset * 2;
        final top = coverEnd + step * 2 + 4;
        bar(inset, top, span * 0.62, 3, fill(colors.onSurface, 0.75));
        bar(inset, top + 6, span * 0.36, 3, fill(colors.onSurfaceVariant, 0.6));
        if (line > 0) {
          bar(
            inset,
            top + 12,
            span * 0.8 * line,
            3,
            Paint()..color = colors.primary.withValues(alpha: emphasis * line),
          );
        }
        final seek = top + 19;
        bar(inset, seek, span * 0.3, 2, fill(colors.onSurface, 0.6));
        bar(
          inset + span * 0.34,
          seek + 0.5,
          span * 0.66,
          1,
          fill(colors.onSurfaceVariant, 0.4),
        );
        // Previous, play and next: a wide box between two small ones.
        final controls = seek + 5;
        final boxes = [(0.0, 0.26), (0.3, 0.4), (0.74, 0.26)];
        for (final (index, (from, share)) in boxes.indexed) {
          canvas.drawRRect(
            RRect.fromLTRBR(
              inset + span * from,
              controls,
              inset + span * (from + share),
              controls + 10,
              const Radius.circular(4),
            ),
            index == 1
                ? fill(colors.primary, 0.6)
                : fill(colors.onSurfaceVariant, 0.3),
          );
        }
        // The footer: lyrics, shuffle and repeat, the output.
        for (final (from, share) in [(0.0, 0.18), (0.36, 0.28), (0.82, 0.18)]) {
          canvas.drawRRect(
            RRect.fromLTRBR(
              inset + span * from,
              controls + 14,
              inset + span * (from + share),
              controls + 19,
              const Radius.circular(2.5),
            ),
            fill(colors.onSurfaceVariant, 0.2),
          );
        }
      case _Screen.lock:
        bar(w * 0.26, h * 0.12, w * 0.48, 7, fill(colors.onSurface, 0.8));
        bar(
          w * 0.34,
          h * 0.12 + 11,
          w * 0.32,
          3,
          fill(colors.onSurfaceVariant, 0.6),
        );
        card(h * 0.4, 26);
      case _Screen.notification:
        for (var dot = 0; dot < 3; dot++) {
          canvas.drawCircle(
            Offset(w - 9 - dot * 6, 7),
            1.8,
            fill(colors.onSurfaceVariant, 0.7),
          );
        }
        card(14, 26);
        _appDots(canvas, w, h, top: h * 0.62, fill: fill);
      case _Screen.home:
        _appDots(canvas, w, h, top: h * 0.14, fill: fill);
        card(h * 0.46, 26);
    }
    canvas.restore();
    canvas.drawRRect(
      outer.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Color.lerp(colors.outlineVariant, colors.primary, use)!,
    );
  }

  /// A home screen's app icons, two rows of four.
  void _appDots(
    Canvas canvas,
    double w,
    double h, {
    required double top,
    required Paint Function(Color, [double]) fill,
  }) {
    final step = (w - 12) / 4;
    for (var row = 0; row < 2; row++) {
      for (var column = 0; column < 4; column++) {
        canvas.drawCircle(
          Offset(6 + step * (column + 0.5), top + row * (step + 2)),
          step * 0.3,
          fill(colors.onSurfaceVariant, 0.35),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PhonePainter old) =>
      old.screen != screen ||
      old.use != use ||
      old.line != line ||
      old.slot != slot ||
      old.colors != colors;
}

/// Every small phone in these drawings has this size, as the cover drawing's.
const _phoneSize = Size(56, 112);

/// The room between two small phones.
const _phoneGap = 28.0;

Widget _phone(
  BuildContext context, {
  required _Screen screen,
  required double use,
  required double line,
  double slot = 0,
}) => SizedBox.fromSize(
  size: _phoneSize,
  child: CustomPaint(
    painter: _PhonePainter(
      screen: screen,
      use: use,
      line: line,
      slot: slot,
      colors: Theme.of(context).colorScheme,
    ),
  ),
);

/// A rounded bar standing for text that is not the point of a drawing.
Widget _textBar(
  BuildContext context,
  double widthFactor,
  double thick,
  Color color,
) => FractionallySizedBox(
  alignment: AlignmentDirectional.centerStart,
  widthFactor: widthFactor,
  child: Container(
    height: thick,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(thick / 2),
    ),
  ),
);

/// Texts in one place, each faded in as [index] reaches it.
Widget _textChoice(List<String> texts, double index, TextStyle style) => Stack(
  children: [
    for (final (at, text) in texts.indexed)
      if ((index - at).abs() < 1)
        Opacity(
          opacity: 1 - (index - at).abs(),
          child: Text(
            text,
            style: style,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
  ],
);

/// The player's seek bar up close: the played part as a wave, the thumb,
/// and the rest of the song as a thin track.
class _SeekPainter extends CustomPainter {
  _SeekPainter({required this.played, required this.track});

  final Color played;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2;
    final thumb = size.width * 0.3;
    final wave = Path()..moveTo(2, middle);
    for (var x = 2.0; x <= thumb - 6; x += 1) {
      wave.lineTo(x, middle + 2.5 * math.sin((x - 2) / 16 * 2 * math.pi));
    }
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3
      ..color = played;
    canvas.drawPath(wave, stroke);
    canvas.drawLine(
      Offset(thumb, 1.5),
      Offset(thumb, size.height - 1.5),
      stroke,
    );
    canvas.drawLine(
      Offset(thumb + 6, middle),
      Offset(size.width - 2, middle),
      stroke
        ..strokeWidth = 2
        ..color = track,
    );
    canvas.drawCircle(
      Offset(size.width - 2, middle),
      2,
      Paint()..color = track,
    );
  }

  @override
  bool shouldRepaint(_SeekPainter old) =>
      old.played != played || old.track != track;
}

/// The phone player, and its title, line and seek bar up close: the line
/// shows once [line] is on, as its translation with [translation].
class PlayerLyricLinePreview extends StatelessWidget with SettingsDrawing {
  const PlayerLyricLinePreview({
    super.key,
    required this.line,
    required this.translation,
  });

  final bool line;
  final bool translation;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final lineStyle = (theme.textTheme.bodyLarge ?? const TextStyle()).copyWith(
      fontWeight: FontWeight.w500,
      height: 1.4,
      color: colors.primary,
    );
    return SettingsPreviewRow(
      height: _phoneSize.height,
      child: SettingsPreviewMotion<Offset>(
        value: Offset(line ? 1 : 0, translation ? 1 : 0),
        lerp: _lerpOffset,
        builder: (context, value) => LayoutBuilder(
          builder: (context, constraints) {
            final gap = context.tokens.gapLg + context.tokens.gapSm;
            final closeUp = math.min(
              constraints.maxWidth - _phoneSize.width - gap,
              240.0,
            );
            return Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _phone(
                    context,
                    screen: _Screen.player,
                    use: value.dx,
                    line: value.dx,
                  ),
                  SizedBox(width: gap),
                  SizedBox(
                    width: closeUp,
                    child: _drawnText(
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _textBar(
                            context,
                            0.62,
                            12,
                            colors.onSurface.withValues(alpha: 0.75),
                          ),
                          const SizedBox(height: 8),
                          _textBar(
                            context,
                            0.36,
                            8,
                            colors.onSurfaceVariant.withValues(alpha: 0.6),
                          ),
                          _grow(
                            value.dx,
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: _textChoice(
                                [
                                  l10n.lyricsSampleKana,
                                  l10n.lyricsSampleTranslation,
                                ],
                                value.dy,
                                lineStyle,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            height: 12,
                            child: CustomPaint(
                              painter: _SeekPainter(
                                played: colors.onSurface.withValues(alpha: 0.6),
                                track: colors.onSurfaceVariant.withValues(
                                  alpha: 0.35,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The values a [LockScreenLyricsPreview] moves between.
@immutable
class _LockValues {
  const _LockValues(
    this.on,
    this.keepTitle,
    this.version,
    this.notification,
    this.widget,
  );

  final double on;
  final double keepTitle;

  /// 0 original, 1 romanization, 2 translation.
  final double version;
  final double notification;
  final double widget;

  static _LockValues lerp(_LockValues a, _LockValues b, double t) =>
      _LockValues(
        _lerp(a.on, b.on, t),
        _lerp(a.keepTitle, b.keepTitle, t),
        _lerp(a.version, b.version, t),
        _lerp(a.notification, b.notification, t),
        _lerp(a.widget, b.widget, t),
      );

  @override
  bool operator ==(Object other) =>
      other is _LockValues &&
      other.on == on &&
      other.keepTitle == keepTitle &&
      other.version == version &&
      other.notification == notification &&
      other.widget == widget;

  @override
  int get hashCode => Object.hash(on, keepTitle, version, notification, widget);
}

/// The media card up close with the line in the title's or the artist's
/// place, over the lock screen, notification (null: none) and widget.
class LockScreenLyricsPreview extends StatelessWidget with SettingsDrawing {
  const LockScreenLyricsPreview({
    super.key,
    required this.on,
    required this.preference,
    required this.keepTitle,
    required this.notification,
    required this.widget,
  });

  final bool on;
  final LockScreenLyricsPreference preference;
  final bool keepTitle;
  final bool? notification;
  final bool widget;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    double flag(bool value) => value ? 1 : 0;
    final texts = [
      l10n.lyricsSampleKana,
      l10n.lyricsSampleRomanized,
      l10n.lyricsSampleTranslation,
    ];
    final lineStyle = (theme.textTheme.titleSmall ?? const TextStyle())
        .copyWith(color: colors.primary, fontWeight: FontWeight.w600);
    const cardHeight = 52.0;
    return SettingsPreviewRow(
      height: cardHeight + tokens.gapMd + _phoneSize.height,
      mockup: true,
      child: SettingsPreviewMotion<_LockValues>(
        value: _LockValues(
          flag(on),
          flag(keepTitle),
          preference.index.toDouble(),
          flag(on && (notification ?? false)),
          flag(on && widget),
        ),
        lerp: _LockValues.lerp,
        builder: (context, value) => LayoutBuilder(
          builder: (context, constraints) {
            final first = value.on * (1 - value.keepTitle);
            final second = value.on * value.keepTitle;
            Widget slot(double shown, Widget bar) => Stack(
              alignment: AlignmentDirectional.centerStart,
              children: [
                Opacity(opacity: 1 - shown, child: bar),
                if (shown > 0)
                  Opacity(
                    opacity: shown,
                    child: _textChoice(texts, value.version, lineStyle),
                  ),
              ],
            );
            final card = Container(
              width: math.min(constraints.maxWidth, 288),
              height: cardHeight,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(tokens.radiusCover),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  SizedBox(width: tokens.gapMd),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 20,
                          child: slot(
                            first,
                            _textBar(
                              context,
                              0.62,
                              12,
                              colors.onSurface.withValues(alpha: 0.75),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 20,
                          child: slot(
                            second,
                            _textBar(
                              context,
                              0.36,
                              8,
                              colors.onSurfaceVariant.withValues(alpha: 0.6),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
            final places = [
              _phone(
                context,
                screen: _Screen.lock,
                use: value.on,
                line: value.on,
                slot: value.keepTitle,
              ),
              if (notification != null)
                _phone(
                  context,
                  screen: _Screen.notification,
                  use: value.notification,
                  line: value.notification,
                  slot: value.keepTitle,
                ),
              _phone(
                context,
                screen: _Screen.home,
                use: value.widget,
                line: value.widget,
                slot: value.keepTitle,
              ),
            ];
            // A narrow box, as beside the rows, closes the gaps first.
            final gap = math.min(
              _phoneGap,
              math.max(
                0.0,
                (constraints.maxWidth - places.length * _phoneSize.width) /
                    (places.length - 1),
              ),
            );
            return Center(
              child: _drawnText(
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    card,
                    SizedBox(height: tokens.gapMd),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final (index, place) in places.indexed) ...[
                          if (index > 0) SizedBox(width: gap),
                          place,
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The files a download leaves, as rows with sizes: the song, with lyrics
/// inside when [embedded], and a lyrics file under it when [separate].
class LyricsFilesPreview extends StatelessWidget with SettingsDrawing {
  const LyricsFilesPreview({
    super.key,
    required this.embedded,
    required this.separate,
  });

  final bool embedded;
  final bool separate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    final name = (theme.textTheme.bodyLarge ?? const TextStyle()).copyWith(
      color: colors.onSurface,
    );
    final size = (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
      color: colors.onSurfaceVariant,
    );
    const row = 40.0;
    Widget file(IconData icon, String text, int bytes, {double badge = 0}) =>
        SizedBox(
          height: row,
          child: Row(
            children: [
              // The file's tile, with the lyrics mark in its corner.
              Container(
                width: row,
                height: row,
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(tokens.radiusCover),
                ),
                child: Stack(
                  children: [
                    Center(
                      child: AppIcon(
                        icon,
                        size: 24,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (badge > 0)
                      PositionedDirectional(
                        end: 0,
                        bottom: 0,
                        child: Transform.scale(
                          scale: badge,
                          child: Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              color: colors.primary,
                              shape: BoxShape.circle,
                            ),
                            child: AppIcon(
                              Icons.lyrics_rounded,
                              size: 12,
                              color: colors.onPrimary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(width: tokens.rowIconGap),
              Expanded(
                child: Text(
                  text,
                  style: name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SizedBox(width: tokens.gapMd),
              Text(formatBytes(bytes), style: size, maxLines: 1),
            ],
          ),
        );
    return SettingsPreviewMotion<Offset>(
      value: Offset(embedded ? 1 : 0, separate ? 1 : 0),
      lerp: _lerpOffset,
      builder: (context, value) => SettingsPreviewRow(
        height: row + value.dy * (tokens.gapSm + row),
        child: _drawnText(
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              file(
                Icons.audio_file_outlined,
                '${l10n.lyricsSampleFileName}.flac',
                35862118,
                badge: value.dx,
              ),
              _grow(
                value.dy,
                Padding(
                  padding: EdgeInsets.only(top: tokens.gapSm),
                  child: file(
                    Icons.description_outlined,
                    '${l10n.lyricsSampleFileName}.lrc',
                    2150,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A Japanese line being sung with its translation under it once
/// [translated], as a placeholder until then; [romanized] adds how it is
/// sung between them, and [synced] lights the added lines word by word with
/// the singing.
class LyricsTranslationPreview extends StatelessWidget with SettingsDrawing {
  const LyricsTranslationPreview({
    super.key,
    required this.translated,
    required this.romanized,
    required this.synced,
  });

  final bool translated;
  final bool romanized;
  final bool synced;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final lit = colors.onSurface;
    final pending = colors.onSurfaceVariant.withValues(alpha: 0.6);
    final plain = colors.onSurface.withValues(alpha: 0.8);
    return SettingsPreviewMotion<_TranslationValues>(
      value: _TranslationValues(
        translated ? 1 : 0,
        romanized ? 1 : 0,
        synced ? 1 : 0,
      ),
      lerp: _TranslationValues.lerp,
      builder: (context, value) {
        const gap = 6.0;
        final line = _lineStyle(context);
        final romanization = _supplementStyle(context, translation: false);
        final translation = _supplementStyle(context, translation: true);
        Text supplement(String text, {required TextStyle style}) => Text.rich(
          _sungSpan(
            text,
            sung: 0.5,
            lit: lit,
            pending: pending,
            plain: plain,
            timed: value.synced,
          ),
          style: style,
          strutStyle: _strut(style),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        );
        return SettingsPreviewRow(
          height:
              _heightOf(line) +
              value.romanized * (gap + _heightOf(romanization)) +
              gap +
              _heightOf(translation) +
              _descenderRoom,
          child: _drawnText(
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text.rich(
                  _sungSpan(
                    l10n.lyricsSampleKanji,
                    sung: 0.5,
                    lit: lit,
                    pending: pending,
                  ),
                  style: line,
                  strutStyle: _strut(line),
                  maxLines: 1,
                  textAlign: TextAlign.center,
                ),
                _grow(
                  value.romanized,
                  alignment: Alignment.topCenter,
                  Padding(
                    padding: const EdgeInsets.only(top: gap),
                    child: supplement(
                      l10n.lyricsSampleRomanized,
                      style: romanization,
                    ),
                  ),
                ),
                const SizedBox(height: gap),
                SizedBox(
                  height: _heightOf(translation),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Waiting for a translation: where it will go.
                      Opacity(
                        opacity: 1 - value.translated,
                        child: FractionallySizedBox(
                          widthFactor: 0.56,
                          child: Container(
                            height: 12,
                            decoration: BoxDecoration(
                              color: colors.outlineVariant,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                        ),
                      ),
                      Opacity(
                        opacity: value.translated,
                        child: supplement(
                          l10n.lyricsSampleTranslation,
                          style: translation,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: _descenderRoom),
              ],
            ),
          ),
        );
      },
    );
  }
}

@immutable
class _TranslationValues {
  const _TranslationValues(this.translated, this.romanized, this.synced);

  final double translated;
  final double romanized;
  final double synced;

  static _TranslationValues lerp(
    _TranslationValues a,
    _TranslationValues b,
    double t,
  ) => _TranslationValues(
    _lerp(a.translated, b.translated, t),
    _lerp(a.romanized, b.romanized, t),
    _lerp(a.synced, b.synced, t),
  );

  @override
  bool operator ==(Object other) =>
      other is _TranslationValues &&
      other.translated == translated &&
      other.romanized == romanized &&
      other.synced == synced;

  @override
  int get hashCode => Object.hash(translated, romanized, synced);
}
