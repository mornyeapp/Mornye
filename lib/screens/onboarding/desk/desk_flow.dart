part of '../onboarding_flow.dart';

/// What the flow has in a computer's window besides its steps.
class _Desk {
  final keys = FocusScopeNode(debugLabel: 'First run');
  final next = FocusNode(debugLabel: 'First run next');

  /// 1 on the first and the last page, whose button stands under the words.
  final big = StageSpring(1, stiffness: 150, damping: .86);
  final give = StageSpring(0, stiffness: 500, damping: .5);

  /// The step of the progress line under the mouse.
  int? hovered;

  /// Tab moved the focus, so Enter and Space belong to the focused control.
  bool tabbed = false;

  /// The middle of the button, where the app opens from.
  Offset button = Offset.zero;

  void dispose() {
    keys.dispose();
    next.dispose();
  }
}

/// The foot, the keys and a dropped folder in a computer's window.
extension _DeskFlow on _OnboardingFlowState {
  DeskStep get _deskStep => _current as DeskStep;

  /// The page whose large button is nearest.
  DeskStep get _bigStep {
    final first = _stepAt(0) as DeskStep;
    final last = _stepAt(_pages.length - 1) as DeskStep;
    return last.isBig && (!first.isBig || _open * 2 >= _pages.length)
        ? last
        : first;
  }

  // ---- keys, commands and folders

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final desk = _desk!;
    final key = event.logicalKey;
    if (_leaving) return KeyEventResult.handled;
    if (key == LogicalKeyboardKey.tab) {
      desk.tabbed = true;
      return KeyEventResult.ignored;
    }
    final step = _deskStep;
    if (step.isComposing) return KeyEventResult.ignored;
    final focus = FocusManager.instance.primaryFocus;
    final onControl = desk.tabbed && focus != desk.keys && !step.isEditing;
    if (onControl && key == LogicalKeyboardKey.space) {
      return KeyEventResult.ignored;
    }
    if (step.press(event)) {
      _clock.wake();
      return KeyEventResult.handled;
    }
    final held = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        held.isControlPressed ||
        held.isMetaPressed ||
        held.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (onControl && focus != desk.next) return KeyEventResult.ignored;
      if (event is KeyDownEvent) {
        desk.give.velocity = 9;
        _next();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_index == 0) return KeyEventResult.ignored;
      if (event is KeyDownEvent) _back();
      return KeyEventResult.handled;
    }
    final (x, y) = switch (key) {
      LogicalKeyboardKey.arrowLeft => (-1, 0),
      LogicalKeyboardKey.arrowRight => (1, 0),
      LogicalKeyboardKey.arrowUp => (0, -1),
      LogicalKeyboardKey.arrowDown => (0, 1),
      _ => (0, 0),
    };
    if (x == 0 && y == 0 || step.isEditing) return KeyEventResult.ignored;
    if (step.move(x, y)) refresh();
    return KeyEventResult.handled;
  }

  void _onCommand(DesktopCommand command) {
    if (!mounted || _leaving) return;
    if (command == DesktopCommand.back) return _back();
    _clock.wake();
    _deskStep.command(command);
  }

  void _holdFolder(Offset? at) {
    if (_leaving || !_deskStep.takesFolders) return;
    if (at != null) stage.point(at);
    _clock.wake();
    _deskStep.hold(at);
  }

  void _dropFolder(DropDoneDetails details) {
    if (_leaving || !_deskStep.takesFolders) return;
    _clock.wake();
    _deskStep.drop([
      for (final file in details.files) file.path,
    ], details.localPosition);
  }

  // ---- the window

  Widget _buildDesk(Widget page) => Listener(
    onPointerDown: (_) => _desk.tabbed = false,
    child: DropTarget(
      enable: widget.setup != null,
      onDragEntered: (details) => _holdFolder(details.localPosition),
      onDragUpdated: (details) => _holdFolder(details.localPosition),
      onDragExited: (_) => _holdFolder(null),
      onDragDone: _dropFolder,
      child: FocusScope(
        node: _desk!.keys,
        autofocus: true,
        onKeyEvent: _onKey,
        child: MouseRegion(
          opaque: false,
          onExit: (_) => stage.point(null),
          child: page,
        ),
      ),
    ),
  );

  void _moveDeskFoot() {
    final desk = _desk!;
    desk.big
      ..target = _isWide(_open) ? 1 : 0
      ..step(stage.frame);
    desk.give.step(stage.frame);
    if (!desk.big.isResting || !desk.give.isResting) _foot.beat();
  }

  Widget _buildDeskFoot(BuildContext context) => ListenableBuilder(
    listenable: _foot,
    builder: (context, _) {
      final desk = _desk!;
      final step = _covering;
      final blend = segment(stage.now, _inkAt, _inkAt + .28);
      final from = _inkFrom ?? step;
      final ink = Color.lerp(from.ink, step.ink, blend)!;
      final ground = Color.lerp(from.background, step.background, blend)!;
      final begins = _made[OnboardingPage.welcome] != null;
      // On the very first page the foot waits for the picture.
      final come = _index > 0 || !begins
          ? 1.0
          : stage.rise(stage.now, after: 1.5, stiffness: 150, damping: .7);
      final k = desk.big.value;
      final wide = stage.sideBySide;
      final last = _open >= _pages.length - 1;
      final label = last ? l10n.onboardingOpenApp : step.action;
      final text = stage.text(
        label,
        size: 18,
        color: Colors.white,
        weight: FontWeight.w700,
      );
      final small = (text.width + 92).clamp(152.0, 300.0);
      _nextWidth.target = small;
      if (k > .98) _nextWidth.jump(small);
      final width = mix(
        _nextWidth.value,
        wide
            ? math.max(300, math.min(text.width * 1.17 + 120, 420))
            : math.min(math.max(360, text.width + 120), stage.columnWidth),
        k,
      );
      final height = mix(60, 72, k);
      final right = stage.width - (wide ? 64 : 34);
      final left = mix(right - _nextWidth.value, stage.wordsLeft, k);
      final top = mix(stage.barTop, _bigStep.buttonTop, k);
      desk.button = Offset(left + width / 2, top + height / 2);
      return Stack(
        children: [
          if (k < .58)
            _buildDeskLine(context, ink, 1 - k.clamp(0.0, 1.0) * 1.7, right),
          if (begins && widget.setup != null)
            _buildDeskRestore(Size(width, height)),
          Positioned(
            left: left,
            top: top + (1 - come) * 60,
            width: width,
            height: height,
            child: Opacity(
              opacity: (come * 2).clamp(0.0, 1.0),
              child: Transform.scale(
                scale: 1 - desk.give.value * .05,
                child: StageButton(
                  color: ink,
                  ink: ground,
                  radius: BorderRadius.circular(height / 2),
                  focusNode: desk.next,
                  onPressed: _next,
                  child: _buildDeskLabel(label, ground, mix(18, 21, k)),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _buildDeskLabel(
    String label,
    Color ink,
    double size,
  ) => AnimatedSwitcher(
    duration: stage.still ? Duration.zero : const Duration(milliseconds: 340),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(
          begin: Offset(
            0,
            animation.status == AnimationStatus.reverse ? -.35 : .35,
          ),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    ),
    child: Center(
      key: ValueKey(label),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                style: TextStyle(fontSize: size, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 11),
              // The key that does the same.
              DecoratedBox(
                decoration: BoxDecoration(
                  color: ink.withValues(alpha: .18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const SizedBox.square(
                  dimension: 25,
                  child: Icon(Icons.keyboard_return, size: 16),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  /// Beside the first button, or under it when its text is too long.
  Widget _buildDeskRestore(Size button) {
    final opacity =
        (1 - _position.value * 4).clamp(0.0, 1.0) *
        (_index > 0 || stage.still ? 1 : segment(stage.now, 1.9, 2.4));
    if (opacity <= .02) return const SizedBox.shrink();
    final whole = stage.sideBySide
        ? _stepAt(0).wordsWidth
        : stage.width - 30 - stage.wordsLeft;
    final beside = whole - button.width - 14;
    final text = stage.text(
      l10n.setupRestoreBackup,
      size: 17,
      color: Colors.white,
      weight: FontWeight.w600,
    );
    final fits = text.width + 36 <= beside * 1.12;
    return Positioned(
      left: stage.wordsLeft + (fits ? button.width + 14 : 0),
      top: _bigStep.buttonTop + (fits ? 12 : button.height + 6),
      width: fits ? beside : whole,
      height: 48,
      child: IgnorePointer(
        ignoring: _index > 0,
        child: Opacity(
          opacity: opacity,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _buildRestore(widget.setup!, _stepAt(0).ink, size: 17),
            ),
          ),
        ),
      ),
    );
  }

  /// The way back, how far the first run has come, and the way out of the
  /// tour. A click on the line goes to the step there.
  Widget _buildDeskLine(
    BuildContext context,
    Color ink,
    double opacity,
    double right,
  ) {
    final desk = _desk!;
    final count = _pages.length;
    final at = _position.value.clamp(0.0, count - 1.0);
    final tour = _pages.indexOf(OnboardingPage.extensions);
    final skips = tour < 0
        ? 0.0
        : segment(at, tour - .7, tour - .3) *
              (1 - segment(at, count - 1.7, count - 1.3));
    final font = stage.buttonFont(16);
    final skipWidth =
        stage.text(l10n.onboardingSkip, size: 16, color: Colors.white).width +
        38;
    final button = right - _nextWidth.value;
    final start = stage.sideBySide ? stage.wordsLeft - 14 : 30.0;
    final lineLeft = start + 72;
    final lineRight = button - 28 - skips * (skipWidth + 6);
    final width = math.max(40.0, lineRight - lineLeft);
    final hovered = desk.hovered;
    void hover(int? index) {
      if (desk.hovered == index) return;
      desk.hovered = index;
      _foot.beat();
    }

    int stepAt(double x) =>
        (x / width * (count - 1)).round().clamp(0, count - 1);

    final tip = hovered == null || hovered >= count
        ? null
        : _stepAt(hovered).title.replaceAll('\n', ' ');
    final tipWidth = tip == null
        ? 0.0
        : stage.text(tip, size: 14, color: Colors.white).width + 30;
    return Positioned.fill(
      child: Opacity(
        opacity: opacity.clamp(0.0, 1.0),
        child: Stack(
          children: [
            Positioned(
              left: start,
              top: stage.barTop + 2,
              width: 56,
              height: 56,
              child: IgnorePointer(
                ignoring: _index == 0,
                child: AnimatedOpacity(
                  opacity: _index == 0 ? 0 : 1,
                  duration: stage.still
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  child: IconButton(
                    onPressed: _index == 0 ? null : _back,
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).backButtonTooltip,
                    color: ink,
                    iconSize: 26,
                    icon: const Icon(Icons.arrow_back),
                  ),
                ),
              ),
            ),
            Positioned(
              left: lineLeft,
              top: stage.barTop + 10,
              width: width,
              height: 40,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                onHover: (event) => hover(stepAt(event.localPosition.dx)),
                onExit: (_) => hover(null),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTapUp: (details) => _go(stepAt(details.localPosition.dx)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: CustomPaint(
                      painter: _ProgressPainter(this, ink, length: 27),
                    ),
                  ),
                ),
              ),
            ),
            if (tip != null)
              Positioned(
                left: (lineLeft + hovered! / (count - 1) * width - tipWidth / 2)
                    .clamp(12.0, stage.width - tipWidth - 12),
                top: stage.barTop - 26,
                width: tipWidth,
                height: 32,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: ink,
                      shape: const StadiumBorder(),
                    ),
                    child: Center(
                      child: Text(
                        tip,
                        maxLines: 1,
                        style: stage
                            .buttonFont(14)
                            .copyWith(color: _covering.background),
                      ),
                    ),
                  ),
                ),
              ),
            if (skips > .02)
              Positioned(
                left: button - 18 - skipWidth,
                top: stage.barTop + 6,
                width: skipWidth,
                height: 48,
                child: IgnorePointer(
                  ignoring: skips < .5,
                  child: Opacity(
                    opacity: skips,
                    child: TextButton(
                      onPressed: skips < .5 ? null : () => _go(count - 1),
                      style: TextButton.styleFrom(
                        foregroundColor: ink,
                        disabledForegroundColor: ink,
                        minimumSize: const Size(48, 48),
                        padding: EdgeInsets.zero,
                        textStyle: font,
                      ),
                      child: Text(l10n.onboardingSkip, maxLines: 1),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
