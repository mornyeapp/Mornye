import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/settings_group.dart';

/// The parts of an open place as one connected run, which scrolls to the
/// side where the names need more room than there is.
class PlaceTabs extends StatefulWidget {
  const PlaceTabs({
    super.key,
    required this.parts,
    required this.selected,
    required this.onSelected,
    this.padding = EdgeInsets.zero,
  });

  static const double height = 44;

  final List<SettingsPart> parts;
  final SettingsPart selected;
  final ValueChanged<SettingsPart> onSelected;

  /// The margin the names scroll through.
  final EdgeInsets padding;

  @override
  State<PlaceTabs> createState() => _PlaceTabsState();
}

class _PlaceTabsState extends State<PlaceTabs> {
  final _scroll = ScrollController();
  final _keys = <SettingsPart, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    // A search may open the place at a part past the edge.
    if (widget.selected != widget.parts.first) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _show(moves: false));
    }
  }

  @override
  void didUpdateWidget(PlaceTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _show());
    }
  }

  /// Moves only this strip, never the page it sits on.
  void _show({bool moves = true}) {
    if (!mounted || !_scroll.hasClients) return;
    final tab = _keys[widget.selected]?.currentContext?.findRenderObject();
    if (tab == null) return;
    final motion = AppMotion.surface(context);
    unawaited(
      _scroll.position.ensureVisible(
        tab,
        alignment: .5,
        duration: moves ? motion.duration : Duration.zero,
        curve: motion.curve,
      ),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: PlaceTabs.height,
    child: LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: widget.padding,
        clipBehavior: Clip.none,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: constraints.maxWidth.isFinite
                ? constraints.maxWidth - widget.padding.horizontal
                : 0,
          ),
          child: _TabRow(
            keys: _keys,
            parts: widget.parts,
            selected: widget.selected,
            onSelected: widget.onSelected,
          ),
        ),
      ),
    ),
  );
}

class _TabRow extends StatelessWidget {
  const _TabRow({
    required this.keys,
    required this.parts,
    required this.selected,
    required this.onSelected,
  });

  final Map<SettingsPart, GlobalKey> keys;
  final List<SettingsPart> parts;
  final SettingsPart selected;
  final ValueChanged<SettingsPart> onSelected;

  @override
  Widget build(BuildContext context) {
    final phone = materialPhoneLayout(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        for (final (index, part) in parts.indexed)
          _Tab(
            key: keys.putIfAbsent(part, GlobalKey.new),
            label: part.title(context.l10n),
            selected: part == selected,
            first: index == 0,
            last: index == parts.length - 1,
            side: phone ? 14 : 18,
            onTap: () => onSelected(part),
          ),
      ],
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    super.key,
    required this.label,
    required this.selected,
    required this.first,
    required this.last,
    required this.side,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool first;
  final bool last;
  final double side;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOutCubic),
    );
    const round = Radius.circular(PlaceTabs.height / 2);
    const tight = Radius.circular(8);
    BorderRadius corners({required bool selected}) => selected
        ? const BorderRadius.all(round)
        : BorderRadius.horizontal(
            left: first ? round : tight,
            right: last ? round : tight,
          ).resolve(Directionality.of(context));
    return Semantics(
      selected: selected,
      button: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: selected ? 1 : 0),
        duration: motion.duration,
        curve: motion.curve,
        builder: (context, on, child) => ExpressivePressable(
          color: Color.lerp(settingsGroupColor(context), scheme.primary, on),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.lerp(
              corners(selected: false),
              corners(selected: true),
              on,
            )!,
          ),
          onTap: onTap,
          child: Container(
            height: PlaceTabs.height,
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(horizontal: side),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Text(
                label,
                maxLines: 1,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: Color.lerp(
                    scheme.onSurfaceVariant,
                    scheme.onPrimary,
                    on,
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
