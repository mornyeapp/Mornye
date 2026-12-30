part of 'settings_place_page.dart';

/// A place on a phone or an upright tablet: its picture on top, one part
/// under it at a time.
class _PlaceUpright extends StatelessWidget {
  const _PlaceUpright({
    required this.page,
    required this.parts,
    required this.facts,
  });

  final _SettingsPlacePageState page;
  final List<SettingsPart> parts;
  final Map<SettingsPlace, String> facts;

  @override
  Widget build(BuildContext context) {
    final phone = materialPhoneLayout(context);
    final head = PlaceHead(
      top: MediaQuery.paddingOf(context).top,
      phone: phone,
      tabs: parts.length > 1,
      scrolls: isDesktopPlatform && page._place == SettingsPlace.devices,
    );
    final margin = placeMargin(phone: phone);
    final options = NotificationListener<ScrollEndNotification>(
      onNotification: (end) {
        if (end.depth == 0) {
          page._pull.release(end.dragDetails?.primaryVelocity ?? 0);
        }
        return false;
      },
      child: CustomScrollView(
        controller: page._scroll,
        dragStartBehavior: DragStartBehavior.down,
        physics: page._pull.physics,
        slivers: [
          SliverPersistentHeader(
            pinned: true,
            delegate: _UprightHead(
              page: page,
              head: head,
              parts: parts,
              facts: facts,
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: margin - 16),
            sliver: page._rowFade.controls(
              sliver: true,
              current: page._listed == page._part,
              child: SliverFadeTransition(
                opacity: page._rowFade.opacity,
                sliver: SliverFadeTransition(
                  opacity: page._shown,
                  sliver: ValueListenableBuilder(
                    valueListenable: page._rowsReady,
                    builder: (_, ready, child) =>
                        ready ? child! : const SliverToBoxAdapter(),
                    child: KeyedSubtree(
                      key: ValueKey((page._place, page._list)),
                      child: page._marked(page._partSliver(page._listed)),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 40),
          ),
        ],
      ),
    );
    if (!isDesktopPlatform) return _AboveKeyboard(child: options);
    final asideTop = head.top + (PlaceHead.bar - kToolbarHeight) / 2 + 4;
    return Stack(
      fit: StackFit.expand,
      children: [
        page._makingRoom(options),
        if (page._asidePage(above: asideTop) case final aside?)
          Positioned.fill(
            top: asideTop,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: margin - 16),
              child: aside,
            ),
          ),
      ],
    );
  }
}

/// The bar, the picture and the parts, over the options that leave under
/// them.
class _UprightHead extends SliverPersistentHeaderDelegate {
  _UprightHead({
    required this.page,
    required this.head,
    required this.parts,
    required this.facts,
  }) : part = page._part,
       list = page._list,
       change = page._change;

  final _SettingsPlacePageState page;
  final PlaceHead head;
  final List<SettingsPart> parts;
  final Map<SettingsPlace, String> facts;
  final SettingsPart part;
  final int list;
  final PartChange? change;

  @override
  double get maxExtent => head.max;
  @override
  double get minExtent => head.min;

  @override
  bool shouldRebuild(_UprightHead old) => true;

  @override
  Widget build(BuildContext context, double shrunk, bool overlaps) {
    final place = page._place;
    final l10n = context.l10n;
    final route = page._route;
    final width = MediaQuery.widthOf(context);
    final room = head.picture(width, shrunk);
    final margin = room.left;
    final labelRoom = placeLabelRoom(context);
    final motion = page.ref.read(placeMotionProvider);
    final title = place.title(l10n);
    final bar = Positioned(
      key: const ValueKey('settings-place-bar'),
      left: 0,
      right: 0,
      top: head.top + (PlaceHead.bar - kToolbarHeight) / 2,
      height: kToolbarHeight,
      child: _UprightBar(page: page, title: title),
    );
    final stack = Stack(
      clipBehavior: Clip.none,
      children: [
        // The options pass under the head, which frosts them.
        Positioned.fill(
          child: AbsorbPointer(
            child: TopBarFrost(
              presence: page._rowFade.opacity,
              toFoot: head.tabs,
            ),
          ),
        ),
        if (head.tabs)
          Positioned(
            left: 0,
            right: 0,
            top: room.bottom + 10,
            child: page._rowFade.fade(
              child: RepaintingTranslation(
                distance: page._opening.drive(
                  _TabTravel(
                    route,
                    place,
                    room.bottom,
                    head.travel + PlaceTabs.height,
                  ),
                ),
                child: PlaceTabs(
                  parts: parts,
                  selected: page._part,
                  onSelected: (part) {
                    HapticFeedback.selectionClick();
                    unawaited(page._openPart(part));
                  },
                  padding: EdgeInsets.symmetric(horizontal: margin),
                ),
              ),
            ),
          ),
        if (!head.scrolls) bar,
        AnimatedBuilder(
          animation: page._opening,
          builder: (context, child) {
            final open = page._opening.value;
            final tile = open == 1 ? null : route.tileRect(place);
            // Opened from elsewhere, the picture comes up where it stays.
            final rect = open == 1
                ? room
                : Rect.lerp(tile ?? room.translate(0, 48), room, open)!;
            return Positioned.fromRect(
              rect: rect,
              child: Opacity(
                opacity: tile == null
                    ? open.clamp(0.0, 1.0)
                    : route.tileOpacity(place),
                child: PlaceTileBox(
                  motion: motion,
                  place: place,
                  part: page._part,
                  pose: PlaceTilePose(
                    open: open,
                    labelRoom: labelRoom,
                    tileSize: tile == null ? null : route.tiles?.sizeOf(place),
                    headSize: room.size,
                  ),
                  title: title,
                  fact: facts[place]!,
                  broad: page._isBroad(place),
                  change: change,
                  drag: page._drag,
                ),
              ),
            );
          },
        ),
        if (head.scrolls) ...[
          _LiveDevices(page: page, at: room),
          if (shrunk > 0 && shrunk < head.travel) _overPicture(shrunk),
          bar,
        ] else
          Positioned.fromRect(
            rect: room,
            child: _PictureSwipe(page: page, parts: parts),
          ),
      ],
    );
    // Tight constraints keep the growing tile's layout in this box. Past it,
    // the sliver would build the whole head again on every frame.
    return SizedBox.expand(child: stack);
  }

  /// The bar's own frost, for a picture that scrolls away under it.
  Widget _overPicture(double shrunk) => Positioned(
    left: 0,
    right: 0,
    top: 0,
    height: head.pictureTop,
    // Nothing of the picture takes a click through the bar.
    child: AbsorbPointer(
      child: TopBarFrost(
        presence: page._rowFade.opacity,
        amount: math.min(1, shrunk / TopBarFrost.ramp),
      ),
    ),
  );
}

/// Keep the tabs with the moving picture, within reach of the list. The
/// source tile can still be settling or scrolling back into view.
class _TabTravel extends Animatable<double> {
  const _TabTravel(this.route, this.place, this.bottom, this.limit);

  final SettingsPlaceRoute route;
  final SettingsPlace place;
  final double bottom;
  final double limit;

  @override
  double transform(double open) {
    if (open == 1 || open <= _rowsRamp.from) return 0;
    final start = route.tileRect(place)?.bottom ?? bottom + 48;
    return (start - bottom).clamp(0.0, limit) * (1 - open);
  }
}

/// Back, the place's name and the search, over the picture.
class _UprightBar extends StatelessWidget {
  const _UprightBar({required this.page, required this.title});

  final _SettingsPlacePageState page;
  final String title;

  @override
  Widget build(BuildContext context) => page._barFade.fade(
    child: Row(
      children: [
        SizedBox(
          width: BarBackButton.slotWidth(context),
          child: const Center(child: BarBackButton()),
        ),
        Expanded(
          child: Semantics(
            header: true,
            // A long name with large text shrinks: cut, it says nothing.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                title,
                maxLines: 1,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
        SettingsSearchButton(key: page._searchFrom, onPressed: page._search),
        SizedBox(
          width:
              detailHeaderEdgeInset(context) +
              DesktopWindowButtonRoom.trailingOf(context),
        ),
      ],
    ),
  );
}

/// A swipe over the picture leads to the part beside it.
class _PictureSwipe extends StatelessWidget {
  const _PictureSwipe({required this.page, required this.parts});

  final _SettingsPlacePageState page;
  final List<SettingsPart> parts;

  @override
  Widget build(BuildContext context) {
    final forward = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    SettingsPart? beside(double moved) => parts.elementAtOrNull(
      switch (parts.indexOf(page._part) - (moved * forward).sign.toInt()) {
        final index when index < 0 => parts.length,
        final index => index,
      },
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragDown: (_) {
        if (!page._dragBack.isAnimating) return;
        // Hold the visible offset while the gesture is being decided. A
        // tap or a vertical scroll releases it through the cancel callback.
        page._dragBack.stop();
        page._swipe = 0;
      },
      onHorizontalDragStart: (_) {
        page._swipe = 0;
        page._dragBack.stop();
      },
      onHorizontalDragUpdate: (details) {
        final before = page._swipe;
        if (before == null) return;
        final moved = page._swipe = before + details.primaryDelta!;
        // Catch a returning picture where it stopped. Only this finger's
        // travel counts toward changing parts, including at either edge.
        page._drag.value =
            page._dragBack.value + moved * (beside(moved) == null ? .3 : .8);
      },
      onHorizontalDragEnd: (details) {
        final moved = page._swipe;
        if (moved == null) return;
        page._swipe = null;
        final fast = details.primaryVelocity!;
        final part = moved.abs() > 60 || fast.abs() > 500
            ? beside(moved)
            : null;
        if (part == null || part == page._part) {
          page._settleDrag(page._drag.value);
          return;
        }
        HapticFeedback.selectionClick();
        unawaited(page._openPart(part, swipe: page._drag.value));
      },
      onHorizontalDragCancel: page._cancelSwipe,
    );
  }
}
