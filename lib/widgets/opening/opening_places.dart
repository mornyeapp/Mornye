import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart'
    show SoftShape;
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/app_icon_mark.dart';
import 'package:mornye/widgets/home_stage/cover_kick.dart';
import 'package:mornye/widgets/home_stage/page_fold.dart';
import 'package:mornye/widgets/motion/mark_title_latch.dart';

/// What the opening of the app looks for on the first page.
enum OpeningPlace {
  /// Home, with its covers and its mark.
  home,

  /// The chosen tab's icon in the bar of a tablet or a phone.
  tab,

  /// The app's icon in a computer's rail.
  icon,
}

/// Tells the opening of the app where [child] is.
class OpeningSpot extends StatefulWidget {
  const OpeningSpot({
    super.key,
    required this.place,
    this.hasMusic = true,
    required this.child,
  });

  final OpeningPlace place;

  /// Whether a Home had music when it was last shown.
  final bool hasMusic;
  final Widget child;

  static final _spots = <_OpeningSpotState>[];

  /// The mounted spot at [place] on the page in front.
  static ({BuildContext context, bool hasMusic})? of(OpeningPlace place) {
    for (final spot in _spots) {
      if (spot.widget.place != place || !spot._inFront) continue;
      return (context: spot.context, hasMusic: spot.widget.hasMusic);
    }
    return null;
  }

  @override
  State<OpeningSpot> createState() => _OpeningSpotState();
}

class _OpeningSpotState extends State<OpeningSpot> {
  bool _inFront = true;

  @override
  void initState() {
    super.initState();
    OpeningSpot._spots.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _inFront =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
  }

  @override
  void dispose() {
    OpeningSpot._spots.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A card of Home that comes in as a whole, with the words on its picture.
class OpeningCard extends SingleChildRenderObjectWidget {
  const OpeningCard({
    super.key,
    required this.corner,
    this.settled = true,
    required super.child,
  });

  /// The radius of the card's corners.
  final double corner;

  /// Whether this place keeps the card it has: while its shelf still reads a
  /// part of the cards, another one may take it.
  final bool settled;

  /// Whether the opening still hides the page and waits for its cards: one
  /// that fades its cover in then shows it at once.
  static bool awaited = false;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderOpeningCard();
}

class _RenderOpeningCard extends RenderRepaintBoundary {
  /// Whether it has been drawn and can be taken a picture of.
  bool get isDrawn => hasSize && layer != null && RasterSnapshots.ready;

  ui.Image picture(double pixelRatio) => (layer! as OffsetLayer).toImageSync(
    Offset.zero & size,
    pixelRatio: pixelRatio,
  );
}

/// Where [box] is in [root], or null once it has left the page.
Rect? _rectIn(RenderBox root, RenderBox box, [Rect? part]) {
  if (!box.attached || !box.hasSize || !root.attached) return null;
  final rect = MatrixUtils.transformRect(
    box.getTransformTo(root),
    part ?? Offset.zero & box.size,
  );
  return rect.isFinite && !rect.isEmpty ? rect : null;
}

/// A cover on Home that is ready to be shown.
class OpeningCover {
  OpeningCover._(
    this._picture,
    this._marker,
    this._part, {
    required double corner,
    required this.shape,
    required this.underBar,
  }) : _corner = corner;

  /// The picture itself, or the card it is on.
  final RenderBox _picture;
  final RenderBox _marker;

  /// What the picture is cut to, in the box of a picture of the stage.
  final Rect Function(Size size)? _part;

  final double _corner;

  /// Set by [take].
  late final ui.Image image;

  /// The soft shape it has on the page, null for a square.
  final SoftShape? shape;

  /// Whether the bar or the player at the bottom lies over a part of it.
  final bool underBar;

  /// The picture's place on the page, a square unless it is a card, and the
  /// box it is cut to.
  Rect rect = Rect.zero;
  Rect? frame;

  /// Its corners on the page, which may be drawn larger than laid out.
  double get corner => _picture.hasSize && _picture.size.width > 0
      ? _corner * rect.width / _picture.size.width
      : _corner;

  /// Keeps the picture until [dispose], also when the page lets go of it.
  void take() => image = switch (_picture) {
    final _RenderOpeningCard card => card.picture(
      rect.width / card.size.width * _pixelRatio,
    ),
    final box => (box as RenderImage).image!.clone(),
  };

  static double get _pixelRatio =>
      ui.PlatformDispatcher.instance.implicitView?.devicePixelRatio ?? 1;

  /// Reads where it is now, as the page may be scrolling.
  void follow(RenderBox root) {
    rect = _rectIn(root, _picture) ?? rect;
    if (_part case final part?) {
      if (!_marker.attached || !_marker.hasSize) return;
      frame = _rectIn(root, _marker, part(_marker.size)) ?? frame;
    }
  }

  void dispose() => image.dispose();
}

/// The covers of the page in [home] whose pictures are loaded, from the top
/// down, and how many are still on their way.
({List<OpeningCover> covers, int waiting}) openingCovers(
  BuildContext home,
  RenderBox root, {
  required int most,
  required int stage,
}) {
  final found = <OpeningCover>[];
  var waiting = 0;
  var large = 0;
  final page = Offset.zero & root.size;
  final bar =
      page.bottom -
      (home.getInheritedWidgetOfExactType<MediaQuery>()?.data.padding.bottom ??
          0);

  void visit(Element element) {
    if (found.length + waiting >= most) return;
    final widget = element.widget;
    if (widget is Offstage && widget.offstage) return;
    final card = widget is OpeningCard;
    if (!card && widget is! FoldCover && widget is! KickedCover) {
      element.visitChildren(visit);
      return;
    }
    final marker = element.findRenderObject();
    if (marker is! RenderBox || !marker.hasSize) return;
    final part = widget is FoldCover ? widget.part : null;
    final box = _rectIn(root, marker, part?.call(marker.size).whole);
    if (box == null) return;
    final seen = box.intersect(page);
    if (seen.width < 16 ||
        seen.height < 16 ||
        seen.width * seen.height < box.width * box.height * .4) {
      return;
    }
    if (part != null && ++large > stage) return;
    RenderImage? largest;
    var corner = card ? widget.corner : 14.0;
    var loaded = true;
    void look(Element inner) {
      final inside = inner.widget;
      if (!card && inside is ClipRRect && inside.borderRadius is BorderRadius) {
        corner = (inside.borderRadius as BorderRadius).topLeft.x;
      }
      final render = inner is RenderObjectElement ? inner.renderObject : null;
      if (render is RenderImage && render.image == null) loaded = false;
      // Its cover is still to come or fades in.
      if (render is RenderAnimatedOpacity && render.opacity.value < 1) {
        loaded = false;
      }
      if (render is RenderImage &&
          render.hasSize &&
          (largest == null || render.size.width > largest!.size.width)) {
        largest = render;
      }
      inner.visitChildren(look);
    }

    element.visitChildren(look);
    final RenderBox? picture;
    if (card) {
      picture =
          widget.settled && loaded && (marker as _RenderOpeningCard).isDrawn
          ? marker
          : null;
    } else {
      picture = largest?.image == null ? null : largest;
    }
    if (picture == null) {
      waiting++;
      return;
    }
    found.add(
      OpeningCover._(
        picture,
        marker,
        part == null
            ? null
            : (size) => part(size).whole.intersect(Offset.zero & size),
        corner: corner,
        shape: widget is FoldCover ? widget.shape : null,
        underBar: box.bottom > bar,
      )..follow(root),
    );
  }

  home.visitChildElements(visit);
  return (covers: found, waiting: waiting);
}

/// Where the mark goes, and what it turns into there.
class OpeningLanding {
  OpeningLanding._(this.place, this.color, this._measure);

  final OpeningPlace place;

  /// The mark's colour in the head of Home.
  final Color? color;
  final Rect? Function(RenderBox root) _measure;

  /// The mark's own box, or that of the picture it is on or turns into.
  Rect rect = Rect.zero;

  double get height => place == OpeningPlace.icon
      ? rect.shortestSide * AppIconMark.markHeight
      : rect.height;

  /// Reads where it is now. False before the page is laid out.
  bool follow(RenderBox root) {
    rect = _measure(root) ?? rect;
    return !rect.isEmpty;
  }
}

/// Where the app's mark stands on the first page: in the head of a phone's
/// Home, else on the icon in a computer's rail, else at the chosen tab.
OpeningLanding? openingLanding(RenderBox root) {
  RenderMarkTitle? title;
  void visit(Element element) {
    if (title != null) return;
    if (element.widget is! MarkTitle) return element.visitChildren(visit);
    final found = element.renderObject;
    if (found is RenderMarkTitle &&
        found.hasSize &&
        found.restingMark != null) {
      title = found;
    }
  }

  OpeningSpot.of(OpeningPlace.home)?.context.visitChildElements(visit);
  if (title case final title?) {
    final landing = OpeningLanding._(
      OpeningPlace.home,
      title.restingMark!.color,
      (root) => switch (title.attached ? title.restingMark : null) {
        final mark? => _rectIn(root, title, mark.rect),
        null => null,
      },
    );
    if (landing.follow(root)) return landing;
  }
  for (final place in [OpeningPlace.icon, OpeningPlace.tab]) {
    final box = OpeningSpot.of(place)?.context.findRenderObject();
    if (box is! RenderBox) continue;
    final landing = OpeningLanding._(place, null, (root) => _rectIn(root, box));
    if (landing.follow(root)) return landing;
  }
  return null;
}
