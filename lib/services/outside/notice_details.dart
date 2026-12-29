import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:mornye/services/notification_link.dart';
import 'package:mornye/services/outside/notice.dart';

/// The rows of buttons a notice can have. Apple's systems want to know them
/// before the first notice.
const _rows = [
  [NoticeButton.play, NoticeButton.open],
  [NoticeButton.play, NoticeButton.download],
  [NoticeButton.retry, NoticeButton.play],
  [NoticeButton.retry],
  [NoticeButton.download, NoticeButton.skip],
  [NoticeButton.install, NoticeButton.later],
];

String _rowId(Iterable<NoticeButton> buttons) =>
    buttons.map((button) => button.name).join('-');

List<DarwinNotificationCategory> noticeCategories(
  String Function(NoticeButton button) title,
) => [
  for (final row in _rows)
    DarwinNotificationCategory(
      _rowId(row),
      actions: [
        for (final button in row)
          DarwinNotificationAction.plain(
            button.name,
            title(button),
            options: {
              if (button.opens) DarwinNotificationActionOption.foreground,
            },
          ),
      ],
    ),
];

/// How the systems other than Android show [notice]: [badge] is a small
/// picture beside the words, [poster] a wide one with them.
NotificationDetails noticeDetails(
  Notice notice, {
  String? badge,
  String? poster,
}) {
  final link = NotificationLink.parse(notice.link);
  final buttons = link == null
      ? const <NoticeButton, String>{}
      : notice.buttons;
  final picture = poster ?? badge;
  final apple = DarwinNotificationDetails(
    presentAlert: true,
    presentBadge: notice.badge,
    presentSound: notice.sound,
    subtitle: notice.header.isEmpty ? null : notice.header,
    threadIdentifier: notice.channel.id,
    categoryIdentifier: buttons.isEmpty ? null : _rowId(buttons.keys),
    attachments: [if (picture != null) DarwinNotificationAttachment(picture)],
  );
  return NotificationDetails(
    iOS: apple,
    macOS: apple,
    windows: WindowsNotificationDetails(
      subtitle: notice.header.isEmpty ? null : notice.header,
      images: [
        if (badge != null)
          WindowsImage(
            Uri.file(badge, windows: true),
            altText: notice.title,
            placement: WindowsImagePlacement.appLogoOverride,
          ),
        if (poster != null)
          WindowsImage(
            Uri.file(poster, windows: true),
            altText: notice.title,
            placement: WindowsImagePlacement.hero,
          ),
      ],
      actions: [
        for (final MapEntry(key: button, value: title) in buttons.entries)
          WindowsAction(
            content: title,
            arguments: link!.pressed(button.name).encode(),
          ),
      ],
    ),
    linux: LinuxNotificationDetails(
      icon: badge == null ? null : FilePathLinuxIcon(badge),
      actions: [
        for (final MapEntry(key: button, value: title) in buttons.entries)
          LinuxNotificationAction(key: button.name, label: title),
      ],
    ),
  );
}
