# Home screen player widgets

Mornye includes a native home screen player for Android and iOS,
inspired by Apple Music. Widgets share the existing playback queue and audio
handler. They display the current artwork, track, artist, and playback state.

## Adding and customizing

- **Android:** open the launcher's widget picker and add **Mornye Player**.
  Resize it for a compact, horizontal, or large artwork layout. Every size at
  least 160 dp wide has previous, play/pause and next; a narrower one has
  play/pause alone. Open the widget's configuration to choose artwork colors,
  light, or dark, set how far the wallpaper shows through the background, and
  toggle the artist name. Its Layout choice draws the covers in a soft shape,
  with the songs that follow where there is room (Covers), adds times and more
  buttons (Detailed), or brings back the three layouts from before the progress
  line and the extras (Classic). Covers also has its own cover shape, which
  follows the app's setting until another one is picked. Reconfiguration
  availability depends on the launcher; *Settings > General > Notifications and
  widgets* opens it too.
- **Android, downloads:** **Mornye Downloads** shows the running songs in the
  same look and shares the editor.
- **iOS 17 or later:** add **Mornye Player** from the home screen widget
  gallery. Small includes play/pause; medium and large also include previous
  and next. Long-press and choose **Edit Widget** for the layout, cover shape,
  next songs, appearance and artist name. An iPad also offers a wide extra
  large size, and an iPhone with iOS 27 a tall one.
- **Style:** the Covers layout is drawn in the style of the app, Material or
  Mornye, unless *Widget style* in *Settings > General > Notifications and
  widgets* names one. In the Mornye style a widget is a card in the cover's
  color with one play/pause button and no previous or next. A song in its list
  has a play button of its own. With nothing loaded it shows what was played
  last, and the tall size always lists what was played lately. The Android
  editor then names this layout Mornye. Detailed and Classic look the same in
  both styles.
- Choose a track in the app first. Tap the widget's artwork or text to open
  the full player. An empty widget opens the app with transport disabled.

Artwork is a static thumbnail. Updates follow track and transport changes;
there is no continuous timer or animated artwork in the home screen widget.
The operating system controls when widget updates appear.

## Native integration

`PlayerWidgetService` publishes presentation data through
`com.zarz.mornye/player_widget`. Artwork loading discards stale results when
tracks change. Commands are serialized and publish the latest state before
acknowledging completion. A restored session starts paused and uses the same
audio handler as the app.

The published map also carries `style` (`material` or `mornye`), `accent` (the
Mornye accent color), the queue position `at` of every next song, and `recent`:
up to six albums or songs played lately. A map without them is drawn in the
Material style. Besides the transport commands a widget may send `queue:<at>`
to play that song of the queue and `recent:<id>` to play something from
`recent`.

Android uses `RemoteViews` and per-widget preferences. Controls call the active
Flutter engine. If the process has been killed, a control opens the activity to
restore the saved queue and execute the command.

iOS uses WidgetKit with `AudioPlaybackIntent`, shared between Runner and the
widget extension. Runner starts one headless-capable Flutter engine at process
launch; UIScene attaches the player interface to that same engine. This keeps
widget commands available before a foreground scene exists.
`player.json` and thumbnail images live in the shared App Group.
The widget does not receive audio files.
The extension target is embedded by Runner and inherits the app's build version.

For physical iOS builds, both Runner and PlayerWidget signing profiles need
the same App Group. The default is `group.com.zarz.mornye`. If using a different
bundle identifier, update `PLAYER_WIDGET_APP_GROUP` in all Runner configurations
and `ios/PlayerWidget/PlayerWidget.xcconfig`, together with the extension bundle ID.

Some sideloading tools append the signing team's ID to the App Group. Runner
and PlayerWidget recognize a single matching name in `ALTAppGroups`. When that
key is absent they also recognize the same suffix on the parent bundle ID.
iOS must grant both targets access to the shared directory. If signing removes
the permission, `widget_group_unavailable` can persist until the app and widget
are signed with a shared group again.

## Verification

- `flutter test test/player_widget_service_test.dart`
- `flutter analyze lib/services/player_widget_service.dart lib/main.dart`
- Build Runner for an iOS simulator and verify `PlayerWidget.appex` is embedded.
- For a sideloaded build, keep the widget extension installed. Play a track,
  return to the home screen and check that both title and artwork change
  when skipping to the next track from the widget.
- Build Android and run `PlayerWidgetTest` on an emulator to apply real
  `RemoteViews` for all layout sizes and themes.
- On devices, add widgets and check play/pause, skip, opening the player,
  cold launch, resizing, appearance, and cover changes while backgrounded.
