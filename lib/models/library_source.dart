/// The part of the Library a list reads, as one value every Library query
/// takes: null for every source, [onDevice], [downloaded], [local], or
/// [folder] for one Library folder.
abstract final class LibrarySource {
  /// Everything but the songs in network folders.
  static const onDevice = 'on-device';

  /// The songs the app downloaded.
  static const downloaded = 'downloaded';

  /// The songs scanned from the Library folders.
  static const local = 'local';

  static const _folder = 'folder:';

  /// The value that reads the Library folder [id] alone.
  static String folder(String id) => '$_folder$id';

  /// The Library folder [source] names, or null when it names none.
  static String? folderId(String? source) =>
      source != null && source.startsWith(_folder)
      ? source.substring(_folder.length)
      : null;

  /// [source] as the queries branch on it. A folder holds scanned songs
  /// only, so it reads as [local] with [folderId] beside it.
  static String? kind(String? source) =>
      folderId(source) != null ? local : source;
}
