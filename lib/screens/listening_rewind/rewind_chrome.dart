import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/rewind_music.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show
        DesktopWindowDragArea,
        desktopTitleBarHeightFor,
        desktopTitleBarInContentFor,
        desktopWindowControlsWidthFor,
        desktopWindowFullScreen;

/// True where Rewind's chrome follows a Mornye computer window.
bool rewindDesktopChrome(BuildContext context) =>
    isDesktopPlatform && context.isMornye;

/// Over the pages of a story: how far it is, the song behind it, its sound
/// and Close.
class RewindTopRow extends StatelessWidget {
  const RewindTopRow({
    super.key,
    required this.color,
    this.progress,
    this.music,
    this.onMusic,
  });

  final Color color;
  final Widget? progress;
  final RewindMusic? music;
  final VoidCallback? onMusic;

  /// The room the row takes under the window's own padding.
  static double heightOf(BuildContext context) =>
      rewindDesktopChrome(context) ? desktopTitleBarHeightFor(context) : 52;

  @override
  Widget build(BuildContext context) {
    if (rewindDesktopChrome(context)) {
      return _DesktopRewindBar(
        color: color,
        progress: progress,
        sound: _sound(context),
      );
    }
    if (!isDesktopPlatform) return _row(context, 16);
    return Stack(
      children: [
        const Positioned.fill(
          child: DesktopWindowDragArea(zoomOnDoubleClick: true),
        ),
        // The bars start past the window controls, which hide in full screen.
        ValueListenableBuilder<bool>(
          valueListenable: desktopWindowFullScreen,
          builder: (context, fullScreen, _) => _row(
            context,
            desktopTitleBarInContentFor(context) && !fullScreen
                ? desktopWindowControlsWidthFor(context) + 12
                : 16,
          ),
        ),
      ],
    );
  }

  static const _height = 48.0;

  /// Turns the music on and off; away while the story has none.
  Widget? _sound(BuildContext context) {
    final music = this.music;
    if (music == null) return null;
    final l10n = context.l10n;
    final desktop = rewindDesktopChrome(context);
    return ListenableBuilder(
      listenable: music,
      builder: (context, _) {
        if (!music.available) return const SizedBox.shrink();
        final on = music.on;
        final label = on
            ? l10n.listeningRewindMusicOff
            : l10n.listeningRewindMusicOn;
        final icon = context.isMornye
            ? (on ? CupertinoIcons.speaker_2 : CupertinoIcons.speaker_slash)
            : (on ? Icons.volume_up_outlined : Icons.volume_off_outlined);
        return desktop
            ? RewindGlyphButton(
                icon: icon,
                label: label,
                color: color,
                onPressed: onMusic ?? () {},
              )
            : AppIconButton(
                tooltip: label,
                color: color,
                icon: AppIcon(icon, color: color),
                onPressed: onMusic,
              );
      },
    );
  }

  Widget _row(BuildContext context, double start) => SafeArea(
    bottom: false,
    child: Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        math.max(start, DesktopWindowButtonRoom.leadingOf(context)),
        4,
        math.max(4, DesktopWindowButtonRoom.trailingOf(context)),
        0,
      ),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: _height,
              child: Stack(
                children: [
                  Center(child: progress),
                  // The bars stay where they are when a song comes or goes.
                  if (music case final music?)
                    Positioned(
                      top: _height / 2 + 6,
                      left: 0,
                      right: 0,
                      child: _SongLine(music: music, color: color),
                    ),
                ],
              ),
            ),
          ),
          ?_sound(context),
          AppIconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            color: color,
            icon: AppIcon.adaptive(Icons.close, color: color),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    ),
  );
}

/// The song behind the page, small under the bars. A page about an artist or
/// an album does not name the one it plays.
class _SongLine extends StatelessWidget {
  const _SongLine({required this.music, required this.color});

  final RewindMusic music;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final ink = color.withValues(alpha: .8);
    return ListenableBuilder(
      listenable: music,
      builder: (context, _) => AnimatedSwitcher(
        duration: still ? Duration.zero : const Duration(milliseconds: 500),
        layoutBuilder: (current, previous) => Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [...previous, ?current],
        ),
        child: switch (music.song) {
          final song? => Row(
            key: ValueKey(song.source),
            children: [
              AppIcon.adaptive(Icons.music_note_rounded, size: 13, color: ink),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '${song.title} · ${song.artist}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.2),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    height: 1.2,
                    color: ink,
                  ),
                ),
              ),
            ],
          ),
          null => const SizedBox.shrink(),
        },
      ),
    );
  }
}

/// Rewind's top row on a Mornye computer: the window's title bar row, which
/// drags the window, close after the window controls, the story bars centered
/// and the sound at the other end.
class _DesktopRewindBar extends StatelessWidget {
  const _DesktopRewindBar({required this.color, this.progress, this.sound});

  final Color color;
  final Widget? progress;
  final Widget? sound;

  /// Widest the story bars get in a big window.
  static const double progressWidth = 480;

  @override
  Widget build(BuildContext context) {
    final controlsInset = desktopWindowControlsWidthFor(context) + 12;
    final buttonRoom = DesktopWindowButtonRoom.of(context);
    return SizedBox(
      height: desktopTitleBarHeightFor(context),
      child: Stack(
        children: [
          const Positioned.fill(
            child: DesktopWindowDragArea(zoomOnDoubleClick: true),
          ),
          if (progress case final progress?)
            Center(
              child: Padding(
                // Clear of the window controls and close on both sides.
                padding: EdgeInsets.symmetric(
                  horizontal: math.max(controlsInset + 44, buttonRoom + 8),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: progressWidth),
                  child: progress,
                ),
              ),
            ),
          if (sound case final sound?)
            PositionedDirectional(
              top: 0,
              bottom: 0,
              end: math.max(20, DesktopWindowButtonRoom.trailingOf(context)),
              child: Center(child: sound),
            ),
          // Close follows the window controls, which hide in full screen.
          ValueListenableBuilder<bool>(
            valueListenable: desktopWindowFullScreen,
            builder: (context, fullScreen, button) => PositionedDirectional(
              top: 0,
              bottom: 0,
              start: desktopTitleBarInContentFor(context) && !fullScreen
                  ? controlsInset
                  : math.max(20, DesktopWindowButtonRoom.leadingOf(context)),
              child: Center(child: button),
            ),
            child: RewindGlyphButton(
              icon: CupertinoIcons.xmark,
              label: MaterialLocalizations.of(context).closeButtonTooltip,
              color: color,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
        ],
      ),
    );
  }
}

/// A mouse cannot see that the sides of a page turn it, so the edges of a
/// computer window show it.
class RewindSideButton extends StatelessWidget {
  const RewindSideButton({
    super.key,
    required this.back,
    this.shown = true,
    required this.color,
    required this.onPressed,
  });

  final bool back;

  /// Whether there is a page on this side; the button fades with it.
  final bool shown;
  final Color color;
  final VoidCallback onPressed;

  /// The room a button takes from the window's edge.
  static const room = 64.0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = back
        ? l10n.listeningRewindPrevious
        : l10n.listeningRewindNext;
    return PositionedDirectional(
      top: 0,
      bottom: 0,
      start: back ? 12 : null,
      end: back ? null : 12,
      child: Center(
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          child: !shown
              ? const SizedBox.shrink()
              : context.isMornye
              ? RewindGlyphButton(
                  // Without a key the switcher drops the button at once.
                  key: const ValueKey('shown'),
                  icon: back
                      ? CupertinoIcons.chevron_left
                      : CupertinoIcons.chevron_right,
                  label: label,
                  color: color,
                  onPressed: onPressed,
                )
              : AppIconButton(
                  key: const ValueKey('shown'),
                  tooltip: label,
                  color: color,
                  icon: AppIcon(
                    back ? Icons.chevron_left : Icons.chevron_right,
                    color: color,
                  ),
                  onPressed: onPressed,
                ),
        ),
      ),
    );
  }
}

/// A Mornye computer glyph button over a Rewind page: no fill, a press dims
/// it, in the page's own ink so every page keeps it seen.
class RewindGlyphButton extends StatelessWidget {
  const RewindGlyphButton({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onPressed,
    child: CupertinoButton(
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      minimumSize: const Size.square(28),
      pressedOpacity: 0.5,
      child: Icon(icon, size: 17, color: color.withValues(alpha: 0.8)),
    ),
  );
}

/// A bar for every page: the ones told are full, the one on screen fills.
class RewindProgress extends StatelessWidget {
  const RewindProgress({
    super.key,
    required this.count,
    required this.index,
    required this.value,
    required this.color,
    this.thickness = 4,
  });

  final int count;
  final int index;

  /// How much of the page on screen has been told, 0 to 1.
  final ValueListenable<double> value;
  final Color color;
  final double thickness;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size(double.infinity, thickness),
        painter: _ProgressPainter(
          this,
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
      ),
    ),
  );
}

class _ProgressPainter extends CustomPainter {
  _ProgressPainter(this.bar, {required this.rtl}) : super(repaint: bar.value);

  final RewindProgress bar;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 4.0;
    final count = bar.count;
    final wide = (size.width - gap * (count - 1)) / count;
    if (wide <= 0) return;
    final radius = Radius.circular(size.height / 2);
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final from = i * (wide + gap);
      void fill(double width, double opacity) {
        if (width <= 0) return;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              rtl ? size.width - from - width : from,
              0,
              width,
              size.height,
            ),
            radius,
          ),
          paint..color = bar.color.withValues(alpha: opacity),
        );
      }

      fill(wide, .28);
      final told = i < bar.index
          ? 1.0
          : i == bar.index
          ? bar.value.value.clamp(0.0, 1.0)
          : 0.0;
      fill(told <= 0 ? 0 : math.max(size.height, wide * told), 1);
    }
  }

  @override
  bool shouldRepaint(_ProgressPainter oldDelegate) =>
      bar.count != oldDelegate.bar.count ||
      bar.index != oldDelegate.bar.index ||
      bar.color != oldDelegate.bar.color ||
      bar.value != oldDelegate.bar.value ||
      rtl != oldDelegate.rtl;
}
