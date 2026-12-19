# Mornye desktop controls

Open **Settings > Keyboard Shortcuts** in Mornye Desktop. The built-in player
must be enabled to use playback controls. Global hotkeys and the local API
are independent and both start off. Mornye must be running.

## Keyboard shortcuts

1. Choose **In Mornye** to change a shortcut used while the app has focus.
   Choose **Global hotkeys** for a second shortcut that works while Mornye
   is minimized or another app has focus.
2. Click a command, press the keys together and select **Save**. Press
   Escape to cancel. **Clear** removes the binding. **Reset** restores
   the built-in shortcut on a customized in-app command.
3. For a global shortcut, use a function key or include Control, Alt,
   Command or the Windows key. Avoid shortcuts you use for editing text.
   The system may reserve certain combinations. If a binding fails,
   choose another. Escape and numbered navigation shortcuts are fixed.

Global controls cover play/pause, next, previous, volume up and down,
lyrics, shuffle and repeat. Windows and macOS use system hotkey
registration. Linux uses X11 key grabs or the
[XDG GlobalShortcuts portal](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.GlobalShortcuts.html)
on Wayland. A Wayland desktop may ask you to confirm or change a
combination. Without the portal, use the in-app controls or local API.

For simple Stream Deck buttons, add a **System > Hotkey** action in
Stream Deck and record the same combination as a Mornye global hotkey.
This works with the local API switched off.

## Stream Deck plugin

The plugin uses the [Stream Deck plugin protocol](https://docs.elgato.com/streamdeck/sdk/references/websocket/plugin/).
It targets Stream Deck 7.1 or later on Windows and macOS.

1. Double-click `com.zarz.mornye.streamDeckPlugin` and confirm installation.
2. In Mornye, enable **Local player API** in **Settings > Keyboard Shortcuts**.
   Select **Copy access token**.
3. Drag **Mornye > Player control** onto a key. Paste the token into the
   property inspector and select **Save token**. Choose the button action.
4. Add other buttons as needed. **Now Playing** shows the title, artist,
   progress and available artwork. Press it to play or pause. Other buttons
   can show the current volume, shuffle, repeat or lyrics state.

The plugin stores one token in Stream Deck's global plugin settings.
**Forget token** removes it there. Use **Replace access token** in Mornye
to invalidate the old token for all integrations, then copy and save the
new one. Keep the token out of screenshots, logs and shared profiles.

**Set token** means the token is missing or invalid. For **Offline**, check
that Mornye is open, the internal player is available and the API is on.
If Mornye cannot start the API, check that its system credential store is
available and another program is not using port 47821.

To build the installer from the repository root, run `sh tools/streamdeck/pack.sh`
with Node.js and npm installed. The script stages the app icons, validates
the plugin with the Elgato CLI and writes the installer in `build/streamdeck/`.
Run the plugin tests with `node --test tools/streamdeck/plugin.test.js`.
To exercise the actual plugin process and Rust HTTP server together with a
simulated Stream Deck host and player, set `MORNYE_DESKTOP_LIB` to the
absolute path of the newly built desktop library and set
`MORNYE_TEST_STREAM_DECK=1`. Stop any local player API using port 47821
and run `flutter test --no-pub test/local_player_api_test.dart`.

## Local API v1

The server listens only on `http://127.0.0.1:47821`. It does not require
Mornye Link. Every request needs the header `Authorization: Bearer <token>`.
The token grants access to current playback information and player controls.
Use a local application, with no browser Origin header, query string or
request body. Disable **Local player API** to close the listener.

These examples use a token already available as `MORNYE_TOKEN` in your shell.

```sh
curl -H "Authorization: Bearer $MORNYE_TOKEN" http://127.0.0.1:47821/v1/player
curl -X POST -H "Authorization: Bearer $MORNYE_TOKEN" http://127.0.0.1:47821/v1/playPause
```

| Method | Path | Result |
| --- | --- | --- |
| GET | `/v1/player` | Current player state |
| GET | `/v1/artwork` | `image` containing a PNG data URI up to 144 px or null |
| POST | `/v1/playPause`, `/v1/play`, `/v1/pause` | Toggle or request a specific playback state |
| POST | `/v1/next`, `/v1/previous` | Use the corresponding transport control |
| POST | `/v1/lyrics`, `/v1/showLyrics`, `/v1/hideLyrics` | Toggle, show or hide the lyrics panel |
| POST | `/v1/volumeUp`, `/v1/volumeDown` | Change player volume by five percentage points |
| POST | `/v1/shuffle` | Toggle shuffle |
| POST | `/v1/repeat` | Cycle from off to all to one and back to off |

A typical response to `GET /v1/player` looks like this.

```json
{
  "title": "Example track",
  "artist": "Example artist",
  "album": "Example album",
  "playing": true,
  "durationMs": 196000,
  "positionMs": 32400,
  "volume": 0.7,
  "lyrics": false,
  "shuffle": true,
  "repeat": "none",
  "artwork": null
}
```

Track fields and volume can be null. A non-null `artwork` value is an opaque
change identifier. Fetch artwork when it changes. Only images on disk or
in Mornye's cache are available. The plugin polls once a second while
buttons are visible and shares one status request across buttons.

A successful command returns HTTP 200 with `{"accepted":true}`. Playback
can change asynchronously. Read the next snapshot for the resulting state.
Errors include 400 for invalid request data, 401 for missing or incorrect
credentials, 403 for browser origins, 404 for unknown method and path
combinations and 503 when the player cannot answer.
