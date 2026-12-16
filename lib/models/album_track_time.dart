enum AlbumTrackTime {
  compact,
  padded,
  hidden;

  String? label(int? seconds) {
    if (this == hidden || seconds == null || seconds <= 0) return null;
    final hours = seconds ~/ 3600;
    final minutes = (seconds ~/ 60 % 60).toString();
    final mm = hours > 0 || this == padded ? minutes.padLeft(2, '0') : minutes;
    final ss = (seconds % 60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
  }
}
