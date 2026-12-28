import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_look.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/adaptive_layout.dart' show detailHeaderEdgeInset;
import 'package:mornye/widgets/mornye_chrome.dart' show MornyeSegmentedControl;
import 'package:mornye/widgets/mornye_page_sheet.dart'
    show MornyePageSheetScope;

/// The switch between the last days and the years.
class PeriodSwitch extends StatelessWidget {
  const PeriodSwitch({
    super.key,
    required this.look,
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  final ListeningLook look;
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  /// The width it gets on the row of [title], or null where it needs a row
  /// of its own.
  static double? roomBeside(
    BuildContext context,
    String title,
    ListeningLook look,
  ) {
    // A sheet's header has a title and buttons, and no place for it.
    if (look.phone || MornyePageSheetScope.maybeOf(context) != null) {
      return null;
    }
    final painter = TextPainter(
      text: TextSpan(
        text: title,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
          fontSize: look.desk ? 13 : context.tokens.headerExpandedTitleSize,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final words = painter.width;
    painter.dispose();
    if (look.desk) {
      // It stands in the middle, so the title's side counts twice.
      return look.width - 2 * (words + 60) >= 280 ? 280 : null;
    }
    final rest = look.content - words - 24;
    return rest < 260 ? null : math.min(380, rest) + _inset(context, look);
  }

  static double _inset(BuildContext context, ListeningLook look) =>
      math.max(0, 20 - detailHeaderEdgeInset(context));

  @override
  Widget build(BuildContext context) {
    final control = MornyeSegmentedControl(
      labels: labels,
      selectedIndex: selected,
      onChanged: onSelected,
      compact: true,
    );
    if (!look.desk) return control;
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.copyWith(
          bodyMedium: theme.textTheme.bodyMedium?.copyWith(fontSize: 13),
        ),
      ),
      child: control,
    );
  }
}

/// The switch on a row of its own: a phone's whole width, and no wider than
/// that in the middle of a larger page.
class PeriodSwitchRow extends StatelessWidget {
  const PeriodSwitchRow({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.textScalerOf(context).scale(420),
      ),
      child: child,
    ),
  );
}

/// The switch at the end of a tablet's title. It leaves with the title, before
/// the bar's own row takes its place.
class PeriodSwitchOnTitle extends StatelessWidget {
  const PeriodSwitchOnTitle({
    super.key,
    required this.look,
    required this.child,
  });

  final ListeningLook look;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final space = context
        .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final room = space == null ? 0.0 : space.maxExtent - space.minExtent;
    final open = room <= 0
        ? 1.0
        : ((space!.currentExtent - space.minExtent) / room).clamp(0.0, 1.0);
    final shown = const Interval(.45, .85).transform(open);
    return Visibility.maintain(
      visible: shown > 0,
      child: IgnorePointer(
        ignoring: shown < .5,
        child: Opacity(
          opacity: shown,
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              end: PeriodSwitch._inset(context, look),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
