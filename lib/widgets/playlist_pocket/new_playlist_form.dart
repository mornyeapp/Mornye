import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_body_fade.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_motion.dart';

/// Names a new playlist of [songs] may take, the likeliest first: [given],
/// with a number where it is [taken], what the songs share, and the month.
List<String> playlistNameIdeas(
  BuildContext context, {
  Iterable<Track> songs = const [],
  Iterable<String> taken = const [],
  String? given,
}) {
  String? shared(String Function(Track) of) {
    String? common;
    for (final song in songs) {
      final name = of(song).trim();
      if (name.isEmpty || common != null && name != common) return null;
      common = name;
    }
    return common;
  }

  final month = DateFormat.yMMMM(
    Localizations.localeOf(context).toString(),
  ).format(DateTime.now());
  final used = {for (final name in taken) name.trim().toLowerCase()};
  final ideas = <String>[];
  bool take(String? name) {
    if (name == null || name.isEmpty || !used.add(name.toLowerCase())) {
      return false;
    }
    ideas.add(name);
    return true;
  }

  void count(String name) {
    for (var i = 2; !take('$name $i'); i++) {}
  }

  final wanted = given?.trim() ?? '';
  if (wanted.isNotEmpty && !take(wanted)) count(wanted);
  take(shared((song) => song.artistName));
  take(shared((song) => song.albumName));
  take(month);
  if (ideas.isEmpty) count(month);
  return ideas;
}

/// Shows [child] on its way from [from] on the screen to its own place, once,
/// as it first appears.
class GrowsFrom extends StatefulWidget {
  const GrowsFrom({super.key, required this.from, required this.child});

  final Rect? from;
  final Widget child;

  @override
  State<GrowsFrom> createState() => _GrowsFromState();
}

class _GrowsFromState extends State<GrowsFrom>
    with SingleTickerProviderStateMixin {
  late final Rect? _from = widget.from;
  late final _way = AnimationController.unbounded(
    vsync: this,
    value: _from == null ? 1 : 0,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_from == null) return;
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _started = true;
      if (_way.isAnimating || _way.value != 1) _way.value = 1;
      return;
    }
    if (_started) return;
    _started = true;
    unawaited(
      _way.animateWith(
        SpringSimulation(
          MotionPace.spring(
            SpringDescription.withDampingRatio(
              mass: 1,
              stiffness: 230,
              ratio: .84,
            ),
          ),
          0,
          1,
          0,
          snapToEnd: true,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _way.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _Growing(way: _way, from: _from, child: widget.child);
}

class _Growing extends SingleChildRenderObjectWidget {
  const _Growing({required this.way, required this.from, super.child});

  final Animation<double> way;
  final Rect? from;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGrowing(way, from);
}

class _RenderGrowing extends RenderProxyBox {
  _RenderGrowing(this.way, this.from);

  final Animation<double> way;
  final Rect? from;
  final _move = LayerHandle<TransformLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    way.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    way.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _move.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final from = this.from;
    final t = way.value;
    if (from == null || t == 1 || size.isEmpty) {
      _move.layer = null;
      return super.paint(context, offset);
    }
    // Where its place is now: the page may still be on the move itself.
    final home = MatrixUtils.transformRect(
      getTransformTo(null),
      Offset.zero & size,
    );
    final left = 1 - t;
    final shift = (from.topLeft - home.topLeft) * left;
    final scale = 1 + (from.width / home.width - 1) * left;
    _move.layer = context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.translationValues(shift.dx, shift.dy, 0)
        ..scaleByDouble(scale, scale, 1, 1),
      super.paint,
      oldLayer: _move.layer,
    );
  }
}

/// The making of a playlist: its pocket, large, with the name written on it,
/// names to pick from under it, and Create.
class NewPlaylistForm extends StatefulWidget {
  const NewPlaylistForm({
    super.key,
    required this.motion,
    required this.pocketKey,
    required this.count,
    required this.ideas,
    this.name,
    this.suggestion,
    required this.busy,
    this.notice,
    required this.onCreate,
    this.growsFrom,
    this.sources,
    this.choices,
    this.scroll,
  });

  final PocketMotion motion;

  /// On the pocket, for covers that fly to it.
  final GlobalKey pocketKey;

  /// How many songs are in it already.
  final int count;
  final List<String> ideas;

  /// What the field starts with.
  final String? name;

  /// The name it takes when none is written: the first idea by default.
  final String? suggestion;
  final bool busy;
  final String? notice;

  /// Null while there is nothing to make it from.
  final ValueChanged<String>? onCreate;
  final Rect? growsFrom;

  /// What the playlist is made from, over the names.
  final Widget? sources;

  /// Stands in place of the names.
  final Widget? choices;
  final ScrollController? scroll;

  @override
  State<NewPlaylistForm> createState() => _NewPlaylistFormState();
}

class _NewPlaylistFormState extends State<NewPlaylistForm> {
  late final _name = TextEditingController(text: widget.name);
  final _focus = FocusNode();
  Timer? _focusing;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    // The keyboard comes up once the pocket is on its way; it would cover
    // the sources, which come first.
    if (widget.sources == null || isDesktopPlatform) {
      _focusing = Timer(
        MotionPace.duration(const Duration(milliseconds: 160)),
        _focus.requestFocus,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _shown = true);
    });
  }

  @override
  void didUpdateWidget(NewPlaylistForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A name picked for what the playlist was made from before goes with it.
    if (!listEquals(oldWidget.ideas, widget.ideas) &&
        oldWidget.ideas.contains(_name.text)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _name.clear();
      });
    }
  }

  @override
  void dispose() {
    _focusing?.cancel();
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  String get _suggested => widget.suggestion ?? widget.ideas.firstOrNull ?? '';

  void _create() {
    if (widget.busy) return;
    final name = _name.text.trim();
    final chosen = name.isEmpty ? _suggested : name;
    final create = widget.onCreate;
    if (chosen.isEmpty || create == null) return;
    // The name it offered is its name from now on.
    if (name.isEmpty) _take(chosen);
    create(chosen);
  }

  void _take(String idea) {
    _name.value = TextEditingValue(
      text: idea,
      selection: TextSelection.collapsed(offset: idea.length),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final media = MediaQuery.of(context);
      final beside = widget.sources != null && width >= 520;
      final wide = beside
          ? 200.0
          : width >= 520
          ? 220.0
          : width < 360 && media.size.width > 600
          ? 164.0
          : math.min(180.0, width * .5);
      // The keyboard leaves room for the pocket, the names and the button.
      final room = media.size.height * .88 - media.viewInsets.bottom;
      final side = beside
          ? wide
          : ((room - (widget.sources == null ? 262 : 322)) / 1.32).clamp(
              96.0,
              wide,
            );
      final pocket = _pocket(context, side);
      final animate = MaterialMotionScope.allows(
        context,
        MaterialMotionTier.mid,
      );
      final rest = AnimatedOpacity(
        opacity: _shown || !animate ? 1 : 0,
        duration: animate
            ? MotionPace.duration(const Duration(milliseconds: 300))
            : Duration.zero,
        // What was here before goes first.
        curve: const Interval(.3, 1, curve: Curves.easeOut),
        child: ConstrainedBox(
          // Beside the pocket, Create stands at its foot.
          constraints: BoxConstraints(minHeight: beside ? side * 1.32 : 0),
          child: _controls(context, centred: !beside),
        ),
      );
      final tokens = context.tokens;
      final foot = tokens.gapLg + media.padding.bottom;
      final page = SingleChildScrollView(
        controller: widget.scroll,
        clipBehavior: Clip.none,
        padding: EdgeInsets.fromLTRB(tokens.gapLg, 0, tokens.gapLg, foot),
        child: beside
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  pocket,
                  SizedBox(width: tokens.gapXl),
                  Expanded(child: rest),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: pocket),
                  SizedBox(height: tokens.gapLg),
                  rest,
                ],
              ),
      );
      return ClipRect(clipper: PocketTopClipper(widget.scroll), child: page);
    },
  );

  Widget _pocket(BuildContext context, double side) => Padding(
    // Room for the covers over an open pocket.
    padding: EdgeInsets.only(top: side * .32),
    child: GrowsFrom(
      from: widget.growsFrom,
      child: SizedBox.square(
        dimension: side,
        child: PlaylistPocket(
          key: widget.pocketKey,
          motion: widget.motion,
          front: ListenableBuilder(
            listenable: _name,
            builder: (context, _) => _front(context, side),
          ),
        ),
      ),
    ),
  );

  /// Large where the name is short, smaller until three lines hold it.
  double _fontSize(BuildContext context, String text, double side) {
    final scaler = MediaQuery.textScalerOf(context);
    final base = side * .148;
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 3,
    );
    var size = base;
    for (final step in const [1.0, .84, .7, .58]) {
      size = base * step;
      painter
        ..text = TextSpan(text: text, style: _nameStyle(context, size))
        ..layout(maxWidth: side * .74);
      if (!painter.didExceedMaxLines && painter.height < side * .56) break;
    }
    painter.dispose();
    return size;
  }

  TextStyle _nameStyle(BuildContext context, double size) =>
      (Theme.of(context).textTheme.titleLarge ?? const TextStyle()).copyWith(
        fontSize: size,
        height: 1.14,
        letterSpacing: -.3,
        fontWeight: FontWeight.w700,
      );

  Widget _front(BuildContext context, double side) {
    final colors = Theme.of(context).colorScheme;
    final text = _name.text.isEmpty ? _suggested : _name.text;
    final style = _nameStyle(
      context,
      _fontSize(context, text, side),
    ).copyWith(color: colors.onPrimary);
    final l10n = context.l10n;
    return GestureDetector(
      onTap: _focus.requestFocus,
      behavior: HitTestBehavior.opaque,
      child: ColoredBox(
        color: colors.primary,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            side * .12,
            side * .2,
            side * .1,
            side * .11,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: TextSelectionTheme(
                  data: TextSelectionThemeData(
                    cursorColor: colors.onPrimary,
                    selectionColor: colors.onPrimary.withValues(alpha: .28),
                    selectionHandleColor: colors.onPrimary,
                  ),
                  child: Semantics(
                    label: l10n.collectionPlaylistNameHint,
                    child: TextField(
                      key: const ValueKey('new-playlist-name'),
                      controller: _name,
                      focusNode: _focus,
                      minLines: 1,
                      maxLines: 3,
                      // One line of text, wrapped: Enter creates.
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.done,
                      textCapitalization: TextCapitalization.sentences,
                      inputFormatters: [
                        FilteringTextInputFormatter.singleLineFormatter,
                      ],
                      style: style,
                      cursorColor: colors.onPrimary,
                      decoration:
                          InputDecoration.collapsed(
                            hintText: _suggested,
                            hintStyle: style.copyWith(
                              color: colors.onPrimary.withValues(alpha: .5),
                            ),
                            hintMaxLines: 3,
                            filled: false,
                          ).copyWith(
                            // The theme's fields have an outline.
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                      onSubmitted: (_) => _create(),
                    ),
                  ),
                ),
              ),
              if (widget.count > 0)
                Padding(
                  padding: EdgeInsets.only(top: side * .02),
                  child: RollingCount(
                    value: widget.count,
                    text: l10n.collectionPlaylistTracks(widget.count),
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: colors.onPrimary.withValues(alpha: .75),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _controls(BuildContext context, {required bool centred}) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final notice = widget.notice;
    final choices = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.sources case final sources?)
          AnimatedSize(
            duration: AppMotion.surface(context).duration,
            curve: AppMotion.surface(context).curve,
            alignment: Alignment.topCenter,
            // A phone's keyboard needs their room.
            child: MediaQuery.viewInsetsOf(context).bottom > 0 && centred
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: EdgeInsets.only(bottom: tokens.gapMd),
                    child: sources,
                  ),
          ),
        if (widget.choices case final choices?)
          choices
        // One name alone is on the pocket already.
        else if (widget.ideas.length > 1)
          PocketChipRow(
            centred: centred,
            children: [
              for (final idea in widget.ideas)
                PocketChip(text: idea, onTap: () => _take(idea)),
            ],
          ),
        if (notice != null)
          Padding(
            padding: EdgeInsets.only(top: tokens.gapMd),
            child: Semantics(
              liveRegion: true,
              child: Text(
                notice,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        choices,
        Padding(
          padding: EdgeInsets.only(top: tokens.gapLg),
          child: ExpressiveButton(
            key: const ValueKey('new-playlist-create'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: widget.busy || widget.onCreate == null ? null : _create,
            child: widget.busy
                ? const AppLoadingIndicator(size: 24, strokeWidth: 2)
                : Text(context.l10n.actionCreate),
          ),
        ),
      ],
    );
  }
}

/// Chips in one line that a finger moves along where they do not fit; a
/// pointer gets them all at once, in as many lines as they need.
class PocketChipRow extends StatelessWidget {
  const PocketChipRow({
    super.key,
    this.centred = false,
    required this.children,
  });

  final bool centred;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final gap = context.tokens.gapSm;
    if (isDesktopPlatform) {
      return Wrap(
        alignment: centred ? WrapAlignment.center : WrapAlignment.start,
        spacing: gap,
        runSpacing: gap,
        children: children,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: Row(
            mainAxisAlignment: centred
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            spacing: gap,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// A name or a source to pick with one tap.
class PocketChip extends StatelessWidget {
  const PocketChip({
    super.key,
    required this.text,
    this.icon,
    this.selected,
    required this.onTap,
  });

  final String text;
  final IconData? icon;

  /// Null for a chip that only does something.
  final bool? selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final chosen = selected ?? false;
    final ink = chosen ? colors.onSecondaryContainer : colors.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      child: ExpressivePressable(
        color: chosen ? colors.secondaryContainer : pocketTone(context),
        shape: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, maxWidth: 260),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.tokens.gapLg,
              vertical: context.tokens.gapSm,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon case final icon?) ...[
                  AppIcon(icon, size: 18, color: ink),
                  SizedBox(width: context.tokens.gapSm),
                ],
                Flexible(
                  child: Text(
                    text,
                    style: theme.textTheme.labelLarge?.copyWith(color: ink),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
