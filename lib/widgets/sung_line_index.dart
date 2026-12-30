import 'package:flutter/widgets.dart';

/// Only the old and new timestamps or lines need their highlight updated.
/// A null index means the entire preview changes to or from its resting ink.
class SungLineIndex extends InheritedModel<int> {
  const SungLineIndex(this.index, {super.key, required super.child});

  final int? index;

  static int? of(BuildContext context, int line) =>
      InheritedModel.inheritFrom<SungLineIndex>(context, aspect: line)?.index;

  @override
  bool updateShouldNotify(SungLineIndex oldWidget) => oldWidget.index != index;

  @override
  bool updateShouldNotifyDependent(SungLineIndex oldWidget, Set<int> lines) =>
      index == null ||
      oldWidget.index == null ||
      lines.contains(index) ||
      lines.contains(oldWidget.index);
}
