import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/text_direction.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart' show AppSheetHandle;
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart'
    show desktopPlainRule;
import 'package:mornye/widgets/desktop/desktop_push_button.dart'
    show DesktopPushButton;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/motion/selected_row_morph.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/sheet_choice_settle.dart' show sheetPageOnShow;
import 'package:mornye/widgets/sheet_pages.dart';

/// The field and focus stay with their line when it scrolls out of view.
class LyricsEditorLine {
  LyricsEditorLine(String initial)
    : text = TextEditingController(text: initial),
      _lastText = initial,
      _direction = ValueNotifier(strongTextDirection(initial)) {
    text.addListener(() {
      // Cursor moves and changes to the composing range do not edit lyrics.
      if (_lastText == text.text) return;
      _lastText = text.text;
      _direction.value = strongTextDirection(_lastText);
      onChanged();
    });
  }

  final TextEditingController text;
  final focus = FocusNode();
  final key = GlobalKey();
  final ValueNotifier<TextDirection?> _direction;
  String _lastText;
  late VoidCallback onChanged;

  void dispose() {
    text.dispose();
    _direction.dispose();
    focus.dispose();
  }

  Widget field(
    BuildContext context,
    Color ink, {
    required String hint,
    int? translationSegment,
  }) {
    final theme = Theme.of(context);
    final desktop = context.isMornye && isDesktopPlatform;
    final style = desktop
        ? TextStyle(
            fontFamily: theme.textTheme.bodyMedium?.fontFamily,
            fontSize: 13,
            height: 16 / 13,
            color: ink,
          )
        : theme.textTheme.bodyLarge?.copyWith(color: ink);
    final translation = translationSegment != null;
    return ValueListenableBuilder<TextDirection?>(
      valueListenable: _direction,
      builder: (context, direction, _) => TextField(
        key: translation
            ? ValueKey('lyrics-translation-field-$translationSegment')
            : null,
        controller: text,
        focusNode: focus,
        textDirection: direction,
        minLines: 1,
        maxLines: null,
        // A wheel over a field scrolls the list while the field grows.
        scrollPhysics: const NeverScrollableScrollPhysics(),
        textInputAction: TextInputAction.done,
        style: style,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
          hintText: hint,
          hintStyle: style?.copyWith(
            color: ink.withValues(alpha: desktop ? 0.4 : 0.5),
          ),
          contentPadding: desktop
              ? EdgeInsets.fromLTRB(0, translation ? 3 : 7, 0, 7)
              : EdgeInsets.symmetric(vertical: translation ? 8 : 12),
        ),
      ),
    );
  }
}

/// Both editors use a connected list, with the chosen line rounded on all
/// sides, or plain rows with a selection fill on a Mornye computer.
Widget buildLyricsEditorRow(
  BuildContext context, {
  required bool first,
  required bool last,
  required bool selected,
  required VoidCallback onTap,
  required Widget Function(BuildContext context, Color ink) content,
}) {
  final scheme = Theme.of(context).colorScheme;
  if (context.isMornye && isDesktopPlatform) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? scheme.onSurface.withValues(alpha: 0.08) : null,
          borderRadius: selected ? BorderRadius.circular(5) : null,
          border: selected || last
              ? null
              : Border(bottom: BorderSide(color: desktopPlainRule(scheme))),
        ),
        child: content(context, scheme.onSurface),
      ),
    );
  }
  final outer = Radius.circular(context.tokens.radiusCard);
  final inner = Radius.circular(context.tokens.radiusThumb);
  final rest = RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(
      top: first ? outer : inner,
      bottom: last ? outer : inner,
    ),
  );
  final chosen = RoundedRectangleBorder(borderRadius: BorderRadius.all(outer));
  if (materialRefreshedLayout(context)) {
    return SelectedRowMorph(
      selected: selected,
      restShape: rest,
      selectedShape: chosen,
      restColor: scheme.surfaceContainerHighest,
      selectedColor: scheme.secondaryContainer,
      onTap: onTap,
      pressable: false,
      builder: (context, selection) => content(
        context,
        Color.lerp(scheme.onSurface, scheme.onSecondaryContainer, selection)!,
      ),
    );
  }
  return Material(
    color: selected
        ? scheme.secondaryContainer
        : context.isMornye
        ? MornyeTheme.controlFill(context)
        : scheme.surfaceContainerHighest,
    shape: selected ? chosen : rest,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: content(
        context,
        selected ? scheme.onSecondaryContainer : scheme.onSurface,
      ),
    ),
  );
}

/// Lyrics and translation share a sheet. Each editor places Cancel and Save
/// alongside its own timing tools or track warning. [mayLeave] asks before a
/// change is lost; as a page, the sheet asks it on every way out.
Widget buildLyricsEditorFrame(
  BuildContext context, {
  required GlobalKey<ScaffoldMessengerState> messengerKey,
  required String title,
  required String? subtitle,
  required Widget lines,
  required Widget Function(List<Widget> actions) footer,
  required bool dirty,
  required bool saving,
  required Future<bool> Function() mayLeave,
  required Key saveKey,
  required VoidCallback? onSave,
}) {
  final mornye = context.isMornye;
  final desktop = mornye && isDesktopPlatform;
  final l10n = context.l10n;
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final scope = SheetPageScope.of(context);
  if (scope != null && sheetPageOnShow(context)) {
    scope.leaves = dirty || saving ? mayLeave : null;
  }
  Future<void> leave() async {
    if (scope != null) {
      scope.depth == 0 ? scope.pages.dismiss() : scope.pages.back();
    } else if (await mayLeave() && context.mounted) {
      Navigator.of(context).pop(false);
    }
  }

  final close = saving ? null : leave;
  final save = dirty && !saving ? onSave : null;
  final heading = Column(
    crossAxisAlignment: desktop
        ? CrossAxisAlignment.stretch
        : CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: desktop
            ? theme.textTheme.bodyMedium?.copyWith(
                fontSize: 15,
                height: 19 / 15,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              )
            : theme.textTheme.titleLarge,
      ),
      if (subtitle != null) ...[
        if (desktop) const SizedBox(height: 2),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: desktop ? 12 : null,
            height: desktop ? 15 / 12 : null,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    ],
  );
  final closeButton = AppIconButton(
    tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
    onPressed: close,
    icon: const AppIcon.adaptive(Icons.close),
  );
  final header = scope != null
      ? Column(
          children: [
            const AppSheetHandle(),
            SheetPageHeader(
              title: title,
              subtitle: subtitle,
              trailing:
                  scope.depth == 0 &&
                      SheetPageFrame.of(context) == SheetPageForm.sheet
                  ? closeButton
                  : null,
            ),
          ],
        )
      : Padding(
          padding: desktop
              ? const EdgeInsets.fromLTRB(24, 22, 24, 12)
              : const EdgeInsetsDirectional.fromSTEB(24, 20, 12, 12),
          child: desktop
              ? heading
              : Row(
                  children: [
                    Expanded(child: heading),
                    closeButton,
                  ],
                ),
        );
  final actions = <Widget>[
    if (desktop) ...[
      DesktopPushButton(label: l10n.dialogCancel, onPressed: close),
      const SizedBox(width: 12),
      DesktopPushButton(
        key: saveKey,
        label: l10n.dialogSave,
        accent: true,
        busy: saving,
        onPressed: save,
      ),
    ] else ...[
      // Long words or large text put Save on a line of its own.
      Expanded(
        child: OverflowBar(
          alignment: MainAxisAlignment.end,
          overflowAlignment: OverflowBarAlignment.end,
          spacing: 8,
          overflowSpacing: 8,
          children: [
            if (mornye)
              AppActionButton(
                outlined: true,
                glass: false,
                onPressed: close,
                icon: const SizedBox.shrink(),
                label: Text(l10n.dialogCancel),
              )
            else
              ExpressiveButton(
                text: true,
                onPressed: close,
                child: Text(l10n.dialogCancel),
              ),
            AppActionButton(
              key: saveKey,
              onPressed: save,
              icon: saving
                  ? SizedBox.square(
                      dimension: 18,
                      child: AppLoadingIndicator(
                        size: 18,
                        color: scheme.onPrimary,
                      ),
                    )
                  : const AppIcon(Icons.check),
              label: Text(l10n.dialogSave),
            ),
          ],
        ),
      ),
    ],
  ];
  final body = AppScaffoldMessenger(
    key: messengerKey,
    child: Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      body: Column(
        children: [
          header,
          Expanded(child: lines),
          footer(actions),
        ],
      ),
    ),
  );
  // Keep keyboard animation frames from rebuilding the line list.
  final sized = isDesktopPlatform
      ? body
      : SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.92,
          child: Builder(
            builder: (context) => Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: body,
            ),
          ),
        );
  if (scope != null) return sized;
  return PopScope(
    canPop: !dirty && !saving,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(leave());
    },
    child: sized,
  );
}
