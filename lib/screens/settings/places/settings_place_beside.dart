part of 'settings_place_page.dart';

/// A place on a computer or a tablet on its side: its picture and a small
/// button for every place at the start, the options of every part in one list
/// beside.
class _PlaceBeside extends StatelessWidget {
  const _PlaceBeside({
    required this.page,
    required this.places,
    required this.parts,
    required this.facts,
  });

  final _SettingsPlacePageState page;
  final List<SettingsPlace> places;
  final List<SettingsPart> parts;
  final Map<SettingsPlace, String> facts;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final padding = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final side = PlaceSide(
          size,
          padding,
          places: places,
          tabs: parts.length > 1,
        );
        final mirrored = Directionality.of(context) == TextDirection.rtl;
        return Stack(
          fit: StackFit.expand,
          children: [
            PositionedDirectional(
              start: side.listLeft,
              end: 0,
              top: 0,
              bottom: 0,
              child: page._makingRoom(
                page._rowFade.fade(
                  child: Listener(
                    onPointerDown: (event) {
                      if (event.localPosition.dy > side.listTop) {
                        page._touched(event.localPosition.dy - side.listTop);
                      }
                    },
                    child: _BesideList(
                      page: page,
                      parts: parts,
                      top: side.listTop,
                      width: side.listWidth,
                    ),
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              start: side.listLeft,
              end: 0,
              top: 0,
              height: side.listTop + 14,
              child: IgnorePointer(
                child: FadeTransition(
                  opacity: page._opening.drive(_rowsRamp),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0, 1 - 22 / (side.listTop + 14), 1],
                        colors: [
                          scheme.surface,
                          scheme.surface,
                          scheme.surface.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Rows that scrolled out of sight up there take no taps.
            PositionedDirectional(
              start: side.listLeft,
              end: 0,
              top: 0,
              height: side.listTop - 8,
              child: const AbsorbPointer(),
            ),
            if (page._asidePage() case final aside?)
              PositionedDirectional(
                start: side.listLeft,
                width: side.listWidth,
                top: side.tabsTop - 4,
                bottom: 0,
                child: aside,
              ),
            if (side.tabs)
              PositionedDirectional(
                start: side.listLeft,
                width: side.listWidth,
                top: side.tabsTop,
                child: page._rowFade.fade(
                  child: PlaceTabs(
                    parts: parts,
                    selected: page._part,
                    onSelected: (part) {
                      HapticFeedback.selectionClick();
                      page._leadTo(part);
                    },
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                ),
              ),
            PositionedDirectional(
              start: side.picture.left - 4,
              top: side.barTop,
              height: kToolbarHeight,
              child: page._barFade.fade(
                child: const Center(child: _PlainBack()),
              ),
            ),
            PositionedDirectional(
              // Clear of the window's own buttons.
              end: isDesktopPlatform
                  ? math.max(
                      24,
                      DesktopWindowButtonRoom.trailingOf(context) + 12,
                    )
                  : 16,
              top: side.barTop,
              height: kToolbarHeight,
              child: page._barFade.fade(
                child: Center(
                  child: KeyedSubtree(
                    key: page._searchFrom,
                    child: isDesktopPlatform
                        ? SettingsSearchField(onPressed: page._search)
                        : SettingsSearchButton(onPressed: page._search),
                  ),
                ),
              ),
            ),
            if (side.names)
              PositionedDirectional(
                start: side.picture.left + 4,
                width: side.picture.width - 8,
                top: side.picture.bottom + 14,
                child: FadeTransition(
                  opacity: page._opening.drive(_nameRamp),
                  child: _BesideName(
                    key: ValueKey(page._place),
                    title: page._place.title(l10n),
                    fact: facts[page._place]!,
                    still: page._still,
                  ),
                ),
              ),
            page._switchFade.controls(
              child: _BesideTiles(
                page: page,
                side: side,
                width: size.width,
                facts: facts,
              ),
            ),
            if (isDesktopPlatform)
              _LiveDevices(
                page: page,
                at: placedAt(side.picture, size.width, mirrored: mirrored),
                from: placedAt(
                  side.slot(SettingsPlace.devices),
                  size.width,
                  mirrored: mirrored,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Every part of the place under each other, each under its own name.
class _BesideList extends StatelessWidget {
  const _BesideList({
    required this.page,
    required this.parts,
    required this.top,
    required this.width,
  });

  final _SettingsPlacePageState page;
  final List<SettingsPart> parts;
  final double top;
  final double width;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => page._marked(
      CustomScrollView(
        key: ValueKey(page._list),
        controller: page._scroll,
        slivers: [
          SliverToBoxAdapter(child: SizedBox(height: top)),
          SliverPadding(
            padding: EdgeInsetsDirectional.only(
              end: math.max(0, constraints.maxWidth - width),
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                for (final (index, part) in parts.indexed) ...[
                  SliverToBoxAdapter(
                    key: page._headings.putIfAbsent(part, GlobalKey.new),
                    child: index == 0
                        ? const SizedBox.shrink()
                        : SettingsPartScope(
                            entrance: page._entrance,
                            child: Builder(
                              builder: (context) => SettingsRowEntrance.of(
                                context,
                                _PartName(part.title(context.l10n)),
                              ),
                            ),
                          ),
                  ),
                  KeyedSubtree(
                    key: ValueKey(part),
                    child: page._partSliver(part),
                  ),
                ],
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 40),
          ),
        ],
      ),
    ),
  );
}

class _PartName extends StatelessWidget {
  const _PartName(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 26, 22, 6),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

/// The name of the open place and how it is set, under its picture.
class _BesideName extends StatelessWidget {
  const _BesideName({
    super.key,
    required this.title,
    required this.fact,
    required this.still,
  });

  final String title;
  final String fact;
  final bool still;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: still ? 1 : 0, end: 1),
      duration: MotionPace.duration(const Duration(milliseconds: 320)),
      curve: Curves.easeOutCubic,
      builder: (context, shown, child) => Opacity(
        opacity: shown,
        child: Transform.translate(
          offset: Offset(0, (1 - shown) * 12),
          child: child,
        ),
      ),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontSize: 30,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              fact,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// [rect], measured from the start of a page of [width], on the screen.
Rect placedAt(Rect rect, double width, {required bool mirrored}) => mirrored
    ? Rect.fromLTWH(width - rect.right, rect.top, rect.width, rect.height)
    : rect;

/// The tiles on their way between the first page, the picture and the small
/// buttons.
class _BesideTiles extends StatelessWidget {
  const _BesideTiles({
    required this.page,
    required this.side,
    required this.width,
    required this.facts,
  });

  final _SettingsPlacePageState page;
  final PlaceSide side;
  final double width;
  final Map<SettingsPlace, String> facts;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final mirrored = Directionality.of(context) == TextDirection.rtl;
    final labelRoom = placeLabelRoom(context);
    final motion = page.ref.read(placeMotionProvider);
    final shown = page._switchFade.opacity;
    final both = Listenable.merge([page._opening, page._switching]);
    // Every tile moves when the page opens. Only the old and new pictures
    // move on a switch, including any still on their way from an earlier tap.
    bool moves(SettingsPlace place) =>
        place == page._place || (page._shareFrom[place] ?? 0) != 0;
    Rect placed(Rect rect) => placedAt(rect, width, mirrored: mirrored);
    // The place that is open stands over the ones that give way.
    final order = [
      for (final place in side.places)
        if (place != page._place) place,
      page._place,
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final place in order)
          if (side.switches)
            Positioned.fromRect(
              key: ValueKey(place),
              rect: placed(side.slot(place)),
              child: AnimatedBuilder(
                animation: moves(place)
                    ? page._switching
                    : kAlwaysCompleteAnimation,
                builder: (_, _) => _PlaceSwitch(
                  place: place,
                  label: place.title(l10n),
                  selected: place == page._place,
                  shown: shown,
                  fill: page._shareOf(place).clamp(0.0, 1.0),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    page._openPlace(place);
                  },
                ),
              ),
            ),
        for (final place in order)
          AnimatedBuilder(
            key: ValueKey((place, 'picture')),
            animation: moves(place) ? both : page._opening,
            builder: (_, _) {
              final open = page._opening.value;
              final share = page._shareOf(place);
              if (share <= .001 && !side.switches && open >= 1) {
                return const SizedBox.shrink();
              }
              // The tile is already in screen coordinates. Only the
              // destination in the side rail needs mirroring for RTL.
              final there = placed(
                Rect.lerp(side.slot(place), side.picture, share)!,
              );
              final tile = open == 1 ? null : page._route.tileRect(place);
              return Positioned.fromRect(
                rect: open == 1
                    ? there
                    : Rect.lerp(tile ?? there.translate(0, 40), there, open)!,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: tile == null ? 1 : page._route.tileOpacity(place),
                    child: ExcludeSemantics(
                      child: PlaceTileBox(
                        motion: motion,
                        place: place,
                        part: place == page._place
                            ? page._part
                            : place.parts.first,
                        pose: PlaceTilePose(
                          open: open * share,
                          small: open * (1 - share),
                          labelRoom: labelRoom,
                          tileSize: tile == null
                              ? null
                              : page._route.tiles?.sizeOf(place),
                          headSize: side.picture.size,
                        ),
                        title: place.title(l10n),
                        fact: facts[place]!,
                        broad: page._isBroad(place),
                        wide: true,
                        change: place == page._place ? page._change : null,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

/// One of the small buttons under the picture, which the place leaves behind
/// while it is open.
class _PlaceSwitch extends StatelessWidget {
  const _PlaceSwitch({
    required this.place,
    required this.label,
    required this.selected,
    required this.shown,
    required this.fill,
    required this.onTap,
  });

  final SettingsPlace place;
  final String label;
  final bool selected;
  final Animation<double> shown;
  final double fill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: FadeTransition(
          opacity: shown,
          child: Material(
            color: scheme.secondaryContainer.withValues(alpha: fill),
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: selected ? null : onTap,
              child: Center(
                child: Opacity(
                  opacity: fill,
                  child: AppIcon(
                    place.icon,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The back button at its own size, for a bar without a title.
class _PlainBack extends StatelessWidget {
  const _PlainBack();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: BarBackButton.slotWidth(context),
    child: const BarBackButton(),
  );
}
