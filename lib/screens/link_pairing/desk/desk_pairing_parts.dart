part of 'desk_pairing_page.dart';

/// The page's one button: Pair again, or Done.
class _PageButton extends StatelessWidget {
  const _PageButton({
    required this.buttonKey,
    required this.label,
    required this.color,
    required this.ink,
    required this.style,
    required this.onPressed,
    this.focusNode,
  });

  final Key buttonKey;
  final String label;
  final Color color;
  final Color ink;
  final TextStyle style;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.bottomStart,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: StageButton(
        key: buttonKey,
        color: color,
        ink: ink,
        radius: BorderRadius.circular(24),
        focusNode: focusNode,
        onPressed: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
          child: Text(
            label,
            style: style.copyWith(
              color: ink,
              fontSize: 15.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    ),
  );
}

/// [text] with the [part] that matters standing out.
class _Stressed extends StatelessWidget {
  const _Stressed(this.text, this.part, this.style);

  final String text;
  final String part;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final at = part.isEmpty ? -1 : text.indexOf(part);
    if (at < 0) return Text(text, style: style);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: text.substring(0, at)),
          TextSpan(
            // Its two halves stay on one line.
            text: part.replaceAll(' ', '\u00A0'),
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          TextSpan(text: text.substring(at + part.length)),
        ],
      ),
      style: style,
    );
  }
}

/// Words that rise into their place, and fade once a phone is connected.
class _Rise extends StatelessWidget {
  const _Rise({
    required this.scene,
    required this.at,
    required this.child,
    this.joined = false,
  });

  final DeskPairingScene scene;
  final double at;
  final bool joined;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: scene,
    child: child,
    builder: (context, child) {
      final leave = 1 - segment(scene.closing, 0, .2);
      final come =
          leave *
          easeOut(segment(joined ? scene.joined : scene.opened, at, at + .4));
      return Opacity(
        opacity: come,
        child: Transform.translate(
          offset: Offset(0, (1 - come) * 18),
          child: child,
        ),
      );
    },
  );
}

/// The words of the code, which leave once a phone is connected.
class _FadeAway extends StatelessWidget {
  const _FadeAway({
    required this.scene,
    required this.leaving,
    required this.child,
  });

  final DeskPairingScene scene;
  final bool leaving;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: scene,
    child: IgnorePointer(
      ignoring: leaving,
      child: ExcludeFocus(
        excluding: leaving,
        child: ExcludeSemantics(excluding: leaving, child: child),
      ),
    ),
    builder: (context, child) =>
        Opacity(opacity: 1 - segment(scene.joined, 0, .2), child: child),
  );
}

/// One text after another in the same place.
class _Turning extends StatelessWidget {
  const _Turning({
    required this.text,
    required this.width,
    required this.style,
  });

  final String text;
  final double width;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => _Swap(
    child: ConstrainedBox(
      key: ValueKey(text),
      constraints: BoxConstraints(maxWidth: width),
      child: Semantics(liveRegion: true, child: Text(text, style: style)),
    ),
  );
}

class _Swap extends StatelessWidget {
  const _Swap({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220),
    layoutBuilder: (current, leaving) => Stack(
      alignment: AlignmentDirectional.topStart,
      children: [
        for (final child in leaving)
          IgnorePointer(
            key: child.key,
            child: ExcludeFocus(child: ExcludeSemantics(child: child)),
          ),
        ?current,
      ],
    ),
    child: child,
  );
}
