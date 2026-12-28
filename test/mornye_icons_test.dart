import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/mornye_icons.dart';

void main() {
  test('repeated lookups return the first glyph for each icon', () {
    final expected = {
      Icons.extension: CupertinoIcons.square_grid_2x2,
      Icons.grid_view_rounded: CupertinoIcons.square_grid_2x2,
      Icons.palette_outlined: CupertinoIcons.paintbrush,
      // The first pattern wins for an icon listed twice.
      Icons.library_music: CupertinoIcons.music_note_list,
      Icons.monitor_heart_outlined: CupertinoIcons.waveform_path_ecg,
      Icons.folder_open: CupertinoIcons.folder,
      Icons.drive_file_move_outlined: CupertinoIcons.folder,
      Icons.computer: CupertinoIcons.desktopcomputer,
      Icons.campaign_outlined: CupertinoIcons.speaker_2,
      Icons.telegram: CupertinoIcons.paperplane,
      // Podcasts, stations and books each keep a glyph of their own.
      Icons.podcasts: CupertinoIcons.antenna_radiowaves_left_right,
      Icons.radio_outlined: CupertinoIcons.dot_radiowaves_left_right,
      Icons.auto_stories_outlined: CupertinoIcons.book,
      // The log's follow toggle.
      Icons.vertical_align_bottom: CupertinoIcons.arrow_down_to_line,
      Icons.vertical_align_center: CupertinoIcons.arrow_up_arrow_down,
      // Unmapped Material and Cupertino icons pass through.
      Icons.looks_one_outlined: Icons.looks_one_outlined,
      Icons.filter_9_plus: Icons.filter_9_plus,
      CupertinoIcons.heart: CupertinoIcons.heart,
    };
    for (final pass in [1, 2]) {
      for (final MapEntry(key: icon, value: glyph) in expected.entries) {
        expect(mornyeIconFor(icon), glyph, reason: 'pass $pass: $icon');
      }
    }
    expect(
      mornyeIconFor(Icons.podcasts),
      isNot(mornyeIconFor(Icons.mic_none)),
      reason: 'Artists show the microphone',
    );
    final back = mornyeIconFor(Icons.arrow_back);
    expect(mornyeIconFor(Icons.arrow_back), same(back));
    expect(back.matchTextDirection, isTrue);
  });
}
