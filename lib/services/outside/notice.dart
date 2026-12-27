/// The Android channels the app's notices go to.
enum NoticeChannel {
  downloads('download_progress'),
  alerts('download_alerts_v1'),
  libraryScan('library_scan'),
  libraryActions('library_actions'),
  newEpisodes('new_episodes'),
  versions('app_updates');

  const NoticeChannel(this.id);

  final String id;
}

/// The sign of a notice that has no cover to show.
enum NoticeMark { app, folder, laptop, phone, music, done, pause }

enum NoticeButton {
  play,
  open,
  retry,
  download,
  install,

  /// Never tell of this version again.
  skip(opens: false),

  /// Only takes the notice away.
  later(opens: false);

  const NoticeButton({this.opens = true});

  /// Whether it brings the app to the front.
  final bool opens;
}

/// Something that has happened, told outside the app. Every kind goes
/// through here, so that they share one look (NotificationService).
class Notice {
  const Notice({
    required this.id,
    required this.channel,
    required this.title,
    this.text = '',
    this.header = '',
    this.link = '',
    this.lines = const [],
    this.covers = const [],
    this.squareCovers = false,
    this.picture = false,
    this.mark = NoticeMark.app,
    this.version,
    this.buttons = const {},
    this.sound = false,
    this.badge = false,
  });

  final int id;
  final NoticeChannel channel;
  final String title;
  final String text;

  /// A few words beside the app's name.
  final String header;

  /// What a tap opens: a NotificationLink or VerificationNotification.
  final String link;

  /// Shown below the title once the notice is opened up.
  final List<String> lines;

  /// Files or URLs, the most important first.
  final List<String> covers;

  /// Shows and books keep the square their covers are made for.
  final bool squareCovers;

  /// Whether the covers also fill a picture below the words.
  final bool picture;
  final NoticeMark mark;

  /// Shown as the notice's sign, in the app's color.
  final String? version;

  /// The buttons with their titles, in order.
  final Map<NoticeButton, String> buttons;
  final bool sound;
  final bool badge;

  Map<String, Object?> toNative() => {
    'id': id,
    'channel': channel.id,
    'title': title,
    'text': text,
    'header': header,
    'link': link,
    'lines': lines,
    'covers': covers,
    'square': squareCovers,
    'picture': picture,
    'mark': version == null ? mark.name : 'version:$version',
    'buttons': [
      for (final MapEntry(key: button, value: title) in buttons.entries)
        {'id': button.name, 'title': title, 'opens': button.opens},
    ],
  };
}

/// Where a piece of group work stands: [done] of [total] songs, and the
/// [cover] of the one it is at.
typedef WorkStep = ({String cover, int done, int total});

/// One song of a run of downloads, as the progress outside the app draws it.
typedef RunSong = ({
  String title,
  String artist,
  String album,
  String cover,
  RunSongState state,
});

enum RunSongState { done, failed, now, waiting }

extension RunSongValues on RunSong {
  Map<String, String> toNative() => {
    'title': title,
    'artist': artist,
    'album': album,
    'cover': cover,
    'state': state.name,
  };
}
