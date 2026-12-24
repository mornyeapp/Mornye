import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';

/// How the end of the first run hands over to Home. Home is built while the
/// last picture of the first run still covers it.
enum HomeFirstRun { none, covered, open }

class HomeFirstRunNotifier extends Notifier<HomeFirstRun> {
  @override
  HomeFirstRun build() => HomeFirstRun.none;

  /// The app is about to be built under the last picture.
  void cover() => state = HomeFirstRun.covered;

  /// The picture starts to open, or gives up later than the app closed.
  void open() {
    if (ref.mounted && state == HomeFirstRun.covered) {
      state = HomeFirstRun.open;
    }
  }

  /// Home took over, or the first run did not end after all.
  void clear() => state = HomeFirstRun.none;
}

final homeFirstRunProvider =
    NotifierProvider<HomeFirstRunNotifier, HomeFirstRun>(
      HomeFirstRunNotifier.new,
    );

/// What was played in this session while Home had nothing to show, oldest
/// first. The first Home keeps a place for each.
class HomeFirstPlaysNotifier extends Notifier<List<MediaItem>> {
  /// As many as the first Home has places.
  static const _limit = 9;

  @override
  List<MediaItem> build() {
    ref.listen(currentMediaItemProvider, (_, next) {
      final item = next.value;
      if (item == null ||
          state.length == _limit ||
          state.any((play) => play.id == item.id)) {
        return;
      }
      state = [...state, item];
    });
    return [?ref.read(currentMediaItemProvider).value];
  }
}

final homeFirstPlaysProvider =
    NotifierProvider<HomeFirstPlaysNotifier, List<MediaItem>>(
      HomeFirstPlaysNotifier.new,
    );
