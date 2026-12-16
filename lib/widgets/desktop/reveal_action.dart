import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/reveal_in_file_manager.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';

/// The icon of every "Show in Finder" entry.
const revealInFileManagerIcon = Icons.open_in_new;

/// Shows [path] in the computer's file manager and says so when it cannot.
Future<void> revealWithFeedback(BuildContext context, String path) async {
  if (await revealInFileManager(path) || !context.mounted) return;
  showCannotOpenFileSnackBar(context, path);
}

/// The context menu row that shows [path] in the file manager; null off
/// the desktop and for a path that is not on this computer. [before] runs
/// first, for a menu that ends a selection.
ContextMenuAction? revealMenuAction(
  BuildContext context,
  String? path, {
  VoidCallback? before,
}) {
  if (path == null || !canRevealInFileManager(path)) return null;
  final root = Navigator.of(context, rootNavigator: true).context;
  return ContextMenuAction(
    icon: revealInFileManagerIcon,
    label: revealInFileManagerLabel(context.l10n),
    onSelected: () {
      before?.call();
      revealWithFeedback(root, path);
    },
  );
}
