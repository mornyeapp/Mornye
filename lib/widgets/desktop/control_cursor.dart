import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// The pointer over a control that is not a link: the arrow on a Material
/// computer, as over its buttons and rows; the hand elsewhere, as before.
/// Links, text that takes you somewhere, keep the hand everywhere.
MouseCursor controlCursor(BuildContext context) =>
    isDesktopPlatform && !context.isMornye
    ? SystemMouseCursors.basic
    : SystemMouseCursors.click;
