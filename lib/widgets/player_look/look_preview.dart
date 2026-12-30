import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_look/look_panel.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_look/look_queue.dart';

typedef LookOverlay = Widget Function(BuildContext context, LookFrame frame);

/// A player on its form's own page, drawn at any size: a picture of it for
/// lists, and the page a player is put together on.
class LookPreview extends StatelessWidget {
  const LookPreview({
    super.key,
    required this.look,
    required this.form,
    required this.app,
    this.held,
    this.overlay,
  });

  final PlayerLook look;
  final LookForm form;
  final ColorScheme app;

  /// As in [LookPlayer]. Only [overlay] takes touches.
  final String? held;
  final LookOverlay? overlay;

  static double aspectOf(LookForm form) => form.width / form.height;

  static Size sizeOf(LookForm form) => Size(form.width, form.height);

  @override
  Widget build(BuildContext context) {
    final header = LookHeader(
      leading: _Glyph(
        form == LookForm.computer ? Icons.close : Icons.keyboard_arrow_down,
      ),
      trailing: const [_Glyph(Icons.more_vert)],
      height: form == LookForm.computer ? 48 : 56,
    );
    final insets = EdgeInsets.only(
      top: look.isLock ? 0 : LookStage.headerOf(form) - header.height,
      bottom: LookStage.footOf(form, lock: look.isLock),
    );
    final overlay = this.overlay;
    return FittedBox(
      fit: BoxFit.cover,
      // The card changes width with every move. Keep the boundary on its
      // fixed page so the same drawing can slide under the changing clip.
      child: RepaintBoundary(
        child: SizedBox.fromSize(
          size: sizeOf(form),
          child: LookThemed(
            look: look,
            app: app,
            builder: (context, cover) => switch (look.layout) {
              LookLayout.queue => LookQueue(
                look: look,
                form: form,
                cover: cover,
                header: header,
                insets: insets,
                touches: false,
                overlay: overlay,
              ),
              LookLayout.panel => _PanelScene(
                look: look,
                form: form,
                app: app,
                cover: cover,
                overlay: overlay,
              ),
              _ => LookPlayer(
                look: look,
                form: form,
                cover: cover,
                header: look.isLock ? null : header,
                insets: insets,
                touches: false,
                editing: true,
                held: held,
                overlay: overlay,
              ),
            },
          ),
        ),
      ),
    );
  }
}

/// [LookPreview] as a mere picture.
class LookThumbnail extends StatelessWidget {
  const LookThumbnail({
    super.key,
    required this.look,
    required this.form,
    required this.app,
  });

  final PlayerLook look;
  final LookForm form;
  final ColorScheme app;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: ExcludeFocus(
        child: LookPreview(look: look, form: form, app: app),
      ),
    ),
  );
}

class _Glyph extends StatelessWidget {
  const _Glyph(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 48,
    child: AppIcon(icon, color: Theme.of(context).colorScheme.onSurfaceVariant),
  );
}

/// The app with the docked player on it.
class _PanelScene extends StatelessWidget {
  const _PanelScene({
    required this.look,
    required this.form,
    required this.app,
    required this.cover,
    this.overlay,
  });

  final PlayerLook look;
  final LookForm form;
  final ColorScheme app;
  final ColorScheme cover;
  final LookOverlay? overlay;

  @override
  Widget build(BuildContext context) {
    final phone = form == LookForm.phone;
    final panel = LookPanel(
      look: look,
      form: form,
      cover: cover,
      bottom: phone ? LookStage.footOf(form) : 0,
      touches: false,
      onMore: (_) {},
      onClose: phone ? null : () {},
      overlay: overlay,
    );
    return ColoredBox(
      color: app.surface,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            Positioned.fill(
              top: phone ? 104 : 72,
              left: phone ? 16 : 48,
              right: phone ? 16 : LookPanel.width + 40,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.navLibrary,
                    style: Theme.of(
                      context,
                    ).textTheme.headlineMedium!.copyWith(color: app.onSurface),
                  ),
                  const SizedBox(height: 28),
                  Expanded(
                    child: _Albums(app: app, across: phone ? 2 : 4),
                  ),
                ],
              ),
            ),
            if (phone)
              Positioned(left: 0, right: 0, bottom: 0, child: panel)
            else
              Positioned(
                right: LookPanel.room,
                top: form == LookForm.tablet ? 40 : 52,
                bottom: LookPanel.room,
                width: LookPanel.width,
                child: panel,
              ),
          ],
        ),
      ),
    );
  }
}

class _Albums extends StatelessWidget {
  const _Albums({required this.app, required this.across});

  final ColorScheme app;
  final int across;

  @override
  Widget build(BuildContext context) {
    final playback = LookPlayback.of(context);
    final covers = <String?>{
      for (final item in playback.next) item.artUri?.toString(),
      playback.artUri,
    }.toList();
    return GridView.count(
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: across,
      mainAxisSpacing: 28,
      crossAxisSpacing: 14,
      children: [
        for (var i = 0; i < across * 4; i++)
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: i < covers.length
                ? PlayerArtwork(
                    artUri: covers[i],
                    colorScheme: app,
                    cacheWidth: 300,
                    iconSize: 40,
                  )
                // Not every queue holds enough albums for a full page.
                : ColoredBox(color: app.surfaceContainerHigh),
          ),
      ],
    );
  }
}
