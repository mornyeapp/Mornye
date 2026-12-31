import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/preview_player_provider.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/screens/tv/tv_search_pad.dart';
import 'package:mornye/screens/tv/tv_search_results.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv/tv_room_shell.dart';

/// Search on a television in the Material style: letters for the remote,
/// and what the Library has beside them. The last row leads to the app's
/// online search with the same words.
class TvSearchPage extends ConsumerStatefulWidget {
  const TvSearchPage({super.key});

  @override
  ConsumerState<TvSearchPage> createState() => _TvSearchPageState();
}

class _TvSearchPageState extends ConsumerState<TvSearchPage> {
  static const _pause = Duration(milliseconds: 250);

  final _pad = FocusNode(debugLabel: 'TV search letters');
  final _results = FocusNode(debugLabel: 'TV search results');
  final _field = FocusNode(debugLabel: 'TV search field');
  final _text = TextEditingController();
  final _inResults = ValueNotifier(false);

  /// What the results are for. It follows the text after a pause.
  String _asked = '';
  Timer? _ask;

  /// The system's keyboard writes instead of the letters.
  bool _typing = false;

  /// The next request of the shell is this page's own, for the online page.
  bool _handing = false;

  @override
  void initState() {
    super.initState();
    _field.addListener(_fieldChanged);
    ShellNavigationService.searchRequests.addListener(_onRequest);
    // One that opened this tab was made before the page was here.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onRequest());
  }

  @override
  void dispose() {
    ShellNavigationService.searchRequests.removeListener(_onRequest);
    _ask?.cancel();
    _pad.dispose();
    _results.dispose();
    _field.dispose();
    _text.dispose();
    _inResults.dispose();
    super.dispose();
  }

  /// A search asked for elsewhere in the app. An empty one is for the
  /// letters; one with words, or for a song nearby, is for the online page.
  void _onRequest() {
    if (!mounted || !ShellNavigationService.hasPendingSearchQuery) return;
    if (_handing) {
      _handing = false;
      _pushOnline();
      return;
    }
    final identify = ShellNavigationService.takePendingIdentify();
    final query = ShellNavigationService.takePendingSearchQuery();
    if (query != null) _setQuery(query, now: true);
    if (identify || query != null) {
      _searchOnline(identify: identify);
    } else {
      _pad.requestFocus();
    }
  }

  /// The online page takes its words from the shell's request, so they go
  /// through it: the request comes back to [_onRequest] and waits there for
  /// the page that is pushed then.
  void _searchOnline({bool identify = false}) {
    _handing = true;
    ShellNavigationService.requestSearch(
      query: identify ? null : _text.text,
      identify: identify,
    );
    // The shell answers in this frame, or drops a request overtaken since.
    WidgetsBinding.instance.addPostFrameCallback((_) => _handing = false);
  }

  void _pushOnline() {
    pushPage<void>(context, (_) => const _OnlineSearch()).whenComplete(() {
      if (!mounted) return;
      ref.read(previewPlayerProvider.notifier).stop();
      ref.read(trackProvider.notifier).clear();
    });
  }

  void _setQuery(String text, {bool now = false}) {
    if (_text.text != text) {
      _text.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    _changed(now: now);
  }

  void _changed({bool now = false}) {
    setState(() {});
    _ask?.cancel();
    final query = _text.text.trim();
    if (query == _asked) return;
    if (now || query.isEmpty) {
      _asked = query;
      return;
    }
    _ask = Timer(_pause, () => setState(() => _asked = query));
  }

  void _type(String letter) {
    if (letter == ' ' && (_text.text.isEmpty || _text.text.endsWith(' '))) {
      return;
    }
    _setQuery('${_text.text}$letter');
  }

  void _erase() {
    if (_text.text.isEmpty) return;
    _setQuery(_text.text.characters.skipLast(1).toString());
  }

  void _openKeyboard() {
    setState(() => _typing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _field.requestFocus();
    });
  }

  void _fieldChanged() {
    if (!_field.hasFocus && _typing) setState(() => _typing = false);
  }

  void _toResults() {
    if (_results.context != null) _results.requestFocus();
  }

  void _onBack() {
    if (_inResults.value || _typing) {
      _pad.requestFocus();
    } else {
      _erase();
    }
  }

  @override
  Widget build(BuildContext context) => TvRoomTint(
    cover: null,
    child: ValueListenableBuilder(
      valueListenable: _inResults,
      builder: (context, inResults, child) => PopScope(
        canPop: !inResults && !_typing && _text.text.isEmpty,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _onBack();
        },
        child: child!,
      ),
      child: TvEntry(
        node: _pad,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: tvContentStart,
              top: 40,
              width: 480,
              height: 44,
              child: _query(context),
            ),
            Positioned(
              left: tvContentStart,
              top: 108,
              child: TvSearchPad(
                focusNode: _pad,
                onType: _type,
                onErase: _erase,
                onClear: () => _setQuery('', now: true),
                onKeyboard: _openKeyboard,
                onLeave: _toResults,
              ),
            ),
            Positioned(
              left: 374,
              top: 64,
              width: 450,
              bottom: 0,
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onFocusChange: (inside) => _inResults.value = inside,
                child: TvSearchResults(
                  query: _asked,
                  focusNode: _results,
                  onSearch: (name) => _setQuery(name, now: true),
                  onOnline: _searchOnline,
                  onLeave: _pad.requestFocus,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _query(BuildContext context) {
    final style = tvText(context, 34, height: 44, weight: FontWeight.w700);
    final hint = context.l10n.librarySearchHint;
    final quiet = style.copyWith(color: TvInk.of(context).quiet);
    if (_typing) {
      return Material(
        type: MaterialType.transparency,
        child: TextField(
          controller: _text,
          focusNode: _field,
          style: style,
          textInputAction: TextInputAction.search,
          autocorrect: false,
          decoration:
              InputDecoration.collapsed(
                hintText: hint,
                hintStyle: quiet,
              ).copyWith(
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
          onChanged: (_) => _changed(),
          onSubmitted: (_) => _pad.requestFocus(),
        ),
      );
    }
    final text = _text.text;
    final line = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text.isEmpty ? hint : text,
          maxLines: 1,
          style: text.isEmpty ? quiet : style,
        ),
        const SizedBox(width: 4),
        const TvSearchCaret(),
      ],
    );
    return Semantics(
      label: text.isEmpty ? hint : text,
      excludeSemantics: true,
      child: Align(
        alignment: Alignment.centerLeft,
        child: text.isEmpty
            // As wide as the letters: the recent items start beside them.
            ? ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 326),
                child: FittedBox(fit: BoxFit.scaleDown, child: line),
              )
            // A long query shows its end, where the next letter goes.
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true,
                physics: const NeverScrollableScrollPhysics(),
                child: line,
              ),
      ),
    );
  }
}

/// The app's own search, on the page over the letters. Once it leaves it
/// must not take the words meant for the next one.
class _OnlineSearch extends StatefulWidget {
  const _OnlineSearch();

  @override
  State<_OnlineSearch> createState() => _OnlineSearchState();
}

class _OnlineSearchState extends State<_OnlineSearch> {
  Animation<double>? _route;
  bool _leaving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context)?.animation;
    if (route == _route) return;
    _route?.removeStatusListener(_onStatus);
    _route = route?..addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    final leaving = !status.isForwardOrCompleted;
    if (leaving != _leaving) setState(() => _leaving = leaving);
  }

  @override
  void dispose() {
    _route?.removeStatusListener(_onStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TickerMode(
    enabled: !_leaving,
    child: const HomeTab(mode: HomeTabMode.search),
  );
}
