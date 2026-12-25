import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/settings_previews.dart';

double _lerp(double a, double b, double t) => lerpDouble(a, b, t)!;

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
      value: (
        translated: translated ? 1 : 0,
        romanized: romanized ? 1 : 0,
        synced: synced ? 1 : 0,
      ),
      lerp: (a, b, t) => (
        translated: _lerp(a.translated, b.translated, t),
        romanized: _lerp(a.romanized, b.romanized, t),
        synced: _lerp(a.synced, b.synced, t),
      ),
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

typedef _TranslationValues = ({
  double translated,
  double romanized,
  double synced,
});
