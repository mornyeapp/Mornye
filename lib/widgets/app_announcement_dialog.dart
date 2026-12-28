import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/desktop_alert_panel.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/picture_sheet/news_picture.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// The messages of the server, one after the other in the same sheet, each
/// with the buttons it brings.
class AppAnnouncementDialog extends StatefulWidget {
  const AppAnnouncementDialog({
    super.key,
    required this.announcements,
    required this.onDismiss,
    this.pages = const {},
  }) : assert(announcements.length > 0);

  final List<RemoteAnnouncement> announcements;

  /// Called for each message the person is done with.
  final ValueChanged<RemoteAnnouncement> onDismiss;

  /// The pages a button can open, by the name the server uses.
  final Map<String, VoidCallback> pages;

  @override
  State<AppAnnouncementDialog> createState() => _AppAnnouncementDialogState();
}

class _AppAnnouncementDialogState extends State<AppAnnouncementDialog> {
  final _scroll = ScrollController();
  int _index = 0;

  /// Runs while a message takes the place of the one before, so that a second
  /// tap on the button does not close one nobody has read.
  Timer? _turning;

  /// Shown in the dialog, as a page message would sit behind it.
  bool _openFailed = false;

  RemoteAnnouncement get _message => widget.announcements[_index];
  bool get _isLast => _index == widget.announcements.length - 1;

  @override
  void dispose() {
    _turning?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _finish() {
    widget.onDismiss(_message);
    if (_isLast) {
      Navigator.pop(context);
      return;
    }
    _turning = Timer(const Duration(milliseconds: 400), () => _turning = null);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _index++;
      _openFailed = false;
    });
  }

  Future<void> _press(AnnouncementButton button) async {
    if (_turning != null) return;
    if (button.closes) return _finish();

    // A page of the app would open behind the sheet. The messages after this
    // one wait for the next start.
    if (widget.pages[button.page] case final open?) {
      widget.onDismiss(_message);
      Navigator.pop(context);
      open();
      return;
    }

    final message = _message;
    bool launched;
    try {
      launched = await launchUrl(
        Uri.parse(button.url!),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      launched = false;
    }
    if (!mounted || message != _message) return;
    if (launched && !button.keepsOpen) return _finish();
    setState(() => _openFailed = !launched);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final message = _message;
    final isUrgent = message.isUrgent;
    // Neither the scrim nor the back button closes it, only its buttons do.
    final buttons = message.buttonsWhere(
      widget.pages.containsKey,
      stuck: _openFailed,
    );

    if (materialRefreshedLayout(context)) {
      return PictureSheet(
        picture: NewsPicture(urgent: isUrgent, icon: message.icon),
        pictureId: message.id,
        canClose: false,
        words: SheetWords(
          id: message.id,
          title: message.title,
          text: message.message,
          notice: _openFailed ? l10n.announcementUnableToOpenLink : null,
          scroll: _scroll,
          actions: [
            for (final (i, button) in buttons.indexed)
              SheetAction(
                _label(button, alone: buttons.length == 1),
                () => _press(button),
                tone: switch (_look(buttons, i)) {
                  AnnouncementButtonLook.main => SheetActionTone.main,
                  AnnouncementButtonLook.soft => SheetActionTone.tonal,
                  AnnouncementButtonLook.text => SheetActionTone.quiet,
                },
              ),
          ],
        ),
      );
    }

    final colorScheme = Theme.of(context).colorScheme;
    final desktop = isDesktopPlatform && context.isMornye;
    final icon = AppIcon.adaptive(
      newsIcon(message.icon, urgent: isUrgent),
      size: desktop ? 32 : null,
      color: isUrgent ? colorScheme.error : colorScheme.primary,
    );
    final text = Theme.of(context).textTheme;
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: 260,
            maxWidth: desktop ? double.infinity : 480,
          ),
          child: SingleChildScrollView(
            controller: _scroll,
            child: Text(
              message.message,
              style: desktop
                  ? text.bodySmall?.copyWith(
                      fontSize: 12,
                      height: 1.4,
                      color: colorScheme.onSurface,
                    )
                  : text.bodyMedium?.copyWith(height: 1.45),
            ),
          ),
        ),
        if (_openFailed) ...[
          const SizedBox(height: 12),
          PromptNotice(l10n.announcementUnableToOpenLink),
        ],
      ],
    );

    // A Mornye computer shows an alert panel: push buttons at the bottom
    // right, the leading one last, instead of an X in the corner.
    if (desktop) {
      return PopScope(
        canPop: false,
        child: DesktopAlertPanel(
          icon: icon,
          title: message.title,
          body: body,
          actions: [
            for (final (i, button) in buttons.indexed.toList().reversed)
              DesktopPushButton(
                label: _label(button),
                accent: _look(buttons, i) == AnnouncementButtonLook.main,
                onPressed: () => _press(button),
              ),
          ],
        ),
      );
    }

    // The X stands for a closing button without words of its own.
    final cross = buttons
        .where((button) => button.closes && button.label == null)
        .firstOrNull;
    final close = cross == null
        ? null
        : AppIconButton(
            icon: const AppIcon.adaptive(Icons.close_rounded),
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => _press(cross),
          );
    // Mornye sets the sign and the X above the title, which gets the whole
    // width to itself.
    final signAbove = context.isMornye;
    return PopScope(
      canPop: false,
      child: AppAlertDialog(
        icon: signAbove
            ? Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [icon, ?close],
              )
            : null,
        title: signAbove
            ? Text(message.title)
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  icon,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(message.title),
                    ),
                  ),
                  ?close,
                ],
              ),
        content: body,
        // The confirming action comes last here.
        actions: [
          for (final (i, button) in buttons.indexed.toList().reversed)
            if (button != cross)
              AppDialogAction(
                filled: _look(buttons, i) == AnnouncementButtonLook.main,
                outlined: _look(buttons, i) == AnnouncementButtonLook.soft,
                onPressed: () => _press(button),
                child: Text(_label(button)),
              ),
        ],
      ),
    );
  }

  /// The server's words, or the app's own for a closing button without any.
  /// The one button of the last message says it was read.
  String _label(AnnouncementButton button, {bool alone = false}) {
    final l10n = context.l10n;
    if (button.label case final label?) return label;
    if (!_isLast) return l10n.setupNext;
    return alone ? l10n.announcementGotIt : l10n.dialogClose;
  }

  /// The first button leads unless the server says otherwise, and only one
  /// does.
  AnnouncementButtonLook _look(List<AnnouncementButton> buttons, int index) {
    final look =
        buttons[index].look ??
        (index == 0
            ? AnnouncementButtonLook.main
            : AnnouncementButtonLook.text);
    final led = [
      for (var i = 0; i < index; i++) _look(buttons, i),
    ].contains(AnnouncementButtonLook.main);
    return led && look == AnnouncementButtonLook.main
        ? AnnouncementButtonLook.soft
        : look;
  }
}

Future<void> showAppAnnouncementDialog(
  BuildContext context, {
  required List<RemoteAnnouncement> announcements,
  required ValueChanged<RemoteAnnouncement> onDismiss,
  Map<String, VoidCallback> pages = const {},
}) {
  Widget dialog(BuildContext _) => AppAnnouncementDialog(
    announcements: announcements,
    onDismiss: onDismiss,
    pages: pages,
  );
  return materialRefreshedLayout(context)
      ? showPictureSheet<void>(
          context: context,
          dismissible: false,
          builder: dialog,
        )
      : showAppDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: dialog,
        );
}
