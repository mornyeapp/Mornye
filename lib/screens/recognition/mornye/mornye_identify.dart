import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/screens/recognition/mornye/identify_art.dart';
import 'package:mornye/screens/recognition/mornye/identify_controls.dart';
import 'package:mornye/screens/recognition/mornye/identify_form.dart';
import 'package:mornye/screens/recognition/mornye/identify_route.dart';
import 'package:mornye/screens/recognition/mornye/identify_songs.dart';
import 'package:mornye/screens/recognition/mornye/identify_words.dart';
import 'package:mornye/screens/recognition/recognition_flow.dart';
import 'package:mornye/screens/recognition/recognition_offers.dart';
import 'package:mornye/screens/recognition/recognition_song.dart';
import 'package:mornye/services/music_recognition.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/expressive_actions.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/track_collection_quick_actions.dart'
    show copyTrackText;

part 'identify_sheet.dart';
part 'identify_panel.dart';

/// Identify Song in the Mornye style: the place of a cover listens, and the
/// cover of the song comes to stand there. It is as small as that, a sheet
/// on a phone and a panel at the microphone button elsewhere.
class MornyeIdentify extends RecognitionFlow {
  const MornyeIdentify({
    super.key,
    required super.listens,
    required super.onListen,
    required super.onOpenSettings,
    required super.onClearHistory,
    required super.onFind,
    required super.onPlay,
    required super.onOpenInShazam,
  });

  /// Whether it is there and not on its way out.
  static bool get isOpen => _open != null && !_open!._leaving;
  static _MornyeIdentifyState? _open;

  @override
  ConsumerState<MornyeIdentify> createState() => _MornyeIdentifyState();
}

class _MornyeIdentifyState extends ConsumerState<MornyeIdentify>
    with
        RecognitionOffers<MornyeIdentify>,
        SingleTickerProviderStateMixin<MornyeIdentify> {
  /// From the song to the list of songs, on a phone's sheet.
  late final _turn = AnimationController(vsync: this);
  late bool _lists = !widget.listens;
  final _songs = ScrollController();

  Animation<double>? _way;
  bool _leaving = false;

  /// Set until the microphone has been asked for.
  late bool _starts = widget.listens;

  /// What was last shown, which stays while it leaves.
  MusicRecognitionState _shown = const MusicRecognitionState();

  /// The song that has just been found.
  String? _fresh;

  /// The song that [match] is about.
  RecognizedSong? _looksFor;

  IdentifyForm get _form =>
      IdentifyScope.maybeOf(context)?.form ?? IdentifyForm.of(context);

  @override
  void initState() {
    super.initState();
    MornyeIdentify._open = this;
    if (_lists && ref.read(recognitionHistoryProvider).isEmpty) _lists = false;
    if (_lists) _turn.value = 1;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final way = ModalRoute.of(context)?.animation;
    if (way == _way) return;
    _way?.removeStatusListener(_onWay);
    _way = way?..addStatusListener(_onWay);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    _way?.removeStatusListener(_onWay);
    if (MornyeIdentify._open == this) MornyeIdentify._open = null;
    _turn.dispose();
    _songs.dispose();
    super.dispose();
  }

  void _onWay(AnimationStatus status) {
    if (_leaving || status.isForwardOrCompleted) return;
    _leaving = true;
    unawaited(controller.cancel());
  }

  /// When a press outside was let go: the system's back asks the same way.
  DateTime? _pressedBeside;

  void _onPointer(PointerEvent event) {
    if (event is! PointerUpEvent) return;
    final box = context.findRenderObject();
    _pressedBeside =
        box is RenderBox &&
            box.hasSize &&
            !box.size.contains(box.globalToLocal(event.position))
        ? DateTime.now()
        : null;
  }

  // ---- what it says

  @override
  ({String message, String thanks, String closer, String missed, String quiet})
  get texts {
    if (!isDesktopPlatform) return super.texts;
    final l10n = context.l10n;
    return (
      message: l10n.recognizeComputerListeningMessage,
      thanks: l10n.recognizeLouderThanks,
      closer: l10n.recognizeLouderTitle,
      missed: l10n.recognizeComputerNoMatchMessage,
      quiet: l10n.recognizeLouderMessage,
    );
  }

  @override
  ({IconData icon, String title, String message}) failure(
    MusicRecognitionState state,
  ) {
    final said = super.failure(state);
    return state.canSendAgain && state.failure == RecognitionFailure.network
        ? (
            icon: said.icon,
            title: said.title,
            message: context.l10n.recognizeKeptShort,
          )
        : said;
  }

  // ---- what happens

  void _changed(MusicRecognitionState? before, MusicRecognitionState now) {
    if (_leaving) return;
    if (now.isFaint) wasFaint = true;
    final song = now.song;
    if (before?.phase == now.phase &&
        before?.song?.historyKey == song?.historyKey) {
      return;
    }
    switch (now.phase) {
      case RecognitionPhase.listening:
        wasFaint = false;
      case RecognitionPhase.result:
        if (before?.isBusy ?? false) {
          HapticFeedback.mediumImpact();
          _fresh = song!.historyKey;
          if (_songs.hasClients) _songs.jumpTo(0);
        }
        _look(song!);
        _showSongs(false);
      case RecognitionPhase.noMatch ||
          RecognitionPhase.failed ||
          RecognitionPhase.permissionDenied:
        HapticFeedback.mediumImpact();
      case RecognitionPhase.idle || RecognitionPhase.processing:
        break;
    }
  }

  /// Looks for the file of [song].
  void _look(RecognizedSong song) {
    _looksFor = song;
    match = null;
    looked = false;
    unawaited(
      widget.onFind(song).then((match) {
        if (!mounted || _looksFor != song) return;
        setState(() {
          this.match = match;
          looked = true;
        });
      }),
    );
  }

  @override
  void listen() {
    HapticFeedback.selectionClick();
    widget.onListen();
  }

  @override
  void toWall(List<RecognizedSong> songs) => _showSongs(true);

  @override
  void onPlays(bool plays) {}

  /// It closes first: what follows has the page to itself.
  @override
  void leadTo(void Function(BuildContext context) open) {
    final opener = IdentifyScope.maybeOf(context)?.opener;
    Navigator.pop(context);
    if (opener != null && opener.mounted) open(opener);
  }

  void _showSongs(bool lists) {
    if (_lists == lists) return;
    setState(() => _lists = lists);
    final motion = MornyeMotion.standard;
    unawaited(
      _turn.animateTo(
        lists ? 1 : 0,
        duration: motion.duration,
        curve: motion.curve,
      ),
    );
  }

  void _open(RecognizedSong song) {
    HapticFeedback.selectionClick();
    if (song.historyKey == _shown.song?.historyKey) {
      _showSongs(false);
    } else if (_shown.isBusy) {
      unawaited(
        controller.cancel().then((_) {
          if (mounted && !_leaving) controller.show(song);
        }),
      );
    } else {
      controller.show(song);
    }
  }

  void _openMenu(BuildContext button, RecognizedSong song) {
    final l10n = context.l10n;
    final match = this.match;
    final shazam = shazamOf(song);
    unawaited(
      showContextMenu(
        button,
        position: contextMenuPositionBelow(button) ?? Offset.zero,
        origin: contextMenuOriginOf(button),
        roundControl: true,
        groups: [
          [
            if (match != null)
              ContextMenuAction(
                icon: Icons.playlist_add,
                label: l10n.collectionAddToPlaylist,
                kind: MenuKind.addToPlaylist,
                onSelected: () => unawaited(addToPlaylist(match)),
              ),
          ],
          [
            ContextMenuAction(
              icon: Icons.copy,
              label: l10n.trackOptionCopyTrackName,
              kind: MenuKind.copy,
              onSelected: () => copyTrackText(context, song.title),
            ),
            if (shazam != null)
              ContextMenuAction(
                icon: shazam.icon,
                label: shazam.label,
                kind: MenuKind.website,
                onSelected: shazam.onTap,
              ),
          ],
        ],
      ),
    );
  }

  // ---- what it shows

  /// The state without each sample, which only the bars follow.
  MusicRecognitionState _watchState() {
    ref.listen(musicRecognitionProvider, _changed);
    ref.watch(
      musicRecognitionProvider.select(
        (state) => (
          state.phase,
          state.song,
          state.failure,
          state.canOpenSettings,
          state.canSendAgain,
          state.isFaint,
          state.progress > RecognitionOffers.longListen,
        ),
      ),
    );
    final state = ref.read(musicRecognitionProvider);
    if (state.phase != RecognitionPhase.idle) _starts = false;
    if (_leaving) return _shown;
    return _shown = _starts
        ? const MusicRecognitionState(phase: RecognitionPhase.listening)
        : state;
  }

  Widget _words(MusicRecognitionState state) {
    final song = state.phase == RecognitionPhase.result ? state.song : null;
    final l10n = context.l10n;
    final (title, message) = switch (state.phase) {
      RecognitionPhase.idle => (
        l10n.recognizeIdleTitle,
        isDesktopPlatform
            ? l10n.recognizeComputerIdleMessage
            : l10n.recognizeIdleMessage,
      ),
      _ => wordsOf(state),
    };
    return IdentifySwap(
      value: song?.historyKey ?? (title, message),
      child: song == null
          ? IdentifyWords(form: _form, title: title, message: message)
          : IdentifyWords(
              form: _form,
              title: song.title,
              artist: song.artist,
              about: recognitionAbout(song),
            ),
    );
  }

  Widget _actions(MusicRecognitionState state) {
    final form = _form;
    final l10n = context.l10n;
    final song = state.phase == RecognitionPhase.result ? state.song : null;
    Widget mic(VoidCallback onPressed) => IdentifyDisc(
      icon: Icons.mic,
      label: l10n.recognizeListenAgain,
      size: form.button,
      onPressed: onPressed,
    );
    if (song != null) {
      return IdentifySwap(
        value: song.historyKey,
        child: _SongActions(
          shown: looked,
          child: Consumer(
            builder: (context, ref, _) {
              final (:standing, :lead, others: _) = songOffers(ref, song);
              final inLibrary = standing == RecognitionStanding.inLibrary;
              final saved = standing == RecognitionStanding.saved;
              return _row([
                if (form.isSheet) mic(listen),
                Flexible(
                  child: IdentifyCapsule(
                    form: form,
                    tone: IdentifyTone.song,
                    showsIcon: true,
                    action: saved
                        ? lead
                        : ExpressiveAction(
                            icon: lead.icon,
                            label: !inLibrary
                                ? l10n.mornyeSearch
                                : lead.icon == Icons.pause
                                ? lead.label
                                : l10n.trackMetadataPlay,
                            onTap: lead.onTap,
                          ),
                  ),
                ),
                if (!form.isSheet) mic(listen),
                Builder(
                  builder: (button) => IdentifyDisc(
                    icon: Icons.more_horiz,
                    label: l10n.updateMore,
                    size: form.button,
                    onPressed: () => _openMenu(button, song),
                  ),
                ),
              ]);
            },
          ),
        ),
      );
    }
    if (state.isBusy && form.isSheet) {
      return IdentifySwap(
        value: #listens,
        child: Center(
          heightFactor: 1,
          child: IdentifyEven(
            child: Text(
              l10n.recognizeServiceNote,
              textAlign: TextAlign.center,
              style: form.small(context),
            ),
          ),
        ),
      );
    }
    final (lead, tone) = switch (state.phase) {
      RecognitionPhase.idle => (
        ExpressiveAction(
          icon: Icons.mic,
          label: l10n.recognizeStartListening,
          onTap: listen,
        ),
        IdentifyTone.accent,
      ),
      _ when state.isBusy => (
        ExpressiveAction(
          icon: Icons.close,
          label: l10n.dialogCancel,
          onTap: () => Navigator.pop(context),
        ),
        IdentifyTone.quiet,
      ),
      _ => (offersOf(state, const []).$1, IdentifyTone.accent),
    };
    return IdentifySwap(
      value: lead.label,
      child: _row([
        Flexible(
          child: IdentifyCapsule(form: form, action: lead, tone: tone),
        ),
        if (state.canSendAgain) mic(listen),
      ]),
    );
  }

  Widget _row(List<Widget> children) {
    final form = _form;
    return Row(
      mainAxisAlignment: form.isSheet
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      spacing: switch (form) {
        IdentifyForm.sheet => 14,
        IdentifyForm.panel => 10,
        IdentifyForm.computer => 7,
      },
      children: children,
    );
  }

  Widget _art(MusicRecognitionState state) => IdentifyArt(
    form: _form,
    phase: state.phase,
    cover: state.phase == RecognitionPhase.result ? state.song?.coverUrl : null,
  );

  Widget _songList(MusicRecognitionState state, List<RecognizedSong> songs) =>
      IdentifySongs(
        form: _form,
        songs: songs,
        shown: state.phase == RecognitionPhase.result
            ? state.song?.historyKey
            : null,
        // The sheet shows the song first, and its list later.
        fresh: _form.isSheet ? null : _fresh,
        onOpen: _open,
        onMenu: isDesktopPlatform
            ? (song, at, from) => unawaited(
                openSongMenu(
                  song,
                  at,
                  from,
                  isPageSong: song.historyKey == state.song?.historyKey,
                ),
              )
            : null,
      );

  Widget _clear() => IdentifyLink(
    label: context.l10n.dialogClear,
    style: _form.heading(context).copyWith(fontWeight: FontWeight.w400),
    onPressed: widget.onClearHistory,
  );

  @override
  Widget build(BuildContext context) {
    final state = _watchState();
    final songs = ref.watch(recognitionHistoryProvider);
    if (_form.isSheet) return _sheet(state, songs);
    if (_form == IdentifyForm.computer) {
      return MornyeGlassPanel.desktopPanel(
        radius: _form.corners,
        child: _panel(state, songs),
      );
    }
    return MornyeMenuPanel(child: _panel(state, songs));
  }
}

/// The buttons of a song come once it is known what can be done with it.
class _SongActions extends StatelessWidget {
  const _SongActions({required this.shown, required this.child});

  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = MornyeMotion.effectsFast;
    return IgnorePointer(
      ignoring: !shown,
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: motion.duration,
        curve: motion.curve,
        child: child,
      ),
    );
  }
}
