import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/artist_concert.dart';
import 'package:mornye/screens/playlist_screen.dart';
import 'package:mornye/services/concert_calendar_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/status_icons.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/cover_stand_in.dart';
import 'package:mornye/widgets/desktop/artist_album_sections.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/desktop/detail_header.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/mornye_squircle_border.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show MediaRowColumns, mediaRowColumns;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/top_bar_frost.dart';
import 'package:mornye/widgets/track_card.dart';

class ConcertDetailScreen extends StatefulWidget {
  const ConcertDetailScreen({
    super.key,
    required this.artistName,
    required this.concert,
    this.coverUrl,
    this.providerId,
  });

  final String artistName;
  final ArtistConcert concert;
  final String? coverUrl;
  final String? providerId;

  @override
  State<ConcertDetailScreen> createState() => _ConcertDetailScreenState();
}

class _ConcertDetailScreenState extends State<ConcertDetailScreen> {
  ConcertDetail _detail = const ConcertDetail();
  bool _loading = false;
  bool _failed = false;
  bool _calendarOpen = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final provider = widget.providerId;
    final id = widget.concert.detailId;
    if (provider == null || provider.isEmpty || id == null) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final result = await PlatformBridge.getProviderMetadata(
        provider,
        'concert',
        id,
      );
      final json = result['concert'];
      if (json is! Map<String, dynamic>) {
        throw const FormatException('Missing concert');
      }
      final detail = ConcertDetail.fromJson(json);
      if (mounted) setState(() => _detail = detail);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    ShellNavigationService.clearChromeBrightness(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final source = _detail.coverUrl ?? widget.coverUrl;
    if (context.isMornye && isDesktopPlatform) {
      final theme = Theme.of(context);
      final route = ModalRoute.of(context);
      if (route != null) {
        ShellNavigationService.setChromeBrightness(
          owner: this,
          route: route,
          brightness: theme.brightness,
          surface: theme.colorScheme.surface,
        );
      }
      return _desktopPage(context, source);
    }
    if (!context.isMornye) {
      // Material keeps the page on the app scheme; only the header takes the
      // cover-derived palette.
      return _materialPage(context, source);
    }
    final base = MornyeTheme.fromContext(context, brightness: Brightness.dark);
    return Theme(
      data: base,
      child: CoverSourceColorBuilder(
        imageSource: source,
        builder: (context, sourceColor) {
          final color = HSLColor.fromColor(sourceColor ?? Colors.grey);
          final top = color
              .withSaturation((color.saturation * 1.2).clamp(0, 0.65))
              .withLightness(0.27)
              .toColor();
          final bottom = color
              .withSaturation((color.saturation * 0.6).clamp(0, 0.4))
              .withLightness(0.36)
              .toColor();
          final route = ModalRoute.of(context);
          if (route != null) {
            ShellNavigationService.setChromeBrightness(
              owner: this,
              route: route,
              brightness: Brightness.dark,
              surface: bottom,
            );
          }
          final scheme = base.colorScheme.copyWith(
            surface: top,
            onSurface: Colors.white,
            onSurfaceVariant: Colors.white70,
            primary: Colors.white,
            onPrimary: top,
          );
          return Theme(
            data: base.copyWith(
              colorScheme: scheme,
              scaffoldBackgroundColor: top,
            ),
            child: Builder(
              builder: (context) => _page(context, source, top, bottom),
            ),
          );
        },
      ),
    );
  }

  /// The artist's picture. The one the page was opened from stands in for it,
  /// also when the details bring another.
  Widget _photo(
    String source, {
    required Color fill,
    required Widget Function() failed,
    Alignment alignment = Alignment.center,
  }) => CachedCoverImage(
    imageUrl: source,
    fit: BoxFit.cover,
    alignment: alignment,
    placeholder: (_, _) => CoverStandIn(
      [source, widget.coverUrl],
      alignment: alignment,
      orElse: ColoredBox(color: fill, child: const SizedBox.expand()),
    ),
    errorWidget: (_, _, _) => failed(),
  );

  /// What only the details know: it dissolves over [waiting] and makes its
  /// own room, or closes the room where there is nothing.
  Widget _late(
    BuildContext context, {
    Widget? waiting,
    required List<Widget> children,
    CrossAxisAlignment align = CrossAxisAlignment.stretch,
  }) {
    final size = AppMotion.surface(context);
    final fade = AppMotion.effects(context, _fade);
    return AnimatedSize(
      duration: size.duration,
      curve: size.curve,
      alignment: AlignmentDirectional.topStart,
      child: AnimatedSwitcher(
        duration: fade.duration,
        switchInCurve: fade.curve,
        layoutBuilder: _overOld,
        child: Column(
          key: ValueKey(_loading),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: align,
          children: [
            const SizedBox(width: double.infinity),
            if (_loading) ?waiting else ...children,
          ],
        ),
      ),
    );
  }

  /// A button only the details can fill. Its room is there meanwhile.
  Widget? _lateButton(
    BuildContext context, {
    bool may = true,
    required VoidCallback? onTap,
    required Widget Function(VoidCallback? onTap) build,
  }) {
    final off = onTap == null;
    if (off && !(may && _loading)) return null;
    return ExcludeSemantics(
      excluding: off,
      child: AnimatedOpacity(
        opacity: off ? 0 : 1,
        duration: AppMotion.effects(context, _fade).duration,
        child: build(onTap),
      ),
    );
  }

  VoidCallback? get _openMap => switch (_detail.mapUrl) {
    final url? => () => _openLink(url),
    null => null,
  };

  static const _fade = AppMotionSpec(
    Duration(milliseconds: 200),
    Curves.easeOut,
  );

  /// The new part alone gives the size.
  static Widget _overOld(Widget? current, List<Widget> old) => Stack(
    children: [
      for (final child in old)
        PositionedDirectional(top: 0, start: 0, end: 0, child: child),
      ?current,
    ],
  );

  Widget _page(BuildContext context, String? source, Color top, Color bottom) {
    final locale = Localizations.localeOf(context).toString();
    final date = widget.concert.date;
    final artist = _detail.artistName ?? widget.artistName;
    final hasSetList = _detail.setListId != null && widget.providerId != null;
    final photoSize = (MediaQuery.sizeOf(context).width * 0.5).clamp(
      144.0,
      220.0,
    );
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [top, bottom],
          ),
        ),
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              // The page passes under the bar, which frosts it.
              backgroundColor: pagesPassUnderBars ? Colors.transparent : top,
              surfaceTintColor: Colors.transparent,
              scrolledUnderElevation: 0,
              systemOverlayStyle: statusIconsOver(top),
              flexibleSpace: pagesPassUnderBars
                  ? TopBarFrost(color: top)
                  : null,
              leadingWidth: 64,
              leading: Padding(
                padding: const EdgeInsetsDirectional.only(start: 12),
                child: HeaderCircleButton(
                  icon: Icons.arrow_back,
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              actions: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: Builder(
                    builder: (context) => HeaderCircleButton(
                      icon: CupertinoIcons.share,
                      tooltip: context.l10n.trackMetadataShare,
                      onPressed: () => _share(context),
                    ),
                  ),
                ),
              ],
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
              sliver: SliverToBoxAdapter(
                child: Column(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        AppShapeClip(
                          kind: AppShapes.artist,
                          child: SizedBox.square(
                            dimension: photoSize,
                            child: source == null
                                ? const AppIcon.adaptive(Icons.person, size: 96)
                                : _photo(
                                    source,
                                    fill: Colors.white10,
                                    failed: () => const AppIcon.adaptive(
                                      Icons.person,
                                      size: 96,
                                    ),
                                  ),
                          ),
                        ),
                        PositionedDirectional(
                          end: -4,
                          bottom: -4,
                          child: Container(
                            width: 64,
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.surfaceContainer,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  DateFormat.MMM(locale).format(date),
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: CupertinoColors.systemRed.darkColor,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  DateFormat.d(locale).format(date),
                                  style: const TextStyle(
                                    fontSize: 40,
                                    height: 1.05,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),
                    Text(
                      artist,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 24),
                    _late(
                      context,
                      waiting: const ShimmerLoading(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: 20),
                          child: Row(
                            spacing: 16,
                            children: [
                              Expanded(
                                child: SkeletonBox(
                                  width: double.infinity,
                                  height: 48,
                                  borderRadius: 28,
                                ),
                              ),
                              Expanded(
                                child: SkeletonBox(
                                  width: double.infinity,
                                  height: 48,
                                  borderRadius: 28,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      children: [
                        if (_detail.ticketUrl != null || hasSetList) ...[
                          _sideBySide(
                            context,
                            [
                              if (_detail.ticketUrl != null)
                                (
                                  context.l10n.concertGetTickets,
                                  _action(
                                    context,
                                    CupertinoIcons.tickets_fill,
                                    context.l10n.concertGetTickets,
                                    () => _openLink(_detail.ticketUrl!),
                                  ),
                                ),
                              if (hasSetList)
                                (
                                  context.l10n.concertSetListButton,
                                  _action(
                                    context,
                                    CupertinoIcons.play_fill,
                                    context.l10n.concertSetListButton,
                                    _openSetList,
                                  ),
                                ),
                            ],
                            gap: 16,
                            labelStyle: _actionLabel,
                            chrome: _actionChrome,
                          ),
                          const SizedBox(height: 20),
                        ],
                      ],
                    ),
                    Container(
                      decoration: _glassDecoration,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 8,
                      ),
                      child: Column(
                        children: [
                          _infoRow(
                            '${DateFormat.yMMMMd(locale).format(date)} · ${DateFormat.EEEE(locale).format(date)}',
                            widget.concert.hasTime
                                ? DateFormat.Hm(locale).format(date)
                                : '',
                            CupertinoIcons.calendar_badge_plus,
                            _hasCalendar ? _addToCalendar : null,
                            context.l10n.concertAddToCalendar,
                          ),
                          const Divider(color: Colors.white24, height: 1),
                          _infoRow(
                            _place.$1,
                            _place.$2,
                            CupertinoIcons.map_pin_ellipse,
                            _openMap,
                            context.l10n.concertOpenMaps,
                          ),
                        ],
                      ),
                    ),
                    _late(
                      context,
                      align: CrossAxisAlignment.center,
                      children: [
                        if (_detail.attribution != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              _detail.attribution!,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        if (_failed)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: Column(
                              children: [
                                Text(
                                  context.l10n.concertDetailsUnavailable,
                                  textAlign: TextAlign.center,
                                ),
                                ExpressiveButton(
                                  text: true,
                                  onPressed: _load,
                                  child: Text(context.l10n.dialogRetry),
                                ),
                              ],
                            ),
                          ),
                        if (hasSetList) ...[
                          const SizedBox(height: 32),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              context.l10n.concertSetList,
                              style: const TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          InkWell(
                            onTap: _openSetList,
                            borderRadius: BorderRadius.circular(28),
                            child: Container(
                              decoration: _glassDecoration,
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: SizedBox.square(
                                      dimension: 88,
                                      child: LocalOrNetworkCoverImage(
                                        url: _detail.setListCover ?? '',
                                        placeholder: (_) =>
                                            const AppIcon.adaptive(
                                              Icons.queue_music,
                                            ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      _detail.setListName ??
                                          context.l10n.concertSetList,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(CupertinoIcons.forward, size: 18),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  /// A Mornye computer sets the concert as an artist page: the photo beside
  /// the name, place and date, its actions under them, then the set list.
  Widget _desktopPage(BuildContext context, String? source) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final date = widget.concert.date;
    final artist = _detail.artistName ?? widget.artistName;
    final (venue, address) = _place;
    final hasTicket = _detail.ticketUrl != null;
    final hasSetList = _detail.setListId != null && widget.providerId != null;
    final hasMap = _detail.mapUrl != null;
    final inset = wideListInset(context) + TrackTableLayout.albumListInset;
    final small = desktopArtistSmallStyle(theme);
    final body = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      height: 16 / 13,
      color: scheme.onSurface,
    );
    // Opaque, so the artwork's shadow stays under it.
    Widget placeholder(double size) => ColoredBox(
      color: Color.alphaBlend(
        scheme.onSurface.withValues(alpha: 0.06),
        scheme.surface,
      ),
      child: AppIcon.adaptive(
        Icons.person,
        size: size * 0.4,
        color: scheme.onSurfaceVariant,
      ),
    );
    final Widget? buttons = _loading
        ? const ShimmerLoading(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                SkeletonBox(width: 130, height: 36, borderRadius: 18),
                SkeletonBox(width: 36, height: 36, borderRadius: 18),
              ],
            ),
          )
        : hasTicket || hasSetList || _hasCalendar || hasMap
        ? Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              if (hasTicket)
                HeaderFilledButton(
                  icon: CupertinoIcons.tickets_fill,
                  label: l10n.concertGetTickets,
                  onPressed: () => _openLink(_detail.ticketUrl!),
                ),
              if (hasSetList)
                HeaderFilledButton(
                  tonal: true,
                  icon: CupertinoIcons.music_note_list,
                  label: l10n.concertSetListButton,
                  onPressed: _openSetList,
                ),
              if (_hasCalendar)
                HeaderCircleButton(
                  tonal: true,
                  icon: CupertinoIcons.calendar_badge_plus,
                  tooltip: l10n.concertAddToCalendar,
                  onPressed: _addToCalendar,
                ),
              if (hasMap)
                HeaderCircleButton(
                  tonal: true,
                  icon: CupertinoIcons.map_pin_ellipse,
                  tooltip: l10n.concertOpenMaps,
                  onPressed: () => _openLink(_detail.mapUrl!),
                ),
            ],
          )
        : null;
    final actions = buttons == null
        ? null
        : _late(
            context,
            align: CrossAxisAlignment.start,
            waiting: buttons,
            children: [buttons],
          );
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          ...desktopDetailHeaderSlivers(
            context,
            title: artist,
            circularArtwork: true,
            artwork: (context, size) => source == null
                ? placeholder(size)
                : _photo(
                    source,
                    alignment: Alignment.topCenter,
                    fill: scheme.surfaceContainerHighest,
                    failed: () => placeholder(size),
                  ),
            subtitle: Text(
              venue,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: desktopDetailSubtitleStyle(
                context,
              ).copyWith(color: scheme.onSurfaceVariant),
            ),
            meta: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                HeaderMetaRow(
                  items: [
                    HeaderMetaItem(
                      '${DateFormat.EEEE(locale).format(date)}, '
                      '${DateFormat.yMMMMd(locale).format(date)}',
                    ),
                    if (widget.concert.hasTime)
                      HeaderMetaItem(DateFormat.Hm(locale).format(date)),
                  ],
                ),
                if (address.isNotEmpty) HeaderMetaItem(address),
              ],
            ),
            actions: actions,
            appBarActions: [
              Builder(
                builder: (context) => HeaderCircleButton(
                  icon: CupertinoIcons.share,
                  tooltip: l10n.trackMetadataShare,
                  onPressed: () => _share(context),
                ),
              ),
            ],
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            sliver: SliverToBoxAdapter(
              child: _late(
                context,
                align: CrossAxisAlignment.start,
                children: [
                  if (_detail.attribution != null)
                    Text(_detail.attribution!, style: small),
                  if (_failed) ...[
                    Text(
                      l10n.concertDetailsUnavailable,
                      style: body?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
                    HeaderFilledButton(
                      tonal: true,
                      icon: CupertinoIcons.arrow_clockwise,
                      label: l10n.dialogRetry,
                      onPressed: _load,
                    ),
                  ],
                  if (hasSetList) ...[
                    const SizedBox(height: 28),
                    Semantics(
                      header: true,
                      child: Text(
                        l10n.concertSetList,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    ShelfTileInk(
                      onTap: _openSetList,
                      borderRadius: BorderRadius.zero,
                      child: Container(
                        height: 48,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: albumCompactSeparatorSide(scheme),
                          ),
                        ),
                        child: Row(
                          children: [
                            ClipPath(
                              clipper: const ShapeBorderClipper(
                                shape: MornyeSquircleBorder(4),
                              ),
                              child: SizedBox.square(
                                dimension: 34,
                                child: LocalOrNetworkCoverImage(
                                  url: _detail.setListCover ?? '',
                                  placeholder: (_) => ColoredBox(
                                    color: scheme.onSurface.withValues(
                                      alpha: 0.06,
                                    ),
                                    child: AppIcon.adaptive(
                                      Icons.queue_music,
                                      size: 16,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _detail.setListName ?? l10n.concertSetList,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: body,
                              ),
                            ),
                            Icon(
                              CupertinoIcons.chevron_forward,
                              size: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 6),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(
            child: SizedBox(height: desktopDetailBottomInset),
          ),
        ],
      ),
    );
  }

  Widget _materialPage(BuildContext context, String? source) {
    final scheme = Theme.of(context).colorScheme;
    final frosted = materialRefreshedLayout(context);
    final textTheme = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    final date = widget.concert.date;
    final artist = _detail.artistName ?? widget.artistName;
    final (venue, address) = _place;
    final hasTicket = _detail.ticketUrl != null;
    final hasSetList = _detail.setListId != null && widget.providerId != null;
    final photoSize = (MediaQuery.sizeOf(context).width * 0.5).clamp(
      144.0,
      220.0,
    );
    final placeholder = AppIcon(
      Icons.person,
      size: 96,
      color: scheme.onSurfaceVariant,
    );
    return Scaffold(
      backgroundColor: scheme.surface,
      body: CustomScrollView(
        slivers: [
          DesktopTopRow(
            trailing: 4,
            child: SliverAppBar(
              pinned: true,
              // The page passes under the bar, which frosts it.
              backgroundColor: frosted ? Colors.transparent : scheme.surface,
              scrolledUnderElevation: frosted ? 0 : null,
              flexibleSpace: frosted
                  ? const FrostedBarSpace(child: SizedBox.expand())
                  : null,
              actions: [
                Builder(
                  builder: (context) => AppIconButton(
                    icon: const Icon(Icons.share_outlined),
                    tooltip: context.l10n.trackMetadataShare,
                    onPressed: () => _share(context),
                  ),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
          ..._materialColumns(
            context,
            header: CoverPaletteBuilder(
              imageSource: source,
              builder: (context, palette) => Theme(
                data: Theme.of(context).copyWith(colorScheme: palette),
                child: Builder(
                  builder: (context) {
                    final headerScheme = Theme.of(context).colorScheme;
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: Column(
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              AppShapeClip(
                                kind: AppShapes.artist,
                                child: SizedBox.square(
                                  dimension: photoSize,
                                  child: source == null
                                      ? ColoredBox(
                                          color:
                                              headerScheme.surfaceContainerHigh,
                                          child: placeholder,
                                        )
                                      : _photo(
                                          source,
                                          fill:
                                              headerScheme.surfaceContainerHigh,
                                          failed: () => placeholder,
                                        ),
                                ),
                              ),
                              PositionedDirectional(
                                end: -4,
                                bottom: -4,
                                child: Container(
                                  width: 64,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: headerScheme.primaryContainer,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        DateFormat.MMM(locale).format(date),
                                        style: textTheme.labelLarge?.copyWith(
                                          color:
                                              headerScheme.onPrimaryContainer,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        DateFormat.d(locale).format(date),
                                        style: textTheme.headlineMedium
                                            ?.copyWith(
                                              color: headerScheme
                                                  .onPrimaryContainer,
                                              height: 1.1,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),
                          Text(
                            artist,
                            textAlign: TextAlign.center,
                            style: textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: headerScheme.onSurface,
                            ),
                          ),
                          _late(
                            context,
                            waiting: const Padding(
                              padding: EdgeInsets.only(top: 24),
                              child: ShimmerLoading(
                                child: SkeletonBox(
                                  width: double.infinity,
                                  height: 48,
                                  borderRadius: 24,
                                ),
                              ),
                            ),
                            children: [
                              if (hasTicket || hasSetList) ...[
                                const SizedBox(height: 24),
                                // Tickets are the one filled action; the set list is tonal.
                                _sideBySide(context, [
                                  if (hasTicket)
                                    (
                                      context.l10n.concertGetTickets,
                                      ExpressiveButton(
                                        onPressed: () =>
                                            _openLink(_detail.ticketUrl!),
                                        icon: const Icon(
                                          Icons.confirmation_number_outlined,
                                        ),
                                        child: Text(
                                          context.l10n.concertGetTickets,
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    ),
                                  if (hasSetList)
                                    (
                                      context.l10n.concertSetListButton,
                                      ExpressiveButton(
                                        tonal: true,
                                        onPressed: _openSetList,
                                        icon: const Icon(Icons.queue_music),
                                        child: Text(
                                          context.l10n.concertSetListButton,
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    ),
                                ]),
                              ],
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            details: [
              SettingsGroup(
                connected: true,
                children: [
                  ListTile(
                    leading: const AppIcon(Icons.event_outlined),
                    title: Text(
                      '${DateFormat.yMMMMd(locale).format(date)} · '
                      '${DateFormat.EEEE(locale).format(date)}',
                    ),
                    subtitle: widget.concert.hasTime
                        ? Text(DateFormat.Hm(locale).format(date))
                        : null,
                    trailing: _lateButton(
                      context,
                      may: !isDesktopPlatform,
                      onTap: _hasCalendar ? _addToCalendar : null,
                      build: (onTap) => AppIconButton(
                        icon: const Icon(Icons.edit_calendar_outlined),
                        tooltip: context.l10n.concertAddToCalendar,
                        onPressed: onTap,
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const AppIcon(Icons.place_outlined),
                    title: Text(venue),
                    subtitle: address.isEmpty ? null : Text(address),
                    trailing: _lateButton(
                      context,
                      onTap: _openMap,
                      build: (onTap) => AppIconButton(
                        icon: const Icon(Icons.map_outlined),
                        tooltip: context.l10n.concertOpenMaps,
                        onPressed: onTap,
                      ),
                    ),
                  ),
                ],
              ),
              _late(
                context,
                children: [
                  if (_detail.attribution != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                      child: Text(
                        _detail.attribution!,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (_failed)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: ErrorCard(
                        error: context.l10n.concertDetailsUnavailable,
                        inline: true,
                        colorScheme: scheme,
                        onRetry: _load,
                      ),
                    ),
                  if (hasSetList) ...[
                    SettingsSectionHeader(title: context.l10n.concertSetList),
                    SettingsGroup(
                      connected: true,
                      children: [
                        ListTile(
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox.square(
                              dimension: 56,
                              child: LocalOrNetworkCoverImage(
                                url: _detail.setListCover ?? '',
                                placeholder: (_) => ColoredBox(
                                  color: scheme.secondaryContainer,
                                  child: AppIcon(
                                    Icons.queue_music,
                                    color: scheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          title: Text(
                            _detail.setListName ?? context.l10n.concertSetList,
                          ),
                          trailing: const RowChevron(size: 24),
                          onTap: _openSetList,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  /// The header's actions side by side, or one over the other when a label
  /// would be cut or wrapped at half the width.
  Widget _sideBySide(
    BuildContext context,
    List<(String, Widget)> actions, {
    double gap = 12,
    TextStyle Function(BuildContext context)? labelStyle,
    double chrome = 76,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final half = (constraints.maxWidth - gap) / 2;
      final style = labelStyle?.call(context);
      if (actions.length < 2 ||
          actions.every(
            (action) => _labelFits(
              context,
              action.$1,
              half,
              style: style,
              chrome: chrome,
            ),
          )) {
        return Row(
          spacing: gap,
          children: [
            for (final (_, button) in actions) Expanded(child: button),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: gap,
        children: [for (final (_, button) in actions) button],
      );
    },
  );

  /// Whether [label] in [style] shows whole on an icon button [width] wide:
  /// the icon, its gap and the button's padding take [chrome].
  static bool _labelFits(
    BuildContext context,
    String label,
    double width, {
    TextStyle? style,
    double chrome = 76,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style:
            style ??
            Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final fits = painter.width + chrome <= width;
    painter.dispose();
    return fits;
  }

  /// The header over the event's facts, one sliver each; from an 840 pane
  /// on a tablet or computer the facts stand beside the header.
  List<Widget> _materialColumns(
    BuildContext context, {
    required Widget header,
    required List<Widget> details,
  }) {
    final oneColumn = [
      SliverToBoxAdapter(child: header),
      for (final detail in details) SliverToBoxAdapter(child: detail),
    ];
    if (!materialWideLayout(context)) return oneColumn;
    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
        sliver: SliverLayoutInfoBuilder<double>(
          select: (constraints) => constraints.crossAxisExtent,
          builder: (context, width) {
            if (mediaRowColumns(context, width) < 2) {
              return SliverMainAxisGroup(slivers: oneColumn);
            }
            return SliverToBoxAdapter(
              child: MediaRowColumns.halves(width, [
                header,
                // The facts' top meets the photo's.
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: details,
                  ),
                ),
              ]),
            );
          },
        ),
      ),
    ];
  }

  /// The venue over its address, or the address alone when no venue is known.
  (String, String) get _place {
    final venue = _detail.venue ?? widget.concert.venue;
    final address = _detail.address ?? widget.concert.location;
    return venue.isEmpty ? (address, '') : (venue, address);
  }

  BoxDecoration get _glassDecoration => BoxDecoration(
    color: Colors.black.withValues(alpha: 0.15),
    borderRadius: BorderRadius.circular(28),
    border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
  );

  /// The Mornye action's label, in the page's face at its button's size.
  static TextStyle _actionLabel(BuildContext context) =>
      (Theme.of(context).textTheme.labelLarge ?? const TextStyle()).merge(
        const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      );

  /// The Mornye action's icon, its gap, padding and border.
  static const double _actionChrome = 19 + 8 + 24 + 2;

  Widget _action(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) => ExpressiveButton(
    outlined: true,
    onPressed: onTap,
    icon: Icon(context.adaptiveIcon(icon), size: 19),
    style: OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      backgroundColor: Colors.black.withValues(alpha: 0.15),
      side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
    child: Text(label, textAlign: TextAlign.center),
  );

  Widget _infoRow(
    String title,
    String subtitle,
    IconData icon,
    VoidCallback? onTap,
    String tooltip,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 15, color: Colors.white70),
                ),
            ],
          ),
        ),
        ?_lateButton(
          context,
          onTap: onTap,
          build: (onTap) => AppIconButton(
            onPressed: onTap,
            tooltip: tooltip,
            icon: Icon(context.adaptiveIcon(icon), size: 21),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.12),
            ),
          ),
        ),
      ],
    ),
  );

  void _openSetList() {
    Navigator.of(context).push(
      slidePageRoute<void>(
        page: PlaylistScreen(
          playlistName: _detail.setListName ?? context.l10n.concertSetList,
          coverUrl: _detail.setListCover,
          tracks: const [],
          playlistId: _detail.setListId,
          metadataProviderId: widget.providerId,
        ),
      ),
    );
  }

  Future<void> _openLink(String url) async {
    try {
      if (await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      /* Keep the detail page open when no handler is installed. */
    }
    if (mounted) _error(context.l10n.announcementUnableToOpenLink);
  }

  Future<void> _share(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        text: [
          _detail.artistName ?? widget.artistName,
          _place.$1,
          _detail.url ?? widget.concert.url ?? '',
        ].where((line) => line.isNotEmpty).join('\n'),
        sharePositionOrigin: box == null
            ? null
            : AdaptiveUiScale.windowRectOf(context, box),
      ),
    );
  }

  /// Computers have no calendar the app can add to.
  bool get _hasCalendar => _detail.start != null && !isDesktopPlatform;

  Future<void> _addToCalendar() async {
    if (_calendarOpen || _detail.start == null) return;
    _calendarOpen = true;
    try {
      final opened = await ConcertCalendarService.add(
        title: _detail.title ?? widget.artistName,
        location: [
          _place.$1,
          _place.$2,
        ].where((part) => part.isNotEmpty).join(', '),
        start: _detail.start!.millisecondsSinceEpoch,
        end: _detail.end?.millisecondsSinceEpoch,
        url: _detail.url ?? widget.concert.url,
      );
      if (mounted && opened != true) {
        _error(context.l10n.concertCalendarUnavailable);
      }
    } on PlatformException {
      if (mounted) _error(context.l10n.concertCalendarUnavailable);
    } on MissingPluginException {
      if (mounted) _error(context.l10n.concertCalendarUnavailable);
    } finally {
      _calendarOpen = false;
    }
  }

  void _error(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));
}
