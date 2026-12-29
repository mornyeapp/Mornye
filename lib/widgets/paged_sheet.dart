import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/sheet_pages.dart';

/// As [showAppBottomSheet], for a sheet that asks something itself. In the
/// Material style a question or a choice asked with a context inside it, and
/// what [continueInSheet] runs, are its next pages.
Future<T?> showPagedBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required String title,
  double? maxHeightFactor,
}) => _paged<T>(
  context,
  (_) => AppBottomSheet(
    title: title,
    maxHeightFactor: maxHeightFactor,
    child: Builder(builder: builder),
  ),
  otherwise: () => showAppBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    title: title,
    maxHeightFactor: maxHeightFactor,
    builder: builder,
  ),
);

/// As [showAppScrollableBottomSheet], with pages like [showPagedBottomSheet].
Future<T?> showPagedScrollableBottomSheet<T>({
  required BuildContext context,
  required ScrollableWidgetBuilder builder,
  required String title,
  String? subtitle,
}) => _paged<T>(
  context,
  (_) => AppScrollableSheet(
    keyboardInside: true,
    builder: (context, controller) => AppBottomSheet(
      title: title,
      subtitle: subtitle,
      child: builder(context, controller),
    ),
  ),
  otherwise: () => showAppScrollableBottomSheet<T>(
    context: context,
    title: title,
    subtitle: subtitle,
    builder: builder,
  ),
);

Future<T?> _paged<T>(
  BuildContext context,
  WidgetBuilder page, {
  required Future<T?> Function() otherwise,
}) => SheetFlow.run<T?>(
  context,
  (flow) => flow.step<T>(page, otherwise: otherwise).ask(),
);

/// Runs [action] from a row of the sheet [context] is in. The sheet or the
/// question it opens is the next page there; without one the sheet closes.
/// Where there are no pages the sheet closes before [action] runs.
Future<void> continueInSheet(
  BuildContext context,
  Future<void> Function() action,
) async {
  final pages = SheetPageScope.of(context)?.pages;
  if (pages == null) {
    Navigator.pop(context);
    return action();
  }
  if (pages.busy) return;
  final route = ModalRoute.of(context);
  final shown = await pages.host(action);
  if (!shown && context.mounted && (route?.isCurrent ?? false)) {
    Navigator.pop(context);
  }
}
