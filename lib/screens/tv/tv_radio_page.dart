import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/screens/radio/radio_screen.dart';
import 'package:mornye/screens/radio_tab.dart';
import 'package:mornye/screens/tv/tv_radio_spoken.dart';
import 'package:mornye/screens/tv/tv_radio_tuner.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/radio/radio_services.dart';
import 'package:mornye/widgets/tv/tv_controls.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv/tv_room_shell.dart';

/// Radio on a television in the Material style: a tuner for the stations,
/// and the podcasts and audiobooks as rows.
class TvRadioPage extends StatefulWidget {
  const TvRadioPage({super.key});

  @override
  State<TvRadioPage> createState() => _TvRadioPageState();
}

class _TvRadioPageState extends State<TvRadioPage> {
  /// A page still reading after this leaves the remote on the tabs.
  static const _patience = Duration(milliseconds: 500);

  /// Passed over at first, or a remote with nowhere to go would settle here
  /// while the page is still reading.
  final _tabs = FocusNode(debugLabel: 'TV radio tabs', skipTraversal: true);
  final _content = FocusNode(debugLabel: 'TV radio');

  /// Whether the remote is under the tabs, where Back leads up to them.
  final _inside = ValueNotifier(false);
  Timer? _wait;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    radioTabPage.addListener(_show);
    _wait = Timer(_patience, () {
      _tabs.skipTraversal = false;
      if (_content.context == null) setState(() => _slow = true);
    });
  }

  void _show() => setState(() {});

  void _toTabs() => _tabs
    ..skipTraversal = false
    ..requestFocus();

  @override
  void dispose() {
    _wait?.cancel();
    radioTabPage.removeListener(_show);
    _tabs.dispose();
    _content.dispose();
    _inside.dispose();
    super.dispose();
  }

  KeyEventResult _onTabsKey(FocusNode node, KeyEvent event) {
    final enters =
        event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.select ||
        event.logicalKey == LogicalKeyboardKey.enter;
    if (event is KeyUpEvent || !enters) return KeyEventResult.ignored;
    if (event is KeyDownEvent && _content.context != null) {
      _content.requestFocus();
    }
    return KeyEventResult.handled;
  }

  KeyEventResult _onContentKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.ignored;
    }
    _toTabs();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final page = radioTabPage.value;
    final fade = tvFade(context);
    return ValueListenableBuilder(
      valueListenable: _inside,
      builder: (context, inside, child) => PopScope(
        canPop: !inside,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _toTabs();
        },
        child: child!,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_slow) TvEntry(node: _tabs, child: const SizedBox.shrink()),
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onContentKey,
            onFocusChange: (inside) => _inside.value = inside,
            child: TweenAnimationBuilder(
              key: ValueKey(page),
              tween: Tween(begin: 0.0, end: 1.0),
              duration: fade.duration,
              curve: fade.curve,
              builder: (context, shown, child) =>
                  Opacity(opacity: shown.clamp(0, 1), child: child),
              child: switch (page) {
                RadioTabPage.stations => _TvStations(focusNode: _content),
                RadioTabPage.podcasts => TvPodcasts(focusNode: _content),
                RadioTabPage.audiobooks => TvAudiobooks(focusNode: _content),
              },
            ),
          ),
          Positioned(
            left: 14,
            top: 26,
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: _onTabsKey,
              child: TvTabs(
                focusNode: _tabs,
                labels: [l10n.navRadio, l10n.podcastTitle, l10n.audiobookTitle],
                selected: page.index,
                onSelected: (index) =>
                    radioTabPage.value = RadioTabPage.values[index],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The saved stations, those played lately and the popular ones on one dial.
class _TvStations extends ConsumerWidget {
  const _TvStations({required this.focusNode});

  static const _most = 40;

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final (loaded, favorites, recents) = ref.watch(
      radioProvider.select(
        (state) => (state.isLoaded, state.favorites, state.recents),
      ),
    );
    final query = radioPopularQuery(ref.watch(radioPopularCountryCodeProvider));
    final popular = ref.watch(radioSearchProvider(query));
    final ids = <String>{};
    final stations = [
      for (final station in [...favorites, ...recents, ...?popular.value])
        if (ids.length < _most && ids.add(station.id)) station,
    ];
    if (!loaded || stations.isEmpty && popular.isLoading) {
      return const TvRoomTint(
        cover: null,
        child: Center(child: AppLoadingIndicator()),
      );
    }
    void find() => pushPage<void>(context, (_) => const RadioScreen());
    if (stations.isNotEmpty) {
      return TvEntry(
        node: focusNode,
        child: TvRadioTuner(
          stations: stations,
          focusNode: focusNode,
          onFind: find,
        ),
      );
    }
    final failed = popular.hasError;
    return TvEntry(
      node: focusNode,
      child: TvRoomTint(
        cover: null,
        child: TvEmpty(
          icon: radioTabPageIcon(RadioTabPage.stations, mornye: false),
          title: failed
              ? l10n.radioLoadFailed
              : l10n.radioYourStationsEmptyTitle,
          message: failed
              ? radioDirectoryErrorText(context, popular.error)
              : null,
          focusNode: focusNode,
          actions: [
            if (failed)
              (
                icon: Icons.refresh,
                label: l10n.radioTryAgain,
                onPressed: () => ref.invalidate(radioSearchProvider(query)),
              ),
            (icon: Icons.search, label: l10n.radioSearchHint, onPressed: find),
          ],
        ),
      ),
    );
  }
}
