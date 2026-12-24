import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart'
    show DesktopPushButton;
import 'package:mornye/widgets/expressive_button.dart';

/// Lyrics and translation share a sheet. Each editor places Cancel and Save
/// alongside its own timing tools or track warning.
Widget buildLyricsEditorFrame(
  BuildContext context, {
  required GlobalKey<ScaffoldMessengerState> messengerKey,
  required String title,
  required String? subtitle,
  required Widget lines,
  required Widget Function(List<Widget> actions) footer,
  required bool dirty,
  required bool saving,
  required Future<void> Function() onClose,
  required Key saveKey,
  required VoidCallback? onSave,
}) {
  final mornye = context.isMornye;
  final desktop = mornye && isDesktopPlatform;
  final l10n = context.l10n;
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final close = saving ? null : onClose;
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
  final header = Padding(
    padding: desktop
        ? const EdgeInsets.fromLTRB(24, 22, 24, 12)
        : const EdgeInsetsDirectional.fromSTEB(24, 20, 12, 12),
    child: desktop
        ? heading
        : Row(
            children: [
              Expanded(child: heading),
              AppIconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: close,
                icon: const AppIcon.adaptive(Icons.close),
              ),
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
      const SizedBox(width: 8),
      AppActionButton(
        key: saveKey,
        onPressed: save,
        icon: saving
            ? SizedBox.square(
                dimension: 18,
                child: AppLoadingIndicator(size: 18, color: scheme.onPrimary),
              )
            : const AppIcon(Icons.check),
        label: Text(l10n.dialogSave),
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
  return PopScope(
    canPop: !dirty && !saving,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(onClose());
    },
    // Keep keyboard animation frames from rebuilding the line list.
    child: isDesktopPlatform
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
          ),
  );
}
