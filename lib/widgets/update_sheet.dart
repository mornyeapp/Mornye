import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/release_notes.dart';
import 'package:mornye/services/update_checker.dart';
import 'package:mornye/services/update_download.dart';
import 'package:mornye/services/version_memory.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/picture_sheet/catch_up_picture.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart';
import 'package:mornye/widgets/picture_sheet/version_picture.dart';
import 'package:mornye/widgets/release_notes_page.dart';
import 'package:mornye/widgets/transition_tap_guard.dart';

/// A new version in the Material style: what it brings, its download and
/// what comes after, in one sheet. The download goes on without it.
class UpdateSheet extends StatefulWidget {
  const UpdateSheet({
    super.key,
    required this.info,
    this.forced = false,
    this.startNow = false,
    this.onClose,
    this.onOpen,
  });

  final UpdateInfo info;

  /// The version in use is too old, so only the update leads on.
  final bool forced;

  /// Begins at once, for a notice whose button was pressed.
  final bool startNow;

  /// Set for the small card in a window's corner: its way out, and the way
  /// to the whole sheet.
  final VoidCallback? onClose;
  final VoidCallback? onOpen;

  @override
  State<UpdateSheet> createState() => _UpdateSheetState();
}

typedef _Release = ({String version, ReleaseNotes notes});

class _UpdateSheetState extends State<UpdateSheet> {
  /// The one on screen, which the buttons of a notice reach.
  static _UpdateSheetState? _shown;

  final _download = UpdateDownload.instance;
  late final _resumes = _phase != UpdatePhase.offer;
  late final List<_Release> _releases = _readReleases();

  /// Those that say what they change.
  late final _told = [
    for (final release in _releases)
      if (release.notes.count > 0) release,
  ];

  /// The page with the changes, by the tab it opens on.
  int? _page;
  String? _notice;
  bool _installing = false;
  bool _watching = true;

  UpdateInfo get _info => widget.info;
  UpdatePhase get _phase => _download.phaseOf(_info.version);
  bool get _isCorner => widget.onClose != null;

  // A dismissed sheet can still be mounted while its successor opens.
  bool get _inFront =>
      _shown == this &&
      _page == null &&
      (_isCorner || ModalRoute.of(context)?.isCurrent != false);

  bool get _opensReleasePage => _info.installKind == UpdateInstallKind.apk
      ? _info.apkDownloadUrl == null
      : !_info.hasDesktopPackage;

  @override
  void initState() {
    super.initState();
    _shown = this;
    _download
      ..watch()
      ..addListener(_changed);
    if (widget.startNow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _goOn();
      });
    }
  }

  @override
  void dispose() {
    _stopWatching();
    super.dispose();
  }

  // A download can end while the sheet is on its way out. Its notice
  // must be free to appear as soon as the pop succeeds.
  void _stopWatching() {
    if (!_watching) return;
    _watching = false;
    _download
      ..removeListener(_changed)
      ..unwatch();
    if (_shown == this) _shown = null;
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// The new one, and before it those that were missed when it has to be
  /// taken. A preview is not among them.
  List<_Release> _readReleases() => [
    (version: _info.version, notes: ReleaseNotes.parse(_info.changelog)),
    if (widget.forced)
      for (final release in _info.missed)
        if (release.version != _info.version)
          (version: release.version, notes: ReleaseNotes.parse(release.notes)),
  ];

  /// Does what comes next: downloads, tries again, or installs.
  void _goOn() {
    switch (_phase) {
      case UpdatePhase.downloading:
        break;
      case UpdatePhase.ready:
        unawaited(_install());
      case UpdatePhase.offer || UpdatePhase.failed:
        _begin();
    }
  }

  void _begin() {
    if (_shown != this) return;
    setState(() {
      _notice = null;
      _page = null;
    });
    unawaited(_opensReleasePage ? _openReleasePage() : _download.start(_info));
  }

  Future<void> _openReleasePage() async {
    final uri = Uri.tryParse(_info.downloadUrl);
    var opened = false;
    try {
      opened =
          uri != null &&
          await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!mounted || !_inFront) return;
    if (!opened) {
      setState(() => _notice = context.l10n.announcementUnableToOpenLink);
    } else if (!widget.forced) {
      _close();
    }
  }

  Future<void> _install() async {
    if (_installing || _shown != this) return;
    setState(() {
      _installing = true;
      _notice = null;
    });
    try {
      await _download.install();
    } catch (_) {
      if (mounted) _notice = context.l10n.updateNotInstalled;
    }
    if (mounted) setState(() => _installing = false);
  }

  void _skip() {
    if (!_inFront) return;
    unawaited(VersionMemory.skip(_info.version));
    _close();
  }

  void _close() {
    if (!_inFront) return;
    final onClose = widget.onClose;
    onClose == null ? Navigator.of(context).pop() : onClose();
  }

  void _show(int tab) => setState(() => _page = tab);

  static int _megabytes(int bytes) => bytes ~/ (1024 * 1024);

  static String _left(AppLocalizations l10n, Duration left) {
    final seconds = left.inSeconds;
    if (seconds >= 55) return l10n.updateLeftMinutes((seconds / 60).round());
    if (seconds < 10) return l10n.updateLeftMoment;
    return l10n.updateLeftSeconds((seconds / 5).round() * 5);
  }

  String _progressText(AppLocalizations l10n) {
    if (_download.total <= 0) return l10n.updateStartingDownload;
    final received = _megabytes(_download.received);
    final total = math.max(received, (_download.total / (1024 * 1024)).round());
    final left = _download.left;
    return left == null
        ? l10n.updateReceived(received, total)
        : l10n.updateReceivedLeft(received, total, _left(l10n, left));
  }

  SheetWords _words(AppLocalizations l10n, {required bool withNews}) {
    final forced = widget.forced;
    final later = SheetAction.quiet(l10n.updateLater, _close);
    switch (_phase) {
      case UpdatePhase.downloading:
        return SheetWords(
          id: 'downloading',
          title: l10n.updateDownloadingVersion(_info.version),
          text: _progressText(l10n),
          body: withNews ? _news(l10n) : null,
          bodyId: 'news',
          actions: [
            if (!forced && !_isCorner)
              SheetAction(
                l10n.batchRunInBackground,
                _close,
                tone: SheetActionTone.tonal,
              ),
            SheetAction.quiet(l10n.dialogCancel, _download.stop),
          ],
        );
      case UpdatePhase.failed:
        final kept = _megabytes(_download.kept);
        return SheetWords(
          id: 'failed',
          title: l10n.updateStoppedTitle,
          text: kept > 0 && _download.total > 0
              ? l10n.updateStoppedKept(
                  kept,
                  math.max(kept, (_download.total / (1024 * 1024)).round()),
                )
              : l10n.updateStoppedAnew,
          body: withNews ? _news(l10n) : null,
          bodyId: 'news',
          actions: [
            SheetAction(l10n.linkDesktopTryAgain, _begin),
            if (!forced) later,
          ],
        );
      case UpdatePhase.ready:
        final mac = _info.installKind == UpdateInstallKind.macosDiskImage;
        final closes = _download.closesApp;
        return SheetWords(
          id: 'ready',
          title: l10n.updateReadyTitle,
          text: mac
              ? l10n.updateReadyMac
              : closes
              ? l10n.updateReadyComputer
              : l10n.updateReadyAndroid,
          notice: _notice,
          body: withNews ? _news(l10n) : null,
          bodyId: 'news',
          actions: [
            SheetAction(
              mac
                  ? l10n.updateCloseAndInstall
                  : closes
                  ? l10n.updateRestartNow
                  : l10n.updateInstall,
              _install,
              busy: _installing,
            ),
            if (!forced) later,
          ],
        );
      case UpdatePhase.offer:
        final size = _opensReleasePage ? null : _info.size;
        return SheetWords(
          id: 'offer',
          title: forced
              ? l10n.updateCatchUpTitle
              : l10n.noticeVersionOut(_info.version),
          text: forced
              ? l10n.updateCatchUpText(
                  AppInfo.displayVersion,
                  _info.releasesBehind,
                )
              : size == null
              ? l10n.updateYouHave(AppInfo.displayVersion)
              : l10n.updateYouHaveSize(
                  AppInfo.displayVersion,
                  math.max(1, (size / (1024 * 1024)).round()),
                ),
          notice: _notice,
          body: _isCorner ? null : _news(l10n),
          bodyId: 'news',
          actions: [
            _main(l10n),
            if (_isCorner)
              SheetAction.quiet(l10n.updateWhatsNew, widget.onOpen)
            else if (!forced) ...[
              later,
              SheetAction.quiet(l10n.updateSkipVersion, _skip),
            ],
          ],
        );
    }
  }

  SheetAction _main(AppLocalizations l10n) => SheetAction(
    _opensReleasePage ? l10n.updateViewRelease : l10n.dialogDownload,
    _begin,
  );

  /// The first changes, or for one that is far behind the versions between.
  Widget? _news(AppLocalizations l10n) {
    if (_told.isEmpty) return null;
    if (widget.forced) {
      return SheetRows(
        rows: [
          for (final (index, release) in _told.take(3).indexed)
            SheetRow(
              title: release.notes.highlights.first.title,
              subtitle: l10n.updateVersionChanges(
                release.version,
                release.notes.count,
              ),
              leads: true,
              onTap: () => _show(index),
            ),
        ],
      );
    }
    final notes = _told.first.notes;
    return SheetRows(
      rows: [
        for (final change in notes.highlights)
          SheetRow(
            title: change.title,
            note: change.lead.isEmpty ? null : change.lead,
          ),
        SheetRow(
          title: l10n.updateAllChanges(notes.count),
          leads: true,
          accented: true,
          onTap: () => _show(0),
        ),
      ],
    );
  }

  Widget _changes(AppLocalizations l10n, PictureSheetShape shape, int first) {
    final notes = _told.first.notes;
    final tabs = <ReleaseNotesTab>[
      if (widget.forced)
        for (final release in _told)
          (label: release.version, sections: release.notes.sections)
      else if (notes.sections.any((section) => section.title == null))
        (label: _info.version, sections: notes.sections)
      else
        for (final section in notes.sections)
          (
            label: '${section.title} ${section.changes.length}',
            sections: [section],
          ),
    ];
    return ReleaseNotesPage(
      shape: shape,
      title: widget.forced
          ? l10n.updateMissed
          : l10n.updateNewIn(_info.version),
      tabs: tabs,
      first: first,
      onBack: () => setState(() => _page = null),
      action: _phase == UpdatePhase.offer ? _main(l10n) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final shape = _isCorner
        ? PictureSheetShape.corner(context)
        : PictureSheetShape.of(context, large: true);
    final page = _page;
    final sheet = PictureSheet(
      shape: shape,
      large: true,
      canClose: !widget.forced,
      onClose: widget.onClose,
      picture: widget.forced
          ? CatchUpPicture(
              CatchUpPicture.stonesOf(AppInfo.displayVersion, [
                for (final release in _releases) release.version,
              ]),
            )
          : VersionPicture(
              current: AppInfo.displayVersion,
              next: _info.version,
              resumes: _resumes,
            ),
      moment: switch (_phase) {
        UpdatePhase.offer => SheetMoment.offer,
        UpdatePhase.downloading => SheetMoment.working,
        UpdatePhase.failed => SheetMoment.failed,
        UpdatePhase.ready => SheetMoment.done,
      },
      progress: _phase == UpdatePhase.offer ? null : _download.share,
      // A card has room for the news beside the picture all along.
      words: _words(l10n, withNews: shape.beside && shape.floats && !_isCorner),
      page: page == null ? null : _changes(l10n, shape, page),
    );
    if (_isCorner) return sheet;
    // Back leaves the page first.
    return PopScope(
      canPop: page == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _stopWatching();
        } else if (_page != null) {
          setState(() => _page = null);
        }
      },
      child: sheet,
    );
  }
}

/// Tells of a new version in the Material style. A [quiet] one on a computer
/// is a small card in the window's corner, which leads to the whole sheet.
Future<void> showUpdateSheet(
  BuildContext context, {
  required UpdateInfo info,
  bool forced = false,
  bool startNow = false,
  bool quiet = false,
}) async {
  if (_UpdateSheetState._shown case final shown?) {
    if (!shown._isCorner) {
      if (startNow) shown._goOn();
      return;
    }
    _CornerCard.close();
  }
  if (quiet && !forced && isDesktopPlatform) {
    _CornerCard.show(info);
    return;
  }
  await showPictureSheet<void>(
    context: context,
    dismissible: !forced,
    builder: (context) =>
        UpdateSheet(info: info, forced: forced, startNow: startNow),
  );
  _comeBack(info);
}

/// Brings the small card once a download that goes on without a sheet has
/// ended. A phone has its notification for that.
void _comeBack(UpdateInfo info) {
  final download = UpdateDownload.instance;
  if (!isDesktopPlatform || _isWaiting) return;
  if (download.phaseOf(info.version) != UpdatePhase.downloading) return;
  _isWaiting = true;
  void look() {
    final phase = download.phaseOf(info.version);
    if (phase == UpdatePhase.downloading) return;
    download.removeListener(look);
    _isWaiting = false;
    if (phase == UpdatePhase.offer || _UpdateSheetState._shown != null) return;
    _CornerCard.show(info);
  }

  download.addListener(look);
}

bool _isWaiting = false;

/// The small card in the corner of a computer's window.
class _CornerCard extends StatefulWidget {
  const _CornerCard({super.key, required this.info});

  final UpdateInfo info;

  static OverlayEntry? _entry;
  static var _key = GlobalKey<_CornerCardState>();

  static void show(UpdateInfo info) {
    final overlay = AppNavigationService.rootNavigatorKey.currentState?.overlay;
    if (overlay == null || _entry != null) return;
    _key = GlobalKey();
    final entry = _entry = OverlayEntry(
      builder: (_) => _CornerCard(key: _key, info: info),
    );
    overlay.insert(entry);
  }

  static void close() => _key.currentState?._leave();

  @override
  State<_CornerCard> createState() => _CornerCardState();
}

class _CornerCardState extends State<_CornerCard>
    with SingleTickerProviderStateMixin {
  static const _going = AppMotionSpec(
    Duration(milliseconds: 160),
    Curves.easeIn,
  );

  late final _come = AnimationController(vsync: this);
  // Retrace an interrupted entrance. A fully open card still leaves linearly.
  late final _slide = CurvedAnimation(
    parent: _come,
    curve: Curves.linear,
    reverseCurve: Curves.linear,
  );
  late final OverlayEntry? _entry;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _entry = _CornerCard._entry;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final surface = AppMotion.surface(context);
    _come
      ..duration = surface.duration
      ..reverseDuration = AppMotion.effects(context, _going).duration;
    if (!_leaving) {
      _slide.curve = surface.curve;
      _come.forward();
    }
  }

  @override
  void dispose() {
    if (_CornerCard._entry == _entry) _CornerCard._entry = null;
    _slide.dispose();
    _come.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    // The next one must not wait for this one to be gone.
    _UpdateSheetState._shown = null;
    if (_CornerCard._entry == _entry) _CornerCard._entry = null;
    _comeBack(widget.info);
    try {
      await _come.reverse().orCancel;
    } on TickerCanceled {
      // The window went with it.
    }
    _entry
      ?..remove()
      ..dispose();
  }

  void _open() {
    if (_leaving) return;
    unawaited(_leave());
    final context = AppNavigationService.rootNavigatorKey.currentContext;
    if (context == null) return;
    unawaited(showUpdateSheet(context, info: widget.info));
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.directional(
      textDirection: Directionality.of(context),
      end: PictureSheetShape.margin,
      bottom: PictureSheetShape.cornerLift,
      child: TransitionTapGuard(
        ignoring: _leaving,
        child: AnimatedBuilder(
          animation: _come,
          builder: (context, child) => Opacity(
            opacity: (_come.value * 2).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, 60 * (1 - _slide.value)),
              child: child,
            ),
          ),
          child: ExcludeFocus(
            excluding: _leaving,
            child: PictureCard(
              child: UpdateSheet(
                info: widget.info,
                onClose: _leave,
                onOpen: _open,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
