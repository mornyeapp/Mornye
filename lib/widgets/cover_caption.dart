import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// Whether the lines under a shelf cover take the reference app's desktop
/// measure: 12pt lines whose capitals start 10.25pt under the cover.
bool _desktopCaption(BuildContext context) =>
    context.isMornye && isDesktopPlatform;

/// The space between a shelf cover and the first line under it.
double coverCaptionGap(BuildContext context) =>
    _desktopCaption(context) ? 7 : 8;

/// [style] for a line under a shelf cover; a Mornye computer sets it in
/// 12pt on a 15pt line.
TextStyle? coverCaptionStyle(BuildContext context, TextStyle? style) =>
    _desktopCaption(context)
    ? style?.copyWith(fontSize: 12, height: 1.25)
    : style;
