import 'dart:convert';

enum NotificationPage {
  downloads,
  episodes;

  static NotificationPage? parse(Object? id) {
    for (final page in values) {
      if (page.name == id) return page;
    }
    return null;
  }
}

/// Where a tapped notification leads, carried as its payload.
class NotificationLink {
  const NotificationLink(this.page, {this.feedUrl});

  final NotificationPage page;

  /// The show with new episodes; null when several shows have them.
  final String? feedUrl;

  String encode() => jsonEncode({
    'kind': 'page',
    'page': page.name,
    if (feedUrl != null) 'feed': feedUrl,
  });

  static NotificationLink? parse(String? payload) {
    if (payload == null) return null;
    try {
      final value = jsonDecode(payload);
      if (value is! Map || value['kind'] != 'page') return null;
      final page = NotificationPage.parse(value['page']);
      final feed = value['feed'];
      return page == null
          ? null
          : NotificationLink(page, feedUrl: feed is String ? feed : null);
    } on FormatException {
      return null;
    }
  }
}
