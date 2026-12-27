import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/widgets/picture_sheet/folder_picture.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart';

/// Asks for the download folder in the Material style: one the app can no
/// longer reach ([lost]), or one Android wants to be chosen once more. It
/// says that all is well again and closes itself.
class FolderSheet extends StatefulWidget {
  const FolderSheet({
    super.key,
    required this.lost,
    this.folder = '',
    required this.onChoose,
    this.onLetChoose,
  });

  final bool lost;

  /// The name of the [lost] folder.
  final String folder;

  /// Lets the person choose one. Its name, or null when they did not.
  final Future<String?> Function() onChoose;

  /// Goes back to a folder of the app's own.
  final VoidCallback? onLetChoose;

  /// How long it says that all is well.
  static const farewell = Duration(milliseconds: 2600);

  @override
  State<FolderSheet> createState() => _FolderSheetState();
}

class _FolderSheetState extends State<FolderSheet> {
  bool _choosing = false;
  bool _done = false;
  String _chosen = '';
  String? _notice;
  Timer? _leaving;

  @override
  void dispose() {
    _leaving?.cancel();
    super.dispose();
  }

  void _finish([String folder = '']) {
    setState(() {
      _done = true;
      _chosen = folder;
      _notice = null;
    });
    final route = ModalRoute.of(context);
    _leaving = Timer(FolderSheet.farewell, () {
      // Back can already be taking this sheet away as the next one opens.
      if (route == null || !route.isActive) return;
      if (route.isCurrent) {
        route.navigator?.pop();
      } else {
        route.navigator?.removeRoute(route);
      }
    });
  }

  Future<void> _choose() async {
    if (_choosing || _done) return;
    setState(() {
      _choosing = true;
      _notice = null;
    });
    try {
      final folder = await widget.onChoose();
      if (mounted && folder != null) _finish(folder);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _notice = context.l10n.snackbarCannotOpenFile(
          context.friendlyError(error),
        ),
      );
    } finally {
      if (mounted) setState(() => _choosing = false);
    }
  }

  void _letChoose() {
    widget.onLetChoose?.call();
    _finish();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final lost = widget.lost;
    return PictureSheet(
      picture: FolderPicture(lost: lost),
      moment: _done ? SheetMoment.done : SheetMoment.offer,
      canClose: !lost,
      words: _done
          ? SheetWords(
              id: _done,
              title: lost && _chosen.isNotEmpty
                  ? l10n.folderBackTitle
                  : l10n.folderAgainDone,
              text: _chosen.isEmpty ? null : l10n.folderBackText(_chosen),
            )
          : SheetWords(
              id: _done,
              title: lost ? l10n.folderLostTitle : l10n.folderAgainTitle,
              text: !lost
                  ? l10n.folderAgainText
                  : widget.folder.isEmpty
                  ? l10n.downloadFolderAccessLostSubtitle
                  : l10n.folderLostText(widget.folder),
              notice: _notice,
              actions: [
                SheetAction(l10n.folderChoose, _choose, busy: _choosing),
                if (lost)
                  SheetAction.quiet(
                    l10n.folderLetChoose,
                    _choosing ? null : _letChoose,
                  )
                else
                  SheetAction.quiet(
                    l10n.updateLater,
                    () => Navigator.of(context).pop(),
                  ),
              ],
            ),
    );
  }
}
