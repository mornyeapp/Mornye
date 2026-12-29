import 'dart:math' as math;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/bar_back_button.dart' show barControlStyle;
import 'package:mornye/widgets/control_surface.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/picture_sheet/sheet_frame.dart';
import 'package:mornye/widgets/picture_sheet/sheet_pen.dart';
import 'package:mornye/widgets/picture_sheet/sheet_stage.dart';
import 'package:mornye/widgets/scroll_edge_fade.dart';
import 'package:mornye/widgets/eased_size.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart' show SheetPageScope;

export 'package:mornye/widgets/picture_sheet/sheet_frame.dart'
    show PictureSheetShape;
export 'package:mornye/widgets/picture_sheet/sheet_pen.dart'
    show SheetMoment, SheetPicture;

part 'sheet_page.dart';
part 'sheet_words.dart';

/// A sheet that says one thing with a living picture and a few words, for the
/// moments the app itself has something to tell: a new version, a lost
/// folder, news, a page in the browser, work on many songs. It stays one
/// sheet while that goes on: the picture moves with [moment] and [progress],
/// the words change and the sheet follows with its size.
///
/// Material only; Mornye and the TV keep their own prompts.
class PictureSheet extends StatelessWidget {
  const PictureSheet({
    super.key,
    required this.picture,
    this.pictureId,
    required this.words,
    this.moment = SheetMoment.offer,
    this.progress,
    this.page,
    this.shape,
    this.large = false,
    this.canClose = true,
    this.onClose,
  });

  final SheetPicture picture;

  /// Another one lets the picture arrive anew over the one before. Null
  /// keeps it the same picture, which moves with [moment].
  final Object? pictureId;
  final SheetWords words;
  final SheetMoment moment;

  /// How much of the work is done, null while that is not known.
  final double? progress;

  /// Takes the place of the words, and on a phone of the picture, for
  /// something longer to read.
  final Widget? page;

  /// Null stands it as this screen wants it, or as the sheet does whose page
  /// it is.
  final PictureSheetShape? shape;

  /// Whether it has more to tell than most.
  final bool large;

  /// False while only its buttons lead out, which leaves out the handle.
  final bool canClose;

  /// The small card's own way out.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final shape =
        this.shape ??
        (SheetPageScope.of(context) == null
            ? PictureSheetShape.of(context, large: large)
            : PictureSheetShape.page(context));
    final page = this.page;
    final compact = shape.compact;
    final underHandle = !shape.floats;
    final stage = SheetStage(
      key: pictureId == null ? null : ValueKey(pictureId),
      picture: picture,
      moment: moment,
      progress: progress,
      underHandle: underHandle && !shape.beside,
    );
    final turn = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 260), Curves.linear),
    );
    final sheet = PictureSheetFrame(
      shape: shape,
      fills: page != null,
      picture: pictureId == null
          ? stage
          : AnimatedSwitcher(
              duration: turn.duration,
              switchInCurve: turn.curve,
              layoutBuilder: (current, before) =>
                  Stack(fit: StackFit.expand, children: [...before, ?current]),
              child: stage,
            ),
      words: StepSwap(
        value: (page != null, compact),
        axis: Axis.horizontal,
        step: compact
            ? 0
            : page == null
            ? -1
            : 1,
        child: page != null
            ? Padding(
                padding: EdgeInsets.fromLTRB(
                  0,
                  shape.beside ? 26 : 30,
                  0,
                  shape.padding.bottom,
                ),
                child: page,
              )
            : compact
            ? _CompactWords(words: words, onClose: onClose)
            : _Words(words: words, shape: shape, urgent: picture.urgent),
      ),
    );
    if (!underHandle) {
      return SheetKeys(
        confirm: page == null ? words.confirm : null,
        child: sheet,
      );
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final failed = picture.urgent || moment == SheetMoment.failed;
    return ClipRRect(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(context.tokens.radiusSheet),
      ),
      child: Stack(
        children: [
          sheet,
          // Lying down it would stand on the seam, close to the title.
          if (canClose && !shape.beside)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Theme(
                  // The handle lies on the picture, or on the words alone.
                  data: page != null
                      ? theme
                      : theme.copyWith(
                          colorScheme: scheme.copyWith(
                            onSurfaceVariant: failed
                                ? scheme.onErrorContainer
                                : scheme.onPrimaryContainer,
                          ),
                        ),
                  child: const AppSheetHandle(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Shows [builder]'s [PictureSheet] from the root navigator: from the bottom
/// edge of a phone, in the middle of a larger screen. One that is not
/// [dismissible] ignores a drag, a tap beside it, Back and Escape.
Future<T?> showPictureSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dismissible = true,
}) {
  Widget guarded(BuildContext context) => PopScope(
    canPop: dismissible,
    child: Builder(builder: builder),
  );
  if (materialPhoneLayout(context)) {
    return showAppModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      isDismissible: dismissible,
      enableDrag: dismissible,
      useRootNavigator: true,
      sizesItself: true,
      builder: guarded,
    );
  }
  return showAppDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    builder: (context) => Center(child: PictureCard(child: guarded(context))),
  );
}

/// The surface of a sheet that floats as a card.
class PictureCard extends StatelessWidget {
  const PictureCard({super.key, required this.child, this.elevation = 6});

  final Widget child;
  final double elevation;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHigh;
    return Material(
      color: color,
      elevation: elevation,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(context.tokens.radiusSheet),
      ),
      clipBehavior: Clip.antiAlias,
      child: SettingsGroupOnSheet(
        child: ControlSurface(color: color, onSheet: true, child: child),
      ),
    );
  }
}

/// Enter does what the main button does, unless a button or a field has the
/// focus and wants it for itself. Escape is the route's.
class SheetKeys extends StatelessWidget {
  const SheetKeys({super.key, required this.confirm, required this.child});

  final VoidCallback? confirm;
  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {_ConfirmIntent: _ConfirmAction(confirm)},
    child: Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): _ConfirmIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter): _ConfirmIntent(),
      },
      child: Focus(autofocus: true, skipTraversal: true, child: child),
    ),
  );
}

class _ConfirmIntent extends Intent {
  const _ConfirmIntent();
}

class _ConfirmAction extends Action<_ConfirmIntent> {
  _ConfirmAction(this.confirm);

  final VoidCallback? confirm;

  @override
  bool isEnabled(_ConfirmIntent intent) {
    final focused = FocusManager.instance.primaryFocus?.context;
    return confirm != null &&
        (focused == null || Actions.maybeFind<ActivateIntent>(focused) == null);
  }

  @override
  Object? invoke(_ConfirmIntent intent) {
    confirm!();
    return null;
  }
}
