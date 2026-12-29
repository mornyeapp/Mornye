import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';

/// How large the words of a page are.
@immutable
class WordSizes {
  const WordSizes(
    this.headline,
    this.message,
    this.gap, {
    this.balanced = false,
  });

  static const phone = WordSizes([46, 42, 38, 34, 30], 16.5, 13);

  /// The headline takes the first of these that fits.
  final List<double> headline;
  final double message;

  /// Between the headline and the message.
  final double gap;

  /// Whether the lines of the message are about the same length.
  final bool balanced;
}

/// The headline and the line under it. The words come in one by one.
class StageWords {
  StageWords(this.stage, {this.messageLines = 4, this.sizes = WordSizes.phone});

  static const _tracking = -.034;
  static const _titleHeight = 1.02;

  final OnboardingStage stage;
  final int messageLines;
  final WordSizes sizes;

  String _title = '';
  String _message = '';
  double _width = 0;
  double _textScale = 1;
  Color _color = Colors.black;
  List<_Word> _words = const [];
  double _height = 0;

  double get height => _height;

  /// The height of other words at the same place.
  double heightOf(String title, String message, double width) {
    final other = StageWords(stage, messageLines: messageLines, sizes: sizes)
      ..set(title, message, _color, width);
    final height = other.height;
    other.dispose();
    return height;
  }

  /// The height of the tallest of [texts], for words that change in place.
  double tallestOf(Iterable<(String, String)> texts, double width) {
    final key = (width, stage.textScale);
    if (key == _measuredFor) return _tallest;
    _measuredFor = key;
    _tallest = 0;
    for (final (title, message) in texts) {
      _tallest = math.max(_tallest, heightOf(title, message, width));
    }
    return _tallest;
  }

  (double, double)? _measuredFor;
  double _tallest = 0;

  void set(String title, String message, Color color, double width) {
    if (title == _title &&
        message == _message &&
        color == _color &&
        width == _width &&
        stage.textScale == _textScale) {
      return;
    }
    _title = title;
    _message = message;
    _color = color;
    _width = width;
    _textScale = stage.textScale;
    _layout();
  }

  TextPainter _headline(String text, double size) => stage.layOutText(
    text,
    size: size,
    color: _color,
    weight: FontWeight.w700,
    tracking: _tracking,
    height: _titleHeight,
    maxLines: null,
  );

  void _layout() {
    dispose();
    final (lines, size) = _split(_title);
    final words = <_Word>[];
    var y = 0.0;
    for (final line in lines) {
      final whole = _headline(line, size);
      var from = 0;
      for (final part in line.split(' ')) {
        final x = whole
            .getOffsetForCaret(TextPosition(offset: from), Rect.zero)
            .dx;
        words.add(_Word(_headline(part, size), Offset(x, y)));
        from += part.length + 1;
      }
      y += whole.height;
      whole.dispose();
    }
    final message = stage.layOutText(
      _message,
      size: sizes.message * _textScale,
      color: _color,
      weight: FontWeight.w500,
      height: 1.36,
      maxWidth: _width - 12,
      maxLines: messageLines,
    );
    if (sizes.balanced) _balance(message);
    words.add(_Word(message, Offset(0, y + sizes.gap), last: true));
    _words = words;
    _height = y + sizes.gap + message.height;
  }

  /// Makes [text] as narrow as it can be without another line.
  void _balance(TextPainter text) {
    final height = text.height;
    if (text.computeLineMetrics().length < 2) return;
    var narrow = _width / 2;
    var wide = _width - 12;
    while (wide - narrow > 4) {
      final width = (narrow + wide) / 2;
      text.layout(maxWidth: width);
      if (text.height > height || text.didExceedMaxLines) {
        narrow = width;
      } else {
        wide = width;
      }
    }
    text.layout(maxWidth: wide);
  }

  double _measure(String text, double size) {
    final painter = _headline(text, size);
    final width = painter.width;
    painter.dispose();
    return width;
  }

  void dispose() {
    for (final word in _words) {
      word.painter.dispose();
    }
    _words = const [];
  }

  /// Two lines in the largest size that fits: as the text breaks itself, or
  /// of about the same length.
  (List<String>, double) _split(String text) {
    if (text.contains('\n')) {
      final lines = text.split('\n');
      for (final size in sizes.headline) {
        if (lines.every((line) => _measure(line, size) <= _width)) {
          return (lines, size);
        }
      }
    }
    final title = text.replaceAll('\n', ' ');
    final parts = title.split(' ');
    for (final size in sizes.headline) {
      if (parts.length < 2) {
        if (_measure(title, size) <= _width) return ([title], size);
        continue;
      }
      List<String>? best;
      var narrowest = double.infinity;
      for (var i = 1; i < parts.length; i++) {
        final lines = [
          parts.sublist(0, i).join(' '),
          parts.sublist(i).join(' '),
        ];
        final widest = math.max(
          _measure(lines[0], size),
          _measure(lines[1], size),
        );
        if (widest < narrowest) {
          narrowest = widest;
          best = lines;
        }
      }
      if (best != null && narrowest <= _width) return (best, size);
    }
    return (_wrap(title, sizes.headline.last), sizes.headline.last);
  }

  /// For titles too long for two lines, and for scripts without spaces.
  List<String> _wrap(String title, double size) {
    final lines = <String>[];
    var line = '';
    final spaced = title.contains(' ');
    for (final part in spaced ? title.split(' ') : title.characters) {
      final longer = line.isEmpty ? part : '$line${spaced ? ' ' : ''}$part';
      if (line.isNotEmpty && _measure(longer, size) > _width) {
        lines.add(line);
        line = part;
      } else {
        line = longer;
      }
    }
    return [...lines, line];
  }

  /// Paints the words that came in [t] seconds ago. [leaving] fades them and
  /// [push] moves each word a little more than the next one.
  void paint(
    Canvas canvas,
    double t, {
    double? top,
    double leaving = 0,
    double push = 0,
    bool entering = false,
  }) {
    final gone = entering ? 1.0 : 1 - leaving * 1.4;
    if (gone <= 0) return;
    final from = top ?? stage.wordsTop;
    for (final (i, word) in _words.indexed) {
      final come = stage.rise(t, after: i * .055, stiffness: 240, damping: .78);
      final opacity =
          (come * 1.5).clamp(0.0, 1.0) * gone * (word.last ? .86 : 1);
      if (opacity <= .01) continue;
      final painter = word.painter;
      final bounds = (Offset.zero & painter.size).inflate(8);
      canvas
        ..save()
        ..translate(
          stage.wordsLeft + word.at.dx + push * (.7 + (_words.length - i) * .3),
          from + word.at.dy + (1 - come) * 44,
        );
      if (come != 1) {
        canvas
          ..translate(painter.width / 2, painter.height / 2)
          ..rotate((1 - come) * 7 * math.pi / 180)
          ..translate(-painter.width / 2, -painter.height / 2);
      }
      final faded = opacity < .995;
      if (faded) {
        canvas.saveLayer(
          bounds,
          Paint()..color = Colors.black.withValues(alpha: opacity),
        );
      }
      painter.paint(canvas, Offset.zero);
      if (faded) canvas.restore();
      canvas.restore();
    }
  }
}

class _Word {
  const _Word(this.painter, this.at, {this.last = false});

  final TextPainter painter;
  final Offset at;

  /// The line under the headline, one step quieter.
  final bool last;
}
