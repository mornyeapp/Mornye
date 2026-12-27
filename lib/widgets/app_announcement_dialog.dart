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

class AppAnnouncementDialog extends StatefulWidget {
  final RemoteAnnouncement announcement;
  final VoidCallback onDismiss;

  const AppAnnouncementDialog({
    super.key,
    required this.announcement,
    required this.onDismiss,
  });

  @override
  State<AppAnnouncementDialog> createState() => _AppAnnouncementDialogState();
}

class _AppAnnouncementDialogState extends State<AppAnnouncementDialog> {
  RemoteAnnouncement get announcement => widget.announcement;

  /// Shown in the dialog, as a page message would sit behind it.
  bool _openFailed = false;

  void _close(BuildContext context) {
    widget.onDismiss();
    Navigator.pop(context);
  }

  Future<void> _openCta(BuildContext context) async {
    final ctaUrl = announcement.ctaUrl;
    if (ctaUrl == null || ctaUrl.isEmpty) {
      setState(() => _openFailed = true);
      return;
    }

    final uri = Uri.tryParse(ctaUrl);
    if (uri == null) {
      setState(() => _openFailed = true);
      return;
    }

    bool launched;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }
    if (!context.mounted) return;
    if (!launched) {
      setState(() => _openFailed = true);
      return;
    }

    widget.onDismiss();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isUrgent = announcement.priority.toLowerCase() == 'high';
    final notice = _openFailed
        ? PromptNotice(context.l10n.announcementUnableToOpenLink)
        : null;
    Widget withNotice(Widget message) => notice == null
        ? message
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [message, const SizedBox(height: 12), notice],
          );

    // The notice can only be closed through an explicit affordance: never by
    // tapping the scrim or the system back button (handled by the barrier and
    // PopScope below). Always keep at least one way out (the X). A
    // non-dismissible announcement may omit the X only when it carries a CTA,
    // so the user can never get permanently trapped.
    final showCloseButton = announcement.dismissible || !announcement.hasCta;

    if (materialRefreshedLayout(context)) {
      final l10n = context.l10n;
      final link = announcement.hasCta ? announcement.ctaLabel! : null;
      // What an urgent one asks for comes first, else reading it is enough.
      final linkLeads = link != null && (isUrgent || !showCloseButton);
      return PictureSheet(
        picture: NewsPicture(urgent: isUrgent),
        canClose: false,
        words: SheetWords(
          id: announcement.id,
          title: announcement.title,
          text: announcement.message,
          notice: _openFailed ? l10n.announcementUnableToOpenLink : null,
          actions: [
            if (linkLeads) SheetAction(link, () => _openCta(context)),
            if (showCloseButton)
              linkLeads
                  ? SheetAction.quiet(l10n.dialogClose, () => _close(context))
                  : SheetAction(l10n.announcementGotIt, () => _close(context)),
            if (link != null && !linkLeads)
              SheetAction.quiet(link, () => _openCta(context)),
          ],
        ),
      );
    }

    // A Mornye computer shows an alert panel: Close and the link as push
    // buttons at the bottom right instead of an X in the corner.
    if (isDesktopPlatform && context.isMornye) {
      return PopScope(
        canPop: false,
        child: DesktopAlertPanel(
          icon: AppIcon.adaptive(
            isUrgent ? Icons.priority_high_rounded : Icons.campaign_rounded,
            size: 32,
            color: isUrgent ? colorScheme.error : colorScheme.primary,
          ),
          title: announcement.title,
          body: withNotice(
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(
                child: Text(
                  announcement.message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    height: 1.4,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
          actions: [
            if (showCloseButton)
              DesktopPushButton(
                label: MaterialLocalizations.of(context).closeButtonLabel,
                accent: !announcement.hasCta,
                onPressed: () => _close(context),
              ),
            if (announcement.hasCta)
              DesktopPushButton(
                accent: true,
                label: announcement.ctaLabel!,
                onPressed: () => _openCta(context),
              ),
          ],
        ),
      );
    }

    final actions = <Widget>[
      if (announcement.hasCta)
        AppDialogAction(
          filled: true,
          onPressed: () => _openCta(context),
          child: Text(announcement.ctaLabel!),
        ),
    ];
    final message = ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 260, maxWidth: 480),
      child: SingleChildScrollView(
        child: Text(
          announcement.message,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.45),
        ),
      ),
    );

    return PopScope(
      canPop: false,
      child: AppAlertDialog(
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon.adaptive(
              isUrgent ? Icons.priority_high_rounded : Icons.campaign_rounded,
              color: isUrgent ? colorScheme.error : colorScheme.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(announcement.title),
              ),
            ),
            if (showCloseButton)
              AppIconButton(
                icon: const AppIcon.adaptive(Icons.close_rounded),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () => _close(context),
              ),
          ],
        ),
        content: withNotice(message),
        actions: actions,
      ),
    );
  }
}

Future<void> showAppAnnouncementDialog(
  BuildContext context, {
  required RemoteAnnouncement announcement,
  required VoidCallback onDismiss,
}) {
  if (materialRefreshedLayout(context)) {
    return showPictureSheet<void>(
      context: context,
      dismissible: false,
      builder: (context) => AppAnnouncementDialog(
        announcement: announcement,
        onDismiss: onDismiss,
      ),
    );
  }
  return showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) =>
        AppAnnouncementDialog(announcement: announcement, onDismiss: onDismiss),
  );
}
