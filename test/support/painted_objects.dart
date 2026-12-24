import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// What is painted anew while [during] runs.
Future<List<RenderObject>> paintedObjects(
  Future<void> Function() during,
) async {
  final painted = <RenderObject>[];
  debugOnProfilePaint = painted.add;
  try {
    await during();
  } finally {
    debugOnProfilePaint = null;
  }
  return painted;
}

/// The widget types built anew while [during] runs.
Future<List<Type>> builtWidgets(Future<void> Function() during) async {
  final built = <Type>[];
  final previous = debugOnRebuildDirtyWidget;
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    previous?.call(element, builtOnce);
    built.add(element.widget.runtimeType);
  };
  try {
    await during();
  } finally {
    debugOnRebuildDirtyWidget = previous;
  }
  return built;
}
