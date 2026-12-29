import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:html/dom.dart' as dom;
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/editorial_notes.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopHairline, DesktopTextAction;
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart'
    show DesktopSheetButtons;
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/tv_navigation.dart';
import 'package:mornye/widgets/settings_group.dart'
    show connectedRowRadius, materialRefreshedLayout, settingsGroupColor;
import 'package:mornye/utils/adaptive_layout.dart'
    show PageColumn, desktopReadingMaxWidth, wideListInset;

/// Opens [text] in the Material reading sheet, for a page that shows its
/// first lines itself.
Future<void> showFullDescription(
  BuildContext context, {
  required String title,
  required String text,
}) => showAppModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  useRootNavigator: true,
  builder: (_) => _DescriptionSheet(
    title: title,
    text: _AlbumDescriptionState._parse(text),
  ),
);

/// The Material reading sheet, or dialog on a computer: the app's sheet
/// title, with its close button, over the text.
class _DescriptionSheet extends StatelessWidget {
  const _DescriptionSheet({required this.title, required this.text});

  final String title;
  final TextSpan text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    return AppBottomSheet(
      key: const ValueKey('album-description-sheet'),
      title: title,
      titleTrailing: AppIconButton(
        icon: const AppIcon(Icons.close_rounded),
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        onPressed: () => Navigator.of(context).pop(),
      ),
      maxHeightFactor: 0.9,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          tokens.gapXl,
          tokens.gapSm,
          tokens.gapXl,
          tokens.gapXl,
        ),
        child: SelectionArea(
          child: Text.rich(
            text,
            style: theme.textTheme.bodyLarge?.copyWith(
              height: 1.45,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// A short editorial preview below the album controls, with a full reading sheet.
class AlbumDescription extends StatefulWidget {
  const AlbumDescription({
    super.key,
    required this.title,
    required this.description,
    this.underSheetEdge = false,
    this.inHeader = false,
  });

  final String title;
  final String description;

  /// Mornye on a computer: up to three lines in the header over its
  /// actions, the last fading out before a MORE label, as in the reference.
  final bool inHeader;

  /// Whether it is the first thing on the sheet a Material header rounds
  /// off. The round edge is its space above, so it adds none of its own.
  final bool underSheetEdge;

  @override
  State<AlbumDescription> createState() => _AlbumDescriptionState();
}

class _AlbumDescriptionState extends State<AlbumDescription> {
  static final _horizontalWhitespace = RegExp(r'[\t\f\v ]+');

  String? _parsedSource;
  late TextSpan _parsedSpan;
  bool _isEmpty = true;

  Object? _measureKey;
  bool _hasMore = false;

  void _ensureParsed() {
    if (_parsedSource == widget.description) return;
    _parsedSource = widget.description;
    _measureKey = null;
    _parsedSpan = _parse(widget.description);
    _isEmpty = _parsedSpan.toPlainText().trim().isEmpty;
  }

  static TextSpan _parse(String description) {
    final fragment = parseEditorialNotes(description);
    final formatted = fragment.children.isNotEmpty;
    List<InlineSpan> spans(List<dom.Node> nodes) => [
      for (final node in nodes)
        if (node is dom.Text)
          TextSpan(
            text: formatted
                // Catalog notes can mix inline markup with literal paragraph
                // breaks. Only collapse horizontal whitespace.
                ? node.data.replaceAll(_horizontalWhitespace, ' ')
                : node.data,
          )
        else if (node is dom.Element)
          if (node.localName == 'br')
            const TextSpan(text: '\n')
          else ...[
            TextSpan(
              style: switch (node.localName) {
                'b' || 'strong' => const TextStyle(fontWeight: FontWeight.bold),
                'i' || 'em' => const TextStyle(fontStyle: FontStyle.italic),
                _ => null,
              },
              children: spans(node.nodes),
            ),
            if (node.localName == 'p' || node.localName == 'div')
              const TextSpan(text: '\n\n'),
          ],
    ];
    TextSpan trimEnd(TextSpan span) {
      final children = List<InlineSpan>.of(span.children ?? const []);
      while (children.isNotEmpty) {
        final last = trimEnd(children.last as TextSpan);
        if (last.toPlainText().isNotEmpty) {
          children[children.length - 1] = last;
          return TextSpan(
            text: span.text,
            style: span.style,
            children: children,
          );
        }
        children.removeLast();
      }
      return TextSpan(text: span.text?.trimRight(), style: span.style);
    }

    // Paragraph separators at the end are not hidden editorial content.
    return trimEnd(TextSpan(children: spans(fragment.nodes)));
  }

  void _showFullDescription(BuildContext context, TextSpan text) {
    showAppModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      builder: (context) {
        final theme = Theme.of(context);
        if (context.isMornye && isDesktopPlatform) {
          return _desktopPanel(context, text);
        }
        if (materialRefreshedLayout(context)) {
          return _DescriptionSheet(title: widget.title, text: text);
        }
        // As tall as the text, up to most of the screen.
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Row(
                    children: [
                      HeaderCircleButton(
                        buttonSize: 48,
                        icon: context.isMornye
                            ? CupertinoIcons.xmark
                            : Icons.close,
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).closeButtonTooltip,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: Text(
                          widget.title,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                    child: SelectionArea(
                      child: Text.rich(
                        text,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontSize: context.isMornye ? 18 : 16,
                          height: 1.45,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// A computer's reading panel: the 15 pt title, 13 pt text and a Close
  /// capsule at the end.
  Widget _desktopPanel(BuildContext context, TextSpan text) {
    final theme = Theme.of(context);
    final edge = context.tokens.gapXl;
    return AppBottomSheet(
      key: const ValueKey('album-description-desktop'),
      title: widget.title,
      maxHeightFactor: 0.8,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(edge, 4, edge, 0),
              child: SelectionArea(
                child: Text.rich(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    height: 1.45,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: edge),
            child: DesktopSheetButtons(
              children: [
                DesktopPushButton(
                  label: MaterialLocalizations.of(context).closeButtonLabel,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The page's preview on a computer: 13 pt gray lines with a small More
  /// text link at the end, no ink, over a hairline.
  Widget _desktopPreview(
    BuildContext context,
    TextSpan text,
    TextStyle? style,
    String more,
    bool hasMore,
  ) {
    final open = hasMore ? () => _showFullDescription(context, text) : null;
    return Column(
      key: const ValueKey('album-description-desktop-preview'),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: open,
                  child: Text.rich(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
              ),
              if (hasMore) ...[
                const SizedBox(width: 8),
                DesktopTextAction(label: more, onPressed: open),
              ],
            ],
          ),
        ),
        const DesktopHairline(),
      ],
    );
  }

  // The header's lines, and MORE's room as measured: the last line fades
  // over 28 pt and ends 3.5 pt before the label.
  static const _headerMaxLines = 3;
  static const _headerLineHeight = 16.0;
  static const _headerFade = 28.0;
  static const _headerMoreGap = 3.5;

  /// The header's preview: 13 pt gray lines, the last one fading before a
  /// small MORE at the end when the notes run longer.
  Widget _headerPreview(BuildContext context, TextSpan text, String more) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      height: _headerLineHeight / 13,
      color: theme.colorScheme.onSurfaceVariant,
    );
    final moreStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
    );
    final label = more.toUpperCase();
    return LayoutBuilder(
      key: const ValueKey('album-description-header'),
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final body = Text.rich(
          text,
          maxLines: _headerMaxLines,
          overflow: TextOverflow.clip,
          style: style,
        );
        final painter = _painter(context, text, style, _headerMaxLines)
          ..layout(maxWidth: width);
        if (!painter.didExceedMaxLines) {
          painter.dispose();
          return body;
        }
        final last = painter.computeLineMetrics().last;
        final height = painter.height;
        painter.dispose();
        final morePainter = _painter(
          context,
          TextSpan(text: label),
          moreStyle,
          1,
        )..layout();
        final moreWidth = morePainter.width;
        final moreBaseline = morePainter.computeDistanceToActualBaseline(
          TextBaseline.alphabetic,
        );
        morePainter.dispose();

        final rtl = Directionality.of(context) == TextDirection.rtl;
        final fadeEnd = width - moreWidth - _headerMoreGap;
        final fadeStart = fadeEnd - _headerFade;
        double side(double x) => rtl ? width - x : x;
        // The end of the last line, which fades; the rest stays solid.
        final lastTop = height - last.height;
        final fading = rtl
            ? Rect.fromLTRB(0, lastTop, side(fadeStart), height)
            : Rect.fromLTRB(fadeStart, lastTop, width, height);
        void open() => _showFullDescription(context, text);
        return TvTapTarget(
          behavior: HitTestBehavior.opaque,
          onTap: open,
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              children: [
                ClipPath(clipper: _ExceptRect(fading), child: body),
                ExcludeSemantics(
                  child: ClipRect(
                    clipper: _OnlyRect(fading),
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (_) =>
                          LinearGradient(
                            colors: rtl
                                ? const [Colors.transparent, Colors.white]
                                : const [Colors.white, Colors.transparent],
                          ).createShader(
                            Rect.fromLTRB(
                              rtl ? side(fadeEnd) : fadeStart,
                              0,
                              rtl ? side(fadeStart) : fadeEnd,
                              1,
                            ),
                          ),
                      child: body,
                    ),
                  ),
                ),
                PositionedDirectional(
                  end: 0,
                  top: last.baseline - moreBaseline,
                  child: Semantics(
                    button: true,
                    label: more,
                    onTap: open,
                    excludeSemantics: true,
                    child: Text(label, style: moreStyle),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The Material preview: the notes in a box of the rows below, on the
  /// list's own column at any width, which opens the full text.
  Widget _boxPreview(BuildContext context, TextSpan text, String more) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final edge = PageColumn.marginOf(context) + wideListInset(context);
    final box = LayoutBuilder(
      builder: (context, constraints) {
        final hasMore = _measureHasMore(
          context,
          constraints.maxWidth - 2 * tokens.gapLg,
          style,
        );
        return ExpressivePressable(
          color: settingsGroupColor(context),
          shape: RoundedRectangleBorder(
            borderRadius: connectedRowRadius(context, first: true, last: true),
          ),
          onTap: hasMore ? () => _showFullDescription(context, text) : null,
          child: Padding(
            padding: EdgeInsets.all(tokens.gapLg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Text.rich(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
                if (hasMore) ...[
                  SizedBox(width: tokens.gapSm),
                  Text(
                    more,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
    return Padding(
      key: const ValueKey('album-description-box'),
      // The rows below keep their own gap to it.
      padding: EdgeInsets.fromLTRB(
        edge,
        widget.underSheetEdge ? 0 : tokens.gapSm,
        edge,
        0,
      ),
      // A computer keeps the lines to a reading length on a wide column.
      child: isDesktopPlatform
          ? Align(
              alignment: AlignmentDirectional.topStart,
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: desktopReadingMaxWidth,
                ),
                child: box,
              ),
            )
          : box,
    );
  }

  /// A painter laid out as a [Text] here would be, for measuring.
  TextPainter _painter(
    BuildContext context,
    TextSpan text,
    TextStyle? style,
    int maxLines,
  ) {
    var effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
    if (MediaQuery.boldTextOf(context)) {
      effectiveStyle = effectiveStyle.merge(
        const TextStyle(fontWeight: FontWeight.bold),
      );
    }
    return TextPainter(
      text: TextSpan(style: effectiveStyle, children: [text]),
      maxLines: maxLines,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    );
  }

  bool _measureHasMore(
    BuildContext context,
    double maxWidth,
    TextStyle? previewStyle,
  ) {
    final defaultStyle = DefaultTextStyle.of(context).style;
    final boldText = MediaQuery.boldTextOf(context);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    final key = (
      maxWidth,
      defaultStyle,
      previewStyle,
      boldText,
      direction,
      scaler,
      locale,
    );
    if (_measureKey == key) return _hasMore;
    final painter = _painter(context, _parsedSpan, previewStyle, 2)
      ..layout(maxWidth: maxWidth);
    _hasMore = painter.didExceedMaxLines;
    painter.dispose();
    _measureKey = key;
    return _hasMore;
  }

  @override
  Widget build(BuildContext context) {
    _ensureParsed();
    if (_isEmpty) return const SizedBox.shrink();
    final text = _parsedSpan;
    final theme = Theme.of(context);
    final more = MaterialLocalizations.of(context).moreButtonTooltip;
    if (widget.inHeader) return _headerPreview(context, text, more);
    if (materialRefreshedLayout(context)) {
      return _boxPreview(context, text, more);
    }
    final desktop = context.isMornye && isDesktopPlatform;
    final previewStyle = desktop
        ? theme.textTheme.bodyMedium?.copyWith(
            fontSize: 13,
            height: 1.35,
            color: theme.colorScheme.onSurfaceVariant,
          )
        : theme.textTheme.bodyLarge?.copyWith(
            fontSize: context.isMornye ? 17 : 16,
            height: 1.4,
            color: theme.colorScheme.onSurfaceVariant,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hasMore = _measureHasMore(
            context,
            constraints.maxWidth,
            previewStyle,
          );
          if (desktop) {
            return _desktopPreview(context, text, previewStyle, more, hasMore);
          }
          return Column(
            children: [
              InkWell(
                onTap: hasMore
                    ? () => _showFullDescription(context, text)
                    : null,
                child: Padding(
                  padding: EdgeInsets.only(
                    top: widget.underSheetEdge ? 0 : 8,
                    bottom: 8,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text.rich(
                          text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: previewStyle,
                          // The line's own space above would add to the edge.
                          textHeightBehavior: widget.underSheetEdge
                              ? const TextHeightBehavior(
                                  applyHeightToFirstAscent: false,
                                )
                              : null,
                        ),
                      ),
                      if (hasMore) ...[
                        const SizedBox(width: 8),
                        Text(
                          context.isMornye ? more.toUpperCase() : more,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Divider(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.15),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Everything but [rect].
class _ExceptRect extends CustomClipper<Path> {
  const _ExceptRect(this.rect);

  final Rect rect;

  @override
  Path getClip(Size size) => Path.combine(
    PathOperation.difference,
    Path()..addRect(Offset.zero & size),
    Path()..addRect(rect),
  );

  @override
  bool shouldReclip(_ExceptRect oldClipper) => oldClipper.rect != rect;
}

class _OnlyRect extends CustomClipper<Rect> {
  const _OnlyRect(this.rect);

  final Rect rect;

  @override
  Rect getClip(Size size) => rect;

  @override
  bool shouldReclip(_OnlyRect oldClipper) => oldClipper.rect != rect;
}
