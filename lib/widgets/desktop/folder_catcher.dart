import 'package:flutter/widgets.dart';

/// A page that shows a folder held over the window where it is, in place of
/// the window's own picture for a drop.
abstract class FolderCatcher {
  static final _catchers = <FolderCatcher>[];

  /// The page that answers now, if any.
  static FolderCatcher? get current =>
      _catchers.where((catcher) => catcher.catches).lastOrNull;

  static void add(FolderCatcher catcher) => _catchers.add(catcher);

  static void remove(FolderCatcher catcher) => _catchers.remove(catcher);

  /// Whether the page is in front and ready for a folder.
  bool get catches;

  /// The folder is held at [point] of the screen, or has left with null.
  void hold(Offset? point);

  /// The folder was let go at [point] of the screen.
  void drop(Offset point);

  /// Nothing that was dropped can be added.
  void dropIsEmpty();
}
