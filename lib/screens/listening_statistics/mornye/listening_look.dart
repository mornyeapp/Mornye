import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/mornye_tablet_shell.dart'
    show mornyeTabletLayout;

/// The type scale and measures a device gives the page.
enum ListeningForm { phone, tablet, desk }

/// The colors of the shares, by place. They hold their contrast and stay
/// apart for color-blind eyes, so no artist picks one of their own.
abstract final class ShareTones {
  static const _dark = [
    Color(0xff6482ff),
    Color(0xffef4a86),
    Color(0xffc28f12),
    Color(0xff5d5d63),
  ];
  static const _light = [
    Color(0xff4b6cf0),
    Color(0xffd92d6b),
    Color(0xffb98308),
    Color(0xffb9b9c0),
  ];

  static List<Color> of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _dark : _light;
}

/// The gray of a small control on the page.
Color controlFill(BuildContext context) {
  final theme = Theme.of(context);
  return theme.brightness == Brightness.dark
      ? theme.colorScheme.surfaceContainerHigh
      : theme.colorScheme.surfaceContainerHighest;
}

/// How the page is set in a pane [width] wide.
class ListeningLook {
  const ListeningLook._({
    required this.form,
    required this.width,
    required this.edge,
    required this.plot,
  });

  factory ListeningLook.of(BuildContext context, double width) {
    final form = isDesktopPlatform
        ? ListeningForm.desk
        : mornyeTabletLayout(context)
        ? ListeningForm.tablet
        : ListeningForm.phone;
    return ListeningLook._(
      form: form,
      width: width,
      edge: mornyePageMargin() + wideListInset(context),
      // The bars give way in a low window, as on a phone held sideways.
      plot: math.min(switch (form) {
        ListeningForm.phone => 214,
        ListeningForm.tablet => 296,
        ListeningForm.desk => 300,
      }, math.max(140, MediaQuery.heightOf(context) * .45)),
    );
  }

  final ListeningForm form;
  final double width;

  /// The side margin.
  final double edge;

  /// The height of the tallest bar.
  final double plot;

  /// The width from which the songs stand beside the chart.
  static const double _sideBySide = 860;

  bool get desk => form == ListeningForm.desk;
  bool get phone => form == ListeningForm.phone;

  double get content => width - edge * 2;

  bool get columns => width >= _sideBySide;

  /// Between the chart's column and the songs'.
  double get gutter => desk ? 40 : 44;

  /// The chart's column, which takes the larger part of both.
  double get chart => columns ? (content - gutter) * .62 : content;

  double get bodySize => switch (form) {
    ListeningForm.phone => 15,
    ListeningForm.tablet => 16,
    ListeningForm.desk => 13,
  };

  double get figureSize => switch (form) {
    ListeningForm.phone => 46,
    ListeningForm.tablet => 54,
    ListeningForm.desk => 42,
  };

  double get axisSize => switch (form) {
    ListeningForm.phone => 12,
    ListeningForm.tablet => 13,
    ListeningForm.desk => 11.5,
  };

  /// The least room of the hour labels beside the bars.
  double get axisRoom => switch (form) {
    ListeningForm.phone => 34,
    ListeningForm.tablet => 42,
    ListeningForm.desk => 38,
  };

  double get headingSize => desk ? 17 : 22;

  /// The round buttons of a heading.
  double get buttonSize => desk ? 28 : 32;

  double barWidth(ListeningSpan span) => switch (span) {
    ListeningSpan.week => switch (form) {
      ListeningForm.phone => 30,
      ListeningForm.tablet => 46,
      ListeningForm.desk => 42,
    },
    ListeningSpan.year => switch (form) {
      ListeningForm.phone => 18,
      ListeningForm.tablet => 32,
      ListeningForm.desk => 30,
    },
    ListeningSpan.month || ListeningSpan.thirtyDays => switch (form) {
      ListeningForm.phone => 7,
      ListeningForm.tablet => 14,
      ListeningForm.desk => 13,
    },
  };

  int get songs => switch (form) {
    ListeningForm.phone => 5,
    ListeningForm.tablet => 7,
    ListeningForm.desk => columns ? 9 : 7,
  };

  /// How many entries of the legend stand beside each other: as many as keep
  /// room for a name.
  int legendColumns(BuildContext context) {
    final room = chart / MediaQuery.textScalerOf(context).scale(1);
    return room >= (desk ? 560 : 600)
        ? 4
        : room >= 230
        ? 2
        : 1;
  }

  /// Large text grows a row, and the face's words, by as much as itself.
  static double grown(BuildContext context, double size) =>
      math.max(0, MediaQuery.textScalerOf(context).scale(size) - size);
}

/// What the page speaks about: a bar, one of the shares, or everything.
/// The bar under a mouse only lights up.
class ListeningChoice {
  final bar = ValueNotifier<int?>(null);
  final share = ValueNotifier<int?>(null);
  final pointed = ValueNotifier<int?>(null);

  late final Listenable both = Listenable.merge([bar, share]);

  void dispose() {
    bar.dispose();
    share.dispose();
    pointed.dispose();
  }
}
