import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tooltip_finder.dart';

/// Opens the More menu of a song's page and, where the menu keeps them on a
/// page of their own, its *Edit and convert* items.
Future<void> openSongTools(
  WidgetTester tester, {
  Future<void> Function(WidgetTester tester)? settle,
}) async {
  Future<void> wait() => settle?.call(tester) ?? tester.pumpAndSettle();
  await tester.tap(findByTooltip('Show menu').first);
  await wait();
  final tools = find.byKey(const ValueKey('song-menu-tools'));
  if (tools.evaluate().isEmpty) return;
  await tester.ensureVisible(tools);
  await tester.tap(tools);
  await wait();
}
