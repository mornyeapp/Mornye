/// A selection action's name in the person's order of the selection bar's
/// buttons, in the order the app ships. Settings store the names, so
/// renaming a value drops it from saved orders.
enum SelectionActionId {
  play,
  playNext,
  addToQueue,
  addToPlaylist,
  download,
  saveOffline,
  upload,
  transferToDevice,

  /// Mornye Link: this phone's songs to the paired computer.
  linkSend,

  /// Mornye Link: the paired computer's songs to this phone.
  linkSave,

  /// Mornye Link: the songs downloaded by the host that runs downloads.
  linkDownload,
  hiResCheck,

  /// The selected songs whose file is gone, found online once more.
  downloadAgain,
  flacUpgrade,

  /// One artist, album, genre and so on typed for every selected song.
  editDetails,
  findLyrics,
  reEnrich,
  convert,
  replayGain,
  removeReplayGain,

  /// Out of a playlist, Loved or the Wishlist; the files stay.
  removeFromList,
  delete,

  /// A podcast's downloaded episodes. Its bar never has a More, so the
  /// person never places it.
  removeDownload;

  /// Whether the person places it in the editor: the actions of the bars
  /// that can have a More.
  bool get placed => this != removeDownload;
}
