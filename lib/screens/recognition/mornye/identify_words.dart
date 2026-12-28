import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/recognition/mornye/identify_form.dart';
import 'package:mornye/theme/app_motion.dart';

/// Shows [child] in place of what was there before: the old goes at once, and
/// the new comes in once it has gone. [value] names what is shown.
class IdentifySwap extends StatelessWidget {
  const IdentifySwap({super.key, required this.value, required this.child});

  final Object value;
  final Widget child;

  static const _in = Duration(milliseconds: 260);
  static const _out = Duration(milliseconds: 100);

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MotionPace.duration(_in),
    reverseDuration: MotionPace.duration(_out),
    switchInCurve: const Interval(.24, 1, curve: Curves.easeOut),
    layoutBuilder: (current, previous) => Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        for (final child in previous)
          Positioned(
            key: child.key,
            top: 0,
            left: 0,
            right: 0,
            child: ExcludeSemantics(child: IgnorePointer(child: child)),
          ),
        ?current,
      ],
    ),
    child: KeyedSubtree(key: ValueKey(value), child: child),
  );
}

/// Makes the lines of a text about as long as each other, so that no single
/// word is left over on the last one.
class IdentifyEven extends SingleChildRenderObjectWidget {
  const IdentifyEven({super.key, required Text super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderEven();
}

class _RenderEven extends RenderProxyBox {
  BoxConstraints _narrow(BoxConstraints constraints) {
    final text = child;
    final room = constraints.loosen();
    if (text == null ||
        !room.hasBoundedWidth ||
        text.getMaxIntrinsicWidth(double.infinity) <= room.maxWidth) {
      return room;
    }
    final height = text.getDryLayout(room).height;
    var narrow = room.maxWidth / 2;
    var wide = room.maxWidth;
    while (wide - narrow > 4) {
      final width = (narrow + wide) / 2;
      if (text.getDryLayout(room.copyWith(maxWidth: width)).height > height) {
        narrow = width;
      } else {
        wide = width;
      }
    }
    return room.copyWith(maxWidth: wide);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    child?.getDryLayout(_narrow(constraints)) ?? Size.zero,
  );

  @override
  void performLayout() {
    child?.layout(_narrow(constraints), parentUsesSize: true);
    size = constraints.constrain(child?.size ?? Size.zero);
  }
}

/// What the page says: a title and what goes with it.
class IdentifyWords extends StatelessWidget {
  const IdentifyWords({
    super.key,
    required this.form,
    required this.title,
    this.message,
    this.artist,
    this.about,
  });

  final IdentifyForm form;
  final String title;

  /// A sentence under the title, or a song's artist and album.
  final String? message;
  final String? artist;
  final String? about;

  @override
  Widget build(BuildContext context) {
    final align = form.isSheet ? TextAlign.center : TextAlign.start;
    final gap = form == IdentifyForm.computer ? 1.0 : 3.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: form.isSheet
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: form.title(context),
          ),
        ),
        if (message case final message?)
          Padding(
            padding: EdgeInsets.only(top: gap),
            child: IdentifyEven(
              child: Text(
                message,
                textAlign: align,
                style: form.message(context),
              ),
            ),
          ),
        if (artist case final artist?)
          Text(
            artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: form.artist(context),
          ),
        if (about case final about? when about.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Text(
              about,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
              style: form.about(context),
            ),
          ),
      ],
    );
  }
}
