import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/library_layout.dart';
import 'package:mornye/screens/audiobooks/audiobooks_screen.dart';
import 'package:mornye/screens/podcasts/podcasts_screen.dart';
import 'package:mornye/screens/radio/radio_screen.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart';
import 'package:mornye/widgets/audiobooks/audiobooks_view.dart';
import 'package:mornye/widgets/podcasts/podcasts_view.dart';
import 'package:mornye/widgets/radio/radio_view.dart';

/// The icon of a Library entry in [LibrarySection.otherAudio]. Mornye gets
/// its own glyph where the shared icon map has none.
IconData libraryOtherAudioIcon(
  LibrarySection section, {
  required bool mornye,
}) => switch (section) {
  LibrarySection.audiobooks => audiobookIcon(mornye: mornye),
  LibrarySection.radio =>
    mornye ? CupertinoIcons.dot_radiowaves_left_right : Icons.radio_outlined,
  _ => mornye ? CupertinoIcons.antenna_radiowaves_left_right : Icons.podcasts,
};

/// The name of a Library entry in [LibrarySection.otherAudio].
String libraryOtherAudioLabel(AppLocalizations l10n, LibrarySection section) =>
    switch (section) {
      LibrarySection.audiobooks => l10n.libraryAudiobooks,
      LibrarySection.radio => l10n.libraryLiveRadio,
      _ => l10n.libraryPodcasts,
    };

/// The page of [section] inside the Material Library pager, under the
/// pager's own header.
Widget libraryOtherAudioView(LibrarySection section) => switch (section) {
  LibrarySection.audiobooks => const AudiobooksView(showHeader: false),
  LibrarySection.radio => const RadioView(showHeader: false),
  _ => const PodcastsView(showHeader: false),
};

/// The page of [section] on its own, as Mornye and the desktop open it.
Widget libraryOtherAudioScreen(LibrarySection section) => switch (section) {
  LibrarySection.audiobooks => const AudiobooksScreen(),
  LibrarySection.radio => const RadioScreen(),
  _ => const PodcastsScreen(),
};
