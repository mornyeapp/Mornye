import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:mornye/theme/app_motion.dart';

/// Retains visited tabs without scrolling their pages out of the viewport.
/// Give children stable keys so adding/removing a destination preserves state.
class LazyTabView extends StatefulWidget {
  const LazyTabView({
    super.key,
    required this.index,
    required this.children,
    this.preloadKeys = const {},
    this.fade,
  });

  final int index;
  final List<Widget> children;
  final Set<Key> preloadKeys;

  /// Cross-fades the tab left and the tab shown when set; null swaps them
  /// in one frame.
  final AppMotionSpec? fade;

  @override
  State<LazyTabView> createState() => _LazyTabViewState();
}

class _LazyTabViewState extends State<LazyTabView>
    with SingleTickerProviderStateMixin {
  final _mountedTabs = <Key>{};
  bool _preloadScheduled = false;
  late final _fade = AnimationController(vsync: this, value: 1)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && _leaving != null) {
        setState(() => _leaving = null);
      }
    });
  Curve? _curve;
  late Animation<double> _fadeIn = _fade;

  /// The tab kept underneath while the new tab fades in.
  Key? _leaving;

  Key _tabKey(int index) => widget.children[index].key ?? ValueKey(index);

  Set<Key> get _tabKeys => {
    for (var index = 0; index < widget.children.length; index++) _tabKey(index),
  };

  @override
  void initState() {
    super.initState();
    _mountedTabs.add(_tabKey(widget.index));
    _schedulePreload();
  }

  @override
  void didUpdateWidget(covariant LazyTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final left = oldWidget.index < oldWidget.children.length
        ? oldWidget.children[oldWidget.index].key ?? ValueKey(oldWidget.index)
        : null;
    _mountedTabs.retainAll(_tabKeys);
    final shown = _tabKey(widget.index);
    _mountedTabs.add(shown);
    final fade = widget.fade;
    if (left != shown) {
      if (fade == null ||
          fade.duration == Duration.zero ||
          !_tabKeys.contains(left)) {
        // Cleared first: the controller's completion must not set state here.
        _leaving = null;
        _fade.value = 1;
      } else {
        _leaving = left;
        if (fade.curve != _curve) {
          _curve = fade.curve;
          _fadeIn = _fade.drive(CurveTween(curve: fade.curve));
        }
        _fade.duration = fade.duration;
        _fade.forward(from: 0);
      }
    }
    _schedulePreload();
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  void _schedulePreload() {
    if (_preloadScheduled ||
        widget.preloadKeys
            .intersection(_tabKeys)
            .difference(_mountedTabs)
            .isEmpty) {
      return;
    }
    _preloadScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback(_preloadWhenIdle);
  }

  void _preloadWhenIdle(Duration _) {
    if (!mounted) return;
    final pending = widget.preloadKeys
        .intersection(_tabKeys)
        .difference(_mountedTabs);
    if (pending.isEmpty) {
      _preloadScheduled = false;
      return;
    }
    // Waiting for animation frames avoids the scheduler's busy idle-task loop.
    if (SchedulerBinding.instance.transientCallbackCount > 0) {
      SchedulerBinding.instance.addPostFrameCallback(_preloadWhenIdle);
      return;
    }
    _preloadScheduled = false;
    setState(() => _mountedTabs.addAll(pending));
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var index = 0; index < widget.children.length; index++)
          if (index != widget.index) _tab(index),
        // Compositing the new page over the old one needs one full-page
        // opacity layer. Keep the selected page above the old one both ways.
        _tab(widget.index),
      ],
    );
  }

  Widget _tab(int index) {
    final key = _tabKey(index);
    final shown = index == widget.index;
    final leaving = key == _leaving;
    final fadingIn = shown && _leaving != null;
    return Visibility(
      key: key,
      visible: shown || leaving,
      maintainState: true,
      maintainAnimation: true,
      maintainSize: true,
      child: IgnorePointer(
        ignoring: leaving,
        child: FadeTransition(
          opacity: fadingIn ? _fadeIn : kAlwaysCompleteAnimation,
          child: DecoratedBox(
            // A tab may rely on the shell for its background. During the
            // fade include that background so the tab below fades out too.
            decoration: BoxDecoration(
              color: fadingIn
                  ? Theme.of(context).scaffoldBackgroundColor
                  : null,
            ),
            child: ExcludeFocus(
              excluding: !shown,
              child: TickerMode(
                enabled: shown,
                child: HiddenTabMediaQuery(
                  hidden: !shown,
                  child: _mountedTabs.contains(key)
                      ? widget.children[index]
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps hidden tabs at their last visible size and padding, without a
/// keyboard, so only the tab on screen rebuilds. A shown tab gets them anew.
class HiddenTabMediaQuery extends StatefulWidget {
  const HiddenTabMediaQuery({
    super.key,
    required this.hidden,
    required this.child,
  });

  final bool hidden;
  final Widget child;

  @override
  State<HiddenTabMediaQuery> createState() => _HiddenTabMediaQueryState();
}

class _HiddenTabMediaQueryState extends State<HiddenTabMediaQuery> {
  Size? _visibleSize;
  EdgeInsets? _visiblePadding;
  EdgeInsets? _visibleViewPadding;

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    if (!widget.hidden || _visibleSize == null) {
      _visibleSize = data.size;
      _visiblePadding = data.padding;
      _visibleViewPadding = data.viewPadding;
    }
    return MediaQuery(
      data: data
          .copyWith(
            size: _visibleSize,
            padding: _visiblePadding,
            viewPadding: _visibleViewPadding,
          )
          .removeViewInsets(removeBottom: widget.hidden),
      child: widget.child,
    );
  }
}
