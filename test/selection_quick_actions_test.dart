import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_quick_actions.dart';

typedef _Id = SelectionActionId;

const _colors = ColorScheme.light();

const _icons = <_Id, IconData>{
  _Id.play: Icons.play_arrow,
  _Id.playNext: Icons.playlist_play,
  _Id.addToQueue: Icons.queue_music,
  _Id.addToPlaylist: Icons.playlist_add,
  _Id.download: Icons.download_rounded,
  _Id.saveOffline: Icons.download_for_offline_outlined,
  _Id.upload: Icons.cloud_upload_outlined,
  _Id.linkSend: Icons.computer,
  _Id.linkSave: Icons.phone_android,
  _Id.hiResCheck: Icons.verified_outlined,
  _Id.flacUpgrade: Icons.download_for_offline_outlined,
  _Id.reEnrich: Icons.auto_fix_high_outlined,
  _Id.convert: Icons.swap_horiz,
  _Id.replayGain: Icons.graphic_eq,
  _Id.removeReplayGain: Icons.remove_circle_outline,
  _Id.removeFromList: Icons.remove_circle_outline,
  _Id.delete: Icons.delete_outline,
  _Id.removeDownload: Icons.delete_outline,
};

SelectionActionButton _action(
  _Id id, {
  SelectionActionGroup group = SelectionActionGroup.general,
}) => SelectionActionButton(
  id: id,
  icon: _icons[id]!,
  label: id.name,
  onPressed: () {},
  colorScheme: _colors,
  group: group,
  destructive: id == _Id.delete || id == _Id.removeDownload,
);

SelectionActionButton _file(_Id id) =>
    _action(id, group: SelectionActionGroup.file);

SelectionActionButton _gain(_Id id) =>
    _action(id, group: SelectionActionGroup.replayGain);

/// Library songs as the Library, Search, folders and album pages list
/// them: the playback actions, then the file actions.
List<SelectionActionButton> _librarySongs({
  bool player = true,
  bool extras = false,
}) => [
  if (extras) _action(_Id.saveOffline),
  if (extras) _action(_Id.upload),
  _action(_Id.addToPlaylist),
  if (player) _action(_Id.playNext),
  if (player) _action(_Id.addToQueue),
  if (extras) _action(_Id.linkSend),
  if (extras) _action(_Id.linkSave),
  if (extras) _file(_Id.hiResCheck),
  if (extras) _file(_Id.flacUpgrade),
  _file(_Id.reEnrich),
  _file(_Id.convert),
  _gain(_Id.replayGain),
  _gain(_Id.removeReplayGain),
  _action(_Id.delete),
];

/// A Library playlist, Loved or the Wishlist, as its page lists them.
List<SelectionActionButton> _listPage({
  bool player = true,
  bool wishlist = false,
  bool flac = false,
  bool files = true,
}) => [
  if (flac) _action(_Id.flacUpgrade),
  _action(_Id.play),
  if (player) _action(_Id.playNext),
  if (player) _action(_Id.addToQueue),
  if (wishlist) _action(_Id.download),
  _action(_Id.addToPlaylist),
  _action(_Id.removeFromList),
  if (files) _action(_Id.delete),
];

/// Every bar the phone lays out, by where it shows.
final _collections = <String, List<SelectionActionButton>>{
  'Library songs': _librarySongs(),
  'Library songs with every extra': _librarySongs(extras: true),
  'Library songs, another app plays': _librarySongs(player: false),
  'Library songs, another app plays, extras': _librarySongs(
    player: false,
    extras: true,
  ),
  'Library playlists': [_action(_Id.download), _action(_Id.delete)],
  'a Library playlist page': _listPage(),
  'the Wishlist page': _listPage(wishlist: true, flac: true, files: false),
  'Loved, another app plays': _listPage(player: false),
  'Loved, another app plays, no files': _listPage(player: false, files: false),
  'an album page': [_action(_Id.addToPlaylist), _action(_Id.download)],
  'a playlist page': [_action(_Id.download)],
  'a podcast': [_action(_Id.download), _action(_Id.removeDownload)],
};

/// The bar's rule before the order could be chosen, ranked by icon.
SelectionBarSplit _shipped(List<SelectionActionButton> actions) {
  const ranks = [
    Icons.play_arrow,
    Icons.playlist_play,
    Icons.queue_music,
    Icons.playlist_add,
  ];
  final regular = [
    for (final action in actions)
      if (!action.destructive) action,
  ];
  final destructive = [
    for (final action in actions)
      if (action.destructive) action,
  ];
  if (actions.length <= 4) {
    return (inBar: [...regular, ...destructive], more: const []);
  }
  final ranked = [
    for (final icon in ranks)
      for (final action in regular)
        if (action.icon == icon) action,
  ];
  final inBar = (ranked.isEmpty ? regular : ranked).take(3).toList();
  final rest = [
    for (final action in regular)
      if (!inBar.contains(action)) action,
  ];
  final more = [
    for (final group in SelectionActionGroup.values)
      [
        for (final action in rest)
          if (action.group == group) action,
      ],
    destructive,
  ]..removeWhere((group) => group.isEmpty);
  return (inBar: inBar, more: more);
}

List<String> _names(List<SelectionActionButton> actions) => [
  for (final action in actions) action.label,
];

List<List<String>> _groups(SelectionBarSplit split) => [
  for (final group in split.more) _names(group),
];

void main() {
  group('with nothing saved', () {
    for (final MapEntry(key: name, value: actions) in _collections.entries) {
      test('$name keeps the buttons it ships with', () {
        final split = splitSelectionActions(actions, order: const []);
        final shipped = _shipped(actions);
        expect(_names(split.inBar), _names(shipped.inBar));
        expect(_groups(split), _groups(shipped));
      });
    }

    test('the ranks it ships with are the first actions', () {
      expect(
        splitSelectionActions(
          _librarySongs(),
          order: const [],
        ).inBar.map((action) => action.id),
        [_Id.playNext, _Id.addToQueue, _Id.addToPlaylist],
      );
      expect(
        splitSelectionActions(
          _listPage(),
          order: const [],
        ).inBar.map((action) => action.id),
        [_Id.play, _Id.playNext, _Id.addToQueue],
      );
    });
  });

  group('a saved order', () {
    test('fills the bar with its first actions that apply', () {
      final split = splitSelectionActions(
        _librarySongs(),
        order: [_Id.play.name, _Id.convert.name, _Id.reEnrich.name],
      );
      // Play is not offered, so the next one in the shipped order follows.
      expect(_names(split.inBar), ['convert', 'reEnrich', 'playNext']);
      expect(_groups(split), [
        ['addToQueue', 'addToPlaylist'],
        ['replayGain', 'removeReplayGain'],
        ['delete'],
      ]);
    });

    test('keeps a Delete where it placed it', () {
      final split = splitSelectionActions(
        _librarySongs(),
        order: [_Id.delete.name, _Id.convert.name, _Id.playNext.name],
      );
      expect(_names(split.inBar), ['delete', 'convert', 'playNext']);
      expect(split.inBar.first.destructive, isTrue);
      expect(
        split.more.expand((group) => group).map((action) => action.label),
        isNot(contains('delete')),
      );
    });

    test('sorts More by the order within its groups', () {
      final split = splitSelectionActions(
        _librarySongs(extras: true),
        order: [
          _Id.playNext.name,
          _Id.addToQueue.name,
          _Id.addToPlaylist.name,
          _Id.convert.name,
          _Id.linkSave.name,
          _Id.removeReplayGain.name,
        ],
      );
      expect(_groups(split), [
        ['linkSave', 'saveOffline', 'upload', 'linkSend'],
        ['convert', 'hiResCheck', 'flacUpgrade', 'reEnrich'],
        ['removeReplayGain', 'replayGain'],
        ['delete'],
      ]);
    });

    test('fills three buttons where the shipped rule shows fewer', () {
      final split = splitSelectionActions(
        _librarySongs(player: false),
        order: [for (final id in _Id.values) id.name],
      );
      expect(_names(split.inBar), ['addToPlaylist', 'reEnrich', 'convert']);
      expect(
        _names(
          splitSelectionActions(
            _librarySongs(player: false),
            order: const [],
          ).inBar,
        ),
        ['addToPlaylist'],
      );
    });

    test('leaves a Delete it does not name at the end', () {
      final split = splitSelectionActions(
        [_action(_Id.delete), _action(_Id.play), _action(_Id.download)],
        order: [_Id.download.name],
      );
      expect(_names(split.inBar), ['download', 'play', 'delete']);
    });

    test('sorts a bar with room for every action, Delete too', () {
      expect(
        _names(
          splitSelectionActions(
            [_action(_Id.addToPlaylist), _action(_Id.download)],
            order: [_Id.download.name],
          ).inBar,
        ),
        ['download', 'addToPlaylist'],
      );
      final playlists = splitSelectionActions(
        [_action(_Id.download), _action(_Id.delete)],
        order: [_Id.delete.name, _Id.download.name],
      );
      expect(_names(playlists.inBar), ['delete', 'download']);
      expect(playlists.more, isEmpty);
    });

    test('shows fewer than three actions as they are', () {
      final split = splitSelectionActions(
        [_action(_Id.download)],
        order: [_Id.convert.name, _Id.playNext.name, _Id.reEnrich.name],
      );
      expect(_names(split.inBar), ['download']);
      expect(split.more, isEmpty);
    });
  });

  group('names the order does not know', () {
    test('alone, keep the buttons it ships with', () {
      final split = splitSelectionActions(
        _librarySongs(),
        order: const ['retired', 'alsoGone'],
      );
      final shipped = _shipped(_librarySongs());
      expect(_names(split.inBar), _names(shipped.inBar));
      expect(_groups(split), _groups(shipped));
    });

    test('are skipped, and actions it does not name follow it', () {
      expect(selectionActionOrder(['retired', 'convert', 'convert']), [
        _Id.convert,
        for (final id in _Id.values)
          if (id != _Id.convert) id,
      ]);
      final split = splitSelectionActions(
        _librarySongs(),
        order: const ['retired', 'convert'],
      );
      expect(_names(split.inBar), ['convert', 'playNext', 'addToQueue']);
    });

    test('an action without a name follows every named one', () {
      final unnamed = SelectionActionButton(
        icon: Icons.star,
        label: 'unnamed',
        onPressed: () {},
        colorScheme: _colors,
      );
      final split = splitSelectionActions(
        [unnamed, ..._librarySongs()],
        order: [_Id.convert.name],
      );
      expect(_names(split.inBar), ['convert', 'playNext', 'addToQueue']);
      expect(split.more.first.last.label, 'unnamed');
    });
  });

  test('the saved order goes through backup and restore', () {
    const settings = AppSettings(selectionBarOrder: ['convert', 'playNext']);
    expect(const AppSettings().selectionBarOrder, isEmpty);
    expect(AppSettings.fromJson(settings.toJson()).selectionBarOrder, [
      'convert',
      'playNext',
    ]);
    expect(
      AppSettings.fromJson(const AppSettings().toJson()).selectionBarOrder,
      isEmpty,
    );
  });

  test('every action has a name the editor places, but podcast removal', () {
    expect(
      [
        for (final id in _Id.values)
          if (!id.placed) id,
      ],
      [_Id.removeDownload],
    );
  });
}
