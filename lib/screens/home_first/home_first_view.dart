import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/home_first/home_first_flow.dart';
import 'package:mornye/screens/home_first/home_first_parts.dart';
import 'package:mornye/screens/home_first/home_first_scope.dart';
import 'package:mornye/screens/home_first/home_places.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/expressive_actions.dart';
import 'package:mornye/widgets/motion/rolling_count_text.dart';

/// The first Home of a phone or a tablet.
class HomeFirstView extends HomeFirstWidget {
  const HomeFirstView({
    super.key,
    required super.controller,
    required super.content,
  });

  @override
  State<HomeFirstView> createState() => _HomeFirstViewState();
}

class _HomeFirstViewState extends HomeFirstFlow<HomeFirstView> {
  @override
  final places = HomePlaces();
  final _screen = GlobalKey();
  final _grid = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final painter = HomePlacesPainter(
      places: places,
      area: () => homeFirstRect(_grid, _screen),
      slot: widget.controller.slot,
      toLocal: (rect) => homeFirstLocal(rect, _screen),
      miniPlayer: (size) => Offset(46, size.height - bottom + 36),
      colors: HomePlaceColors(Theme.of(context).colorScheme),
      describe: describe,
      onTap: open,
      repaint: widget.controller.frame,
    );
    final picture = GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTapUp: (details) {
        final place = places.placeAt(details.localPosition);
        if (place != null) tap(place);
      },
      child: CustomPaint(key: _screen, painter: painter, size: Size.infinite),
    );
    return RepaintBoundary(
      child: IgnorePointer(
        ignoring: leaving,
        child: Stack(
          fit: StackFit.expand,
          children: [
            picture,
            Padding(
              padding: EdgeInsets.only(bottom: bottom),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide =
                      constraints.maxWidth > constraints.maxHeight * 1.15;
                  final grid = IgnorePointer(
                    child: SizedBox.expand(key: _grid),
                  );
                  final rest = AnimatedOpacity(
                    opacity: leaving ? 0 : 1,
                    duration: AppMotion.effectsFast(
                      context,
                      homeFirstStill,
                    ).duration,
                    curve: Curves.easeOut,
                    child: SingleChildScrollView(
                      primary: false,
                      padding: EdgeInsets.fromLTRB(
                        16,
                        wide ? 0 : 18,
                        16,
                        context.tokens.gapLg,
                      ),
                      child: _rest(context),
                    ),
                  );
                  if (wide) {
                    return Row(
                      children: [
                        Expanded(child: grid),
                        Expanded(child: Center(child: rest)),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      Expanded(child: grid),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: constraints.maxHeight,
                        ),
                        child: rest,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rest(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (:title, :line) = words(context);
    final folder = content.folder;
    final size = AppMotion.surface(context);
    final filling = mode == HomeFirstMode.filling;
    final listens = filling && listenIn && content.onListen != null;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HomeFirstArrive(
              shown: wordsIn,
              child: Column(
                children: [
                  HomeFirstSwap(
                    key: const ValueKey('home-first-title'),
                    child: Semantics(
                      key: ValueKey(title.$1),
                      header: true,
                      liveRegion: mode == HomeFirstMode.gathering,
                      child: RollingCountText(
                        title.$2,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.4,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: context.tokens.gapXs),
                  HomeFirstSwap(
                    key: const ValueKey('home-first-line'),
                    child: RollingCountText(
                      line.$2,
                      key: ValueKey(line.$1),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _Room(
              motion: size,
              child: filling && (folder?.reading ?? false)
                  ? Padding(
                      padding: const EdgeInsets.only(top: 14, bottom: 2),
                      child: SizedBox(
                        width: 200,
                        child: AppProgressIndicator.linear(
                          value: folder?.progress,
                        ),
                      ),
                    )
                  : null,
            ),
            _Room(
              motion: size,
              child: !filling
                  ? HomeFirstArrive(
                      shown: buttonsIn,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _lead(content.lead),
                            const SizedBox(height: 8),
                            ExpressiveButtonPair(actions: content.others),
                          ],
                        ),
                      ),
                    )
                  : listens
                  ? Padding(
                      padding: const EdgeInsets.only(top: 22),
                      child: SizedBox(
                        width: double.infinity,
                        child: _lead(
                          ExpressiveAction(
                            icon: Icons.play_arrow,
                            label: context.l10n.homeFirstStartListening,
                            onTap: content.onListen!,
                          ),
                        ),
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _lead(ExpressiveAction action) => ExpressiveLeadButton(
    key: ValueKey('home-first-${action.icon.codePoint}'),
    action: action,
  );
}

/// Opens and closes the room of a part, which fades in and out of it.
class _Room extends StatelessWidget {
  const _Room({required this.motion, required this.child});

  final AppMotionSpec motion;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final part = child ?? const SizedBox(width: double.infinity);
    if (motion.duration == Duration.zero) return part;
    return AnimatedSize(
      alignment: Alignment.topCenter,
      duration: motion.duration,
      curve: motion.curve,
      child: AnimatedSwitcher(
        duration: motion.duration * .6,
        reverseDuration: motion.duration * .3,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [...previous, ?current],
        ),
        child: KeyedSubtree(
          key: ValueKey(switch (child) {
            null => 0,
            HomeFirstArrive() => 1,
            _ => 2,
          }),
          child: part,
        ),
      ),
    );
  }
}
