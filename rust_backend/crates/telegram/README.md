# Telegram sync

Mirrors a music folder to your own Telegram account and restores it on another
device. Open **Settings → Telegram sync**.

## How it works

- Each song is sent to **Saved Messages** as a document. The caption holds a
  small JSON record (`#mornyesync`, relative path, size, SHA-256), and that
  caption is the only index. A second device signed in to the same account
  rebuilds the folder tree from it. There is no server of ours.
- Songs are matched by content hash, so renaming or moving a file does not send
  it again, and a second run with nothing new transfers nothing.
- The app signs in as **you** over MTProto (the `grammers` crate, no TDLib
  binary). Bots could not do this: a bot downloads at most 20 MB, and many
  FLAC files are larger. Files up to 2 GB work in both directions.

## Setup

1. Create an API ID and API hash at <https://my.telegram.org> under *API
   development tools*. They are yours; the app ships none.
2. Enter them on the Telegram sync page. They are stored in the platform secure
   store (Keychain, Keystore and the like), never in the app's preferences.
3. Sign in with your phone number, the code Telegram sends, and your two-step
   password if you set one.
4. Choose the music folder and a direction, then **Sync now**.

## Safety

- The session file (`telegram/session.json` in the app support directory) holds
  an authorization key, which is as good as a password for the account. It is
  written with owner-only permissions where the platform supports them. Use
  *Sign out of Telegram* to revoke it and delete the file.
- Names and paths in the chat are untrusted. A download is refused if its path
  is absolute or contains `..`, written to a `.part` file, checked against the
  recorded SHA-256, and only then moved into place. A name already taken locally
  gets a numbered copy (`song (2).mp3`); local files are never overwritten.
- Only audio files are sent. Symbolic links are not followed.
- Telegram rate-limits heavy use. A failed song is listed on the page and
  retried on the next run.

## Platform status

| Platform | Backend wiring |
| --- | --- |
| Desktop (Linux, macOS, Windows) | `dispatch.rs` → `crates/telegram` |
| Android | `TelegramHostPlugin.kt` → `TelegramBridge` (`crates/mobile`) |
| iOS | not wired yet; the page reports that sync is unavailable |

On Android the folder picker must return a plain path: the Rust backend reads
the filesystem directly and cannot open `content://` tree URIs.

## Code

- `rust_backend/crates/telegram`: sync engine (`scan`, `plan`, `engine`), the
  Telegram transport (`tg`), file session (`session_store`) and the JSON
  `service` shared by desktop and mobile.
- `lib/services/telegram`, `lib/providers/telegram_sync_provider.dart`,
  `lib/screens/settings/telegram_sync_page.dart`: Dart side.
