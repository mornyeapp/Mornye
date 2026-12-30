import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/word_timing/word_times.dart';
import 'package:mornye/widgets/decorative_phase.dart';

/// A sentence under the voice that sings it: each word lights up while its
/// bars do. Still and lit whole with reduced motion.
class WordTimingPicture extends StatefulWidget {
  const WordTimingPicture({super.key, this.scale = 1});

  final double scale;

  @override
  State<WordTimingPicture> createState() => _WordTimingPictureState();
}

class _WordTimingPictureState extends State<WordTimingPicture> {
  final _phase = DecorativePhase(const Duration(milliseconds: 5600));
  _Sentence? _sentence;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context)) {
      _phase.start();
    } else {
      _phase.stop();
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    _sentence?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = (theme.textTheme.titleLarge ?? const TextStyle()).copyWith(
      fontSize: 23 * widget.scale,
      height: 1.25,
      fontWeight: FontWeight.w700,
      letterSpacing: 0,
    );
    final text = context.l10n.wordTimingSample;
    final direction = Directionality.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final key = (text, style, width, direction, scheme.onSurface);
            var sentence = _sentence;
            if (sentence == null || sentence.key != key) {
              sentence?.dispose();
              sentence = _sentence = _Sentence(
                key,
                text: text,
                style: style,
                width: width,
                direction: direction,
                scale: widget.scale,
                ink: scheme.onSurface,
              );
            }
            return CustomPaint(
              size: Size(width, sentence.height),
              painter: _PicturePainter(
                sentence: sentence,
                phase: _phase,
                still: still,
                lit: scheme.primary,
                rest: scheme.onSurface.withValues(alpha: 0.22),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Word {
  _Word(this.rest, this.lit, this.start, this.end);

  final TextPainter rest;
  final TextPainter lit;

  /// When it is sung, from 0 to 1 of the sentence.
  final double start;
  final double end;
  Offset place = Offset.zero;
  List<double> bars = const [];

  double get width => rest.width;
}

class _Sentence {
  _Sentence(
    this.key, {
    required String text,
    required TextStyle style,
    required double width,
    required this.direction,
    required this.scale,
    required Color ink,
  }) {
    TextPainter painter(String word, TextStyle style, Color color) =>
        TextPainter(
          text: TextSpan(
            text: word,
            style: style.copyWith(color: color),
          ),
          textDirection: direction,
          maxLines: 1,
        )..layout();
    // Longer words are sung longer, and a comma takes a breath.
    final parts = wordTimingParts(text);
    final lengths = [for (final part in parts) 1.5 + part.trim().length];
    final breaths = [
      for (final part in parts) RegExp(r'[,،、，;:]').hasMatch(part) ? 2.5 : 0.0,
    ];
    final whole = [...lengths, ...breaths].fold(0.0, (a, b) => a + b);
    var at = 0.0;
    var size = style;
    // A narrow page takes smaller type before a third row.
    for (final shrink in const [1.0, 0.9, 0.8, 0.7]) {
      size = style.copyWith(fontSize: style.fontSize! * shrink);
      final probe = painter(text, size, ink);
      final total = probe.width;
      probe.dispose();
      if (total <= width * 1.75) break;
    }
    for (final (index, part) in parts.indexed) {
      final word = part.trimRight();
      words.add(
        _Word(
          painter(word, size, ink.withValues(alpha: 0.42)),
          painter(word, size, ink),
          at / whole,
          (at + lengths[index]) / whole,
        ),
      );
      at += lengths[index] + breaths[index];
    }
    final gap = parts.any((part) => part.endsWith(' '))
        ? size.fontSize! * 0.42
        : size.fontSize! * 0.06;
    final rows = _rows(width, gap);
    final line = words.isEmpty ? 0.0 : words.first.rest.height;
    final row = barRoom + 6 * scale + line;
    final between = 14 * scale;
    for (final (index, row_) in rows.indexed) {
      final used =
          row_.fold(0.0, (sum, word) => sum + word.width) +
          gap * (row_.length - 1);
      var x = (width - used) / 2;
      final y = index * (row + between);
      for (final word in row_) {
        final left = direction == TextDirection.rtl
            ? width - x - word.width
            : x;
        word.place = Offset(left, y + barRoom + 6 * scale);
        x += word.width + gap;
      }
    }
    height = math.max(0, rows.length * (row + between) - between);
    for (final (index, word) in words.indexed) {
      final count = math.max(1, (word.width / (7.4 * scale)).floor());
      word.bars = [
        for (var j = 0; j < count; j++)
          0.3 +
              0.7 *
                  math.sin(index * 2.7 + j * 1.9 + 0.8).abs() *
                  math.pow(math.sin((j + 0.8) / (count + 0.6) * math.pi), 0.6),
      ];
    }
  }

  final Object key;
  final TextDirection direction;
  final double scale;
  final words = <_Word>[];
  late final double height;

  double get barRoom => 40 * scale;

  /// The words in as few rows as they take, about as long as each other.
  List<List<_Word>> _rows(double width, double gap) {
    final total =
        words.fold(0.0, (sum, word) => sum + word.width) +
        gap * math.max(0, words.length - 1);
    final count = math.max(1, (total / width).ceil());
    // One row of a sentence this long would be a thin line in a wide page.
    final wanted = count == 1 && words.length > 4 ? 2 : count;
    final goal = total / wanted;
    final rows = <List<_Word>>[[]];
    var used = 0.0;
    for (final word in words) {
      final next = used + (rows.last.isEmpty ? 0 : gap) + word.width;
      final breaks =
          rows.last.isNotEmpty &&
          (next > width ||
              rows.length < wanted && next - word.width / 2 > goal);
      if (breaks) {
        rows.add([word]);
        used = word.width;
      } else {
        rows.last.add(word);
        used = next;
      }
    }
    return rows;
  }

  void dispose() {
    for (final word in words) {
      word.rest.dispose();
      word.lit.dispose();
    }
  }
}

class _PicturePainter extends CustomPainter {
  _PicturePainter({
    required this.sentence,
    required this.phase,
    required this.still,
    required this.lit,
    required this.rest,
  }) : super(repaint: still ? null : phase);

  final _Sentence sentence;
  final DecorativePhase phase;
  final bool still;
  final Color lit;
  final Color rest;

  // The sentence is sung, stays lit, then goes dark for the next time.
  static const _from = 0.07;
  static const _to = 0.74;
  static const _out = 0.9;

  static double _smooth(double t) {
    final x = t.clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = phase.value;
    final sung = (t - _from) / (_to - _from);
    final fading = still ? 0.0 : _smooth((t - _out) / (0.985 - _out));
    final scale = sentence.scale;
    final stroke = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.6 * scale;
    final rtl = sentence.direction == TextDirection.rtl;
    for (final word in sentence.words) {
      final raw = still
          ? 1.0
          : ((sung - word.start) / (word.end - word.start)).clamp(0.0, 1.0);
      final lift = still ? 0.0 : _smooth(raw * 3) * (1 - fading);
      final count = word.bars.length;
      final pitch = word.width / count;
      final base = word.place.dy - 6 * scale;
      final middle = base - sentence.barRoom / 2;
      for (var j = 0; j < count; j++) {
        final on = (raw * count - j).clamp(0.0, 1.0) * (1 - fading);
        final tall =
            (5 + 33 * word.bars[j] * (0.78 + 0.26 * on * (raw < 1 ? 1 : 0.8))) *
            scale;
        final along = pitch * (j + 0.5);
        final x = word.place.dx + (rtl ? word.width - along : along);
        final half = math.max(0.0, (tall - stroke.strokeWidth) / 2);
        stroke.color = Color.lerp(rest, lit, on)!;
        canvas.drawLine(
          Offset(x, middle - half),
          Offset(x, middle + half),
          stroke,
        );
      }
      final place = word.place.translate(0, -2 * scale * lift);
      word.rest.paint(canvas, place);
      if (raw <= 0 || fading >= 1) continue;
      final box = place & word.rest.size;
      final edge = box.width * raw;
      canvas
        ..save()
        ..clipRect(
          rtl
              ? Rect.fromLTRB(box.right - edge, box.top, box.right, box.bottom)
              : Rect.fromLTRB(box.left, box.top, box.left + edge, box.bottom),
        );
      if (fading > 0) {
        canvas.saveLayer(
          box,
          Paint()..color = Color.fromRGBO(0, 0, 0, 1 - fading),
        );
        word.lit.paint(canvas, place);
        canvas.restore();
      } else {
        word.lit.paint(canvas, place);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PicturePainter old) =>
      old.sentence != sentence ||
      old.still != still ||
      old.lit != lit ||
      old.rest != rest;
}
