/// An album, or a song on its own, that was played lately. The cover is that
/// of its song in [source], and the [id] is what a media browser plays.
typedef RecentMusic = ({
  String id,
  bool album,
  String title,
  String artist,
  String source,
  String? cover,
});
