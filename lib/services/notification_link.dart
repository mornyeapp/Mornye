import 'dart:convert';

enum NotificationPage {
  downloads,
  episodes,

  /// The Library, after a scan has found songs.
  library,

  /// The notice of a new version.
  update,

  /// The lock screens to choose from, after the one in use was held.
  lockLook;

  static NotificationPage? parse(Object? id) {
    for (final page in values) {
      if (page.name == id) return page;
    }
    return null;
  }
}

/// Where a tapped notification leads, carried as its payload.
class NotificationLink {
  const NotificationLink(
    this.page, {
    this.feedUrl,
    this.episode,
    this.count = 0,
    this.version,
    this.button = '',
  });

  final NotificationPage page;

  /// The show with new episodes; null when several shows have them.
  final String? feedUrl;

  /// The id of the new episode, when it is only one.
  final String? episode;

  /// How many of the newest songs it is about.
  final int count;

  /// The version an update notice is about.
  final String? version;

  /// The NoticeButton that was pressed; empty for the notice itself.
  final String button;

  NotificationLink pressed(String button) => NotificationLink(
    page,
    feedUrl: feedUrl,
    episode: episode,
    count: count,
    version: version,
    button: button,
  );

  String encode() => jsonEncode({
    'kind': 'page',
    'page': page.name,
    if (feedUrl != null) 'feed': feedUrl,
    if (episode != null) 'episode': episode,
    if (count > 0) 'count': count,
    if (version != null) 'version': version,
    if (button.isNotEmpty) 'button': button,
  });

  static NotificationLink? parse(String? payload) {
    if (payload == null) return null;
    try {
      final value = jsonDecode(payload);
      if (value is! Map || value['kind'] != 'page') return null;
      final page = NotificationPage.parse(value['page']);
      if (page == null) return null;
      String? text(String key) => switch (value[key]) {
        final String text when text.isNotEmpty => text,
        _ => null,
      };
      final count = value['count'];
      return NotificationLink(
        page,
        feedUrl: text('feed'),
        episode: text('episode'),
        count: count is int ? count : 0,
        version: text('version'),
        button: text('button') ?? '',
      );
    } on FormatException {
      return null;
    }
  }
}
