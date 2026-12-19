import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/smart_playlist.dart';

/// What the smart playlist screens ask of the Library: which rules exist,
/// whether a set of them can run, what it matches and where it is kept.
abstract interface class SmartPlaylistBackend {
  /// The fields rules can test, each with its operators.
  Future<List<SmartRuleField>> fields();

  /// The rules that cannot run, empty when all can.
  Future<List<SmartRuleIssue>> validate(SmartPlaylistRules rules);

  Future<int> count(SmartPlaylistRules rules);

  /// One page of matching songs as Library song rows.
  Future<QueueLibraryDbPage> page(
    SmartPlaylistRules rules, {
    required int limit,
    QueueLibraryDbCursor? cursor,
  });

  Future<List<SmartPlaylist>> playlists();

  /// Saves a new playlist (empty id) or an edited one and returns it as kept.
  Future<SmartPlaylist> save(SmartPlaylist playlist);

  Future<void> delete(String id);
}

/// Null until the Library offers rules: the screens then hide every way in.
final smartPlaylistBackendProvider = Provider<SmartPlaylistBackend?>(
  (ref) => null,
);

final smartPlaylistFieldsProvider =
    FutureProvider.autoDispose<List<SmartRuleField>>((ref) async {
      final backend = ref.watch(smartPlaylistBackendProvider);
      return backend == null ? const [] : backend.fields();
    });

final smartPlaylistsProvider = FutureProvider.autoDispose<List<SmartPlaylist>>((
  ref,
) async {
  final backend = ref.watch(smartPlaylistBackendProvider);
  return backend == null ? const [] : backend.playlists();
});

/// What a set of rules matches: [count] is null while a rule has an issue.
typedef SmartPlaylistPreview = ({int? count, List<SmartRuleIssue> issues});

final smartPlaylistPreviewProvider = FutureProvider.autoDispose
    .family<SmartPlaylistPreview, SmartPlaylistRules>((ref, rules) async {
      final backend = ref.watch(smartPlaylistBackendProvider);
      if (backend == null || rules.rules.isEmpty) {
        return (count: null, issues: const <SmartRuleIssue>[]);
      }
      final issues = await backend.validate(rules);
      if (issues.isNotEmpty) return (count: null, issues: issues);
      return (count: await backend.count(rules), issues: issues);
    });
