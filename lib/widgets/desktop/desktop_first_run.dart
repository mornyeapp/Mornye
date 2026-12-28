import 'package:mornye/widgets/desktop/desktop_commands.dart';

/// What the first run takes for itself while it fills a computer's window.
abstract final class DesktopFirstRun {
  /// Gets the app's commands instead of the app, which has no pages yet.
  /// Those of the window itself run as well.
  static void Function(DesktopCommand command)? onCommand;

  /// Setup asks for a folder itself, so a dropped one is not added as well.
  /// The page that changes players holds it too: it takes dropped pictures.
  static bool takesFolders = false;

  static bool keepsForWindow(DesktopCommand command) => switch (command) {
    DesktopCommand.fullScreen ||
    DesktopCommand.borderless ||
    DesktopCommand.dismiss => true,
    _ => false,
  };
}
