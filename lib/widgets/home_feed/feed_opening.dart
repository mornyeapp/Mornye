import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart'
    show mix, segment, smooth;
import 'package:mornye/theme/cover_palette.dart' show CoverPalette;
import 'package:mornye/widgets/home_feed/feed_art.dart';
import 'package:mornye/widgets/home_feed/feed_host.dart';
import 'package:mornye/widgets/home_feed/feed_plan.dart';
import 'package:mornye/widgets/home_feed/feed_tone.dart';
import 'package:mornye/widgets/home_stage/home_stage.dart';
import 'package:mornye/widgets/home_stage/stage_layout.dart';

/// The large pictures a page opens with, on the stage Home uses. Each goes on
/// in its own colour where it ends, with its words on it.
class FeedOpening extends ConsumerStatefulWidget {
  const FeedOpening({
    super.key,
    required this.pictures,
    required this.host,
    this.onFront,
  });

  final List<FeedPicture> pictures;
  final FeedHost host;

  /// The entry that has settled in front.
  final ValueChanged<ExploreItem>? onFront;

  static StageForm Function(double, {double textScale}) formOf(
    BuildContext context,
  ) {
    final viewHeight = MediaQuery.heightOf(context);
    return (width, {textScale = 1}) =>
        StageForm.poster(width, textScale: textScale, viewHeight: viewHeight);
  }

  /// How tall the opening is on a page [width] wide, with what its button
  /// hangs out of it.
  static double heightFor(BuildContext context, double width) {
    final form = formOf(context)(
      width,
      textScale: MediaQuery.textScalerOf(context).scale(16) / 16,
    );
    return form.height + form.playRadius * 0.24;
  }

  @override
  ConsumerState<FeedOpening> createState() => _FeedOpeningState();
}

class _FeedOpeningState extends ConsumerState<FeedOpening> {
  FeedHost get host => widget.host;

  /// Looked up together, so the list keeps its identity between builds.
  late List<ExploreItem> _songs = _songsOf(widget.pictures);

  /// How large the covers were last drawn, for the page one opens.
  double? _coverSide;

  static List<ExploreItem> _songsOf(List<FeedPicture> pictures) => [
    for (final FeedPicture(:item) in pictures)
      if (item.type == 'track') item,
  ];

  @override
  void initState() {
    super.initState();
    _readColors();
  }

  @override
  void didUpdateWidget(FeedOpening oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.pictures, widget.pictures)) return;
    _songs = _songsOf(widget.pictures);
    _readColors();
  }

  /// The button takes a tone too, so the colours no service gave are read
  /// here as well as in the pictures.
  void _readColors() {
    for (final FeedPicture(:item) in widget.pictures) {
      final cover = feedCoverOf(item);
      if (item.color != null || cover == null) continue;
      if (CoverPalette.peekSourceColor(cover) != null) continue;
      CoverPalette.resolveSourceColor(cover).then((color) {
        if (mounted && color != null) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) => HomeStage(
    formOf: FeedOpening.formOf(context),
    onFront: (pick) {
      final front = widget.pictures.where(
        (picture) => _idOf(picture.item) == pick.id,
      );
      if (front.isNotEmpty) widget.onFront?.call(front.first.item);
    },
    picks: [for (final picture in widget.pictures) _pickOf(context, picture)],
  );

  static String _idOf(ExploreItem item) => '${item.type}:${item.id}';

  StagePick _pickOf(BuildContext context, FeedPicture picture) {
    final item = picture.item;
    final details = item.artists.trim().isNotEmpty
        ? item.artists
        : item.description?.trim() ?? '';
    final song = item.type == 'track'
        ? host.watchSong(context, ref, item, _songs)
        : null;
    void open() => host.open(context, item, coverSide: _coverSide);
    // Known at once for most pictures; the face follows a late one itself.
    final tone = feedToneNow(context, item);
    return StagePick(
      id: _idOf(item),
      title: item.name,
      details: details,
      covers: [(context, side) => FeedArt(item: item, width: side)],
      tint: feedCoverOf(item),
      onOpen: song == null
          ? open
          : song.owned
          ? song.press
          : () => host.menu(context, item),
      onPlay: (_) => song == null ? open() : song.press(),
      onMenu: (context, position) =>
          host.menu(context, item, position: position),
      action: StageAction(
        icon: song?.action.icon ?? Icons.arrow_forward_rounded,
        label: song == null
            ? context.l10n.desktopMenuOpen
            : feedActionLabel(context, song.action),
        color: tone.button,
        onColor: tone.onButton,
        progress: song?.action.busy ?? false
            ? host.watchProgress(ref, item)
            : null,
      ),
      face: (context, view) => FeedToneBuilder(
        item: item,
        builder: (context, tone) {
          _coverSide = view.form.over ? view.frontWidth : view.form.height;
          return _Poster(
            picture: picture,
            details: details,
            tone: tone,
            view: view,
          );
        },
      ),
    );
  }
}

/// A picture of the opening: over its words on a narrow page, beside them on
/// a wide one.
class _Poster extends StatelessWidget {
  const _Poster({
    required this.picture,
    required this.details,
    required this.tone,
    required this.view,
  });

  final FeedPicture picture;
  final String details;
  final FeedTone tone;
  final StageView view;

  @override
  Widget build(BuildContext context) {
    final item = picture.item;
    final form = view.form;
    final front = view.frontWidth;
    final wide = item.featuredCoverUrl;
    final ownWide = !form.over && wide != null && wide.isNotEmpty;
    // A wide picture is three by two.
    final art = form.over
        ? Size.square(front)
        : Size(ownWide ? form.height * 1.5 : form.height, form.height);
    final strip = form.strips.first;
    return ColoredBox(
      color: tone.fill,
      child: Flow(
        clipBehavior: Clip.none,
        delegate: _PosterFlow(
          view: view,
          art: art,
          strip: strip,
          mirrored: Directionality.of(context) == TextDirection.rtl,
        ),
        children: [
          FeedArt(
            item: item,
            url: ownWide ? wide : null,
            width: art.width,
            height: art.height,
            fill: tone.fill,
          ),
          if (form.over)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: feedFade(
                  tone.fill,
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  from:
                      math.min(art.height * 0.58, form.height * 0.46) /
                      form.height,
                  to: math.min(1, (art.height - 2) / form.height),
                ),
              ),
            )
          else
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: feedFade(
                  tone.fill,
                  begin: AlignmentDirectional.centerEnd,
                  end: AlignmentDirectional.centerStart,
                ),
              ),
            ),
          _PosterWords(
            picture: picture,
            details: details,
            tone: tone,
            form: form,
          ),
          if (!form.over && strip >= _PosterFlow.namedStrip)
            _StripName(name: item.name, tone: tone),
          SizedBox(key: view.lift),
        ],
      ),
    );
  }
}

class _PosterFlow extends FlowDelegate {
  _PosterFlow({
    required this.view,
    required this.art,
    required this.strip,
    required this.mirrored,
  }) : _size = Size(view.frontWidth, view.form.height),
       _over = view.form.over,
       super(repaint: view.moves);

  final StageView view;
  final Size art;

  /// The widest strip.
  final double strip;
  final bool mirrored;

  /// A strip this wide says what it is.
  static const namedStrip = 150.0;

  final bool _over;
  final Size _size;

  double get _fade => art.width * (art.width > art.height ? 0.72 : 0.62);

  /// The words reach into the part of the picture that has faded.
  double get _wordsWidth =>
      math.max(_size.width * 0.46, _size.width - art.width + _fade * 0.66);

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) {
    final height = _size.height;
    return BoxConstraints.tight(switch (i) {
      0 => art,
      1 => _over ? _size : Size(_fade + 1, height),
      2 => _over ? _size : Size(_wordsWidth, height),
      _ when i == 3 && !_over && strip >= namedStrip => Size(strip, height),
      _ => Size.square(_size.shortestSide),
    });
  }

  @override
  void paintChildren(FlowPaintingContext context) {
    final box = context.size.width;
    final width = view.width;
    final front = view.front;
    final grown = 1 + 0.03 * view.hover * (1 - front);

    void put(int i, double x, {double scale = 1, double opacity = 1}) {
      final size = context.getChildSize(i)!;
      final left = x - size.width * (scale - 1) / 2;
      context.paintChild(
        i,
        opacity: opacity,
        transform: Matrix4.identity()
          ..translateByDouble(
            mirrored ? box - left - size.width * scale : left,
            -size.height * (scale - 1) / 2,
            0,
            1,
          )
          ..scaleByDouble(scale, scale, 1, 1),
      );
    }

    // Beside its words a picture keeps to the far end, else to the middle.
    final x = _over || width < art.width
        ? (width - art.width) / 2
        : width - art.width;
    put(0, x, scale: grown);
    if (_over) {
      put(1, 0);
    } else {
      final open = smooth(
        segment(width, art.width, mix(art.width, view.frontWidth, 0.6)),
      );
      if (open > 0.01) put(1, x - 1, opacity: open);
    }
    final said = smooth(segment(front, 0.5, 1));
    if (said > 0.01) put(2, _over ? 0 : -14 * (1 - said), opacity: said);
    final named = !_over && strip >= namedStrip;
    if (named) {
      final shown =
          smooth(segment(width, strip * 0.62, strip * 0.96)) *
          (1 - smooth(segment(front, 0, 0.45)));
      if (shown > 0.01) put(3, 0, opacity: shown);
    }
    put(context.childCount - 1, _over ? 0 : x);
  }

  @override
  bool shouldRepaint(_PosterFlow oldDelegate) => true;

  @override
  bool shouldRelayout(_PosterFlow oldDelegate) =>
      _size != oldDelegate._size ||
      _over != oldDelegate._over ||
      art != oldDelegate.art ||
      strip != oldDelegate.strip;
}

class _PosterWords extends StatelessWidget {
  const _PosterWords({
    required this.picture,
    required this.details,
    required this.tone,
    required this.form,
  });

  final FeedPicture picture;
  final String details;
  final FeedTone tone;
  final StageForm form;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final item = picture.item;
    final over = form.over;
    final description = item.description?.trim() ?? '';
    final tight = form.height < 330;
    final button = form.playRadius * 2 + 12;
    final small = text.bodyLarge!.copyWith(
      fontSize: over ? 15 : 16,
      height: 1.3,
      fontWeight: FontWeight.w500,
      color: tone.quiet,
    );
    final words = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        over ? 22 : 32,
        over ? 0 : 20,
        over ? 20 : 0,
        over ? 22 : 30,
      ),
      child: Column(
        mainAxisSize: over ? MainAxisSize.min : MainAxisSize.max,
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (picture.heading.isNotEmpty)
            Text(
              picture.heading,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: small.copyWith(
                fontSize: over ? 14.5 : 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          const SizedBox(height: 2),
          _FittedTitle(
            item.name,
            largest: over
                ? 38
                : tight
                ? 34
                : 50,
            smallest: over ? 27 : 28,
            style: text.displaySmall!.copyWith(
              color: tone.ink,
              fontWeight: FontWeight.w700,
              letterSpacing: -1,
              height: 1.04,
            ),
          ),
          SizedBox(height: over ? 6 : 10),
          // The name ends above the button in the corner, the last lines
          // beside it.
          Container(
            constraints: BoxConstraints(minHeight: over ? button - 34 : 0),
            alignment: AlignmentDirectional.topStart,
            padding: EdgeInsetsDirectional.only(end: over ? button - 20 : 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (details.isNotEmpty)
                  Text(
                    details,
                    maxLines: over ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: small.copyWith(
                      fontWeight: FontWeight.w600,
                      color: tone.ink,
                    ),
                  ),
                if (!over &&
                    !tight &&
                    description.isNotEmpty &&
                    description != details) ...[
                  const SizedBox(height: 6),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: small.copyWith(fontSize: 14.5, height: 1.42),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    return IgnorePointer(
      child: over ? _Ground(fill: tone.fill, child: words) : words,
    );
  }
}

/// Lets the picture's colour rise behind words that lie over it, as high as
/// they need, so they read on any picture.
class _Ground extends StatelessWidget {
  const _Ground({required this.fill, required this.child});

  final Color fill;
  final Widget child;

  static const _rise = 92.0;
  static const _strength = 0.84;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.end,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Flexible(
        child: SizedBox(
          height: _rise,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  for (var i = 0; i <= 8; i++)
                    fill.withValues(alpha: _strength * smooth(i / 8)),
                ],
              ),
            ),
          ),
        ),
      ),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              fill.withValues(alpha: _strength),
              fill,
              fill,
            ],
            stops: const [0, 0.5, 1],
          ),
        ),
        child: child,
      ),
    ],
  );
}

/// A name in the largest size that keeps its longest word whole and takes two
/// lines at most.
class _FittedTitle extends StatelessWidget {
  const _FittedTitle(
    this.text, {
    required this.style,
    required this.largest,
    required this.smallest,
  });

  final String text;
  final TextStyle style;
  final double largest;
  final double smallest;

  bool _fits(BuildContext context, double size, double width) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(fontSize: size),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 2,
    )..layout(maxWidth: width);
    final fits =
        !painter.didExceedMaxLines && painter.minIntrinsicWidth <= width;
    painter.dispose();
    return fits;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      var size = largest;
      while (size > smallest && !_fits(context, size, constraints.maxWidth)) {
        size = math.max(smallest, size * 0.9);
      }
      return Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: style.copyWith(fontSize: size),
      );
    },
  );
}

/// What a wide strip shows of its picture's words.
class _StripName extends StatelessWidget {
  const _StripName({required this.name, required this.tone});

  final String name;
  final FeedTone tone;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: feedFade(
        tone.fill,
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        from: 0.45,
        to: 0.98,
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 16, 22),
      child: Align(
        alignment: AlignmentDirectional.bottomStart,
        child: Text(
          name,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge!.copyWith(
            color: tone.ink,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            height: 1.14,
          ),
        ),
      ),
    ),
  );
}
