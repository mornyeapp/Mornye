# Downloads on a server

Mornye can start downloads on a Mornye server at home, such as Mornye for
Python on a NAS, instead of on the phone. The server downloads into its own
library while the phone follows the queue, and the songs show up in the
server's library when they are done. It works from a phone or tablet paired
with the server over Mornye Link.

No address, account or token has to be entered for it: the phone uses the
pairing it already has with the server (a pinned certificate and a key per
device).

## 1. Run Mornye on the NAS with Link on

The download queue a phone can use runs in Mornye for Python's `--web` mode,
the one meant for servers without a screen. Start it with Mornye Link on:

```yaml
services:
  mornye:
    image: ghcr.io/mornyeapp/mornye-python:latest
    command: ["--web", "--host", "0.0.0.0", "--port", "8000"]
    ports:
      - "8000:8000"
      - "47710:47710/tcp"   # Mornye Link, for the phone
    shm_size: "1gb"
    environment:
      MORNYE_REGISTRIES: "https://example.com/my-registry.json"
      MORNYE_WEB_TOKEN: "a-long-random-string"
      MORNYE_LINK: "1"
      MORNYE_LINK_PORT: "47710"
      MORNYE_DOWNLOAD_DIR: /app/downloads
      MORNYE_DATA_DIR: /home/mornye/.mornye
    volumes:
      - /srv/music/downloads:/app/downloads
      - /srv/mornye/data:/home/mornye/.mornye
    restart: unless-stopped
```

- `MORNYE_REGISTRIES` is required: without an extension registry the server
  has nothing to download with.
- `MORNYE_DOWNLOAD_DIR` must be a mounted folder, or downloads disappear when
  the container is recreated. It is also scanned into the library the phone
  sees.
- Keep `MORNYE_DATA_DIR` mounted: it holds the Link identity and the paired
  phones. Losing it means pairing again.
- In `--web-multiuser`, set `MORNYE_LINK_ACCOUNT` to the account whose
  library and downloads the phones should use. The phone sees and controls
  that account's downloads only.

The full list of variables, the Portainer file and the setup without Docker
are in Mornye for Python's guide:
[Docker & headless automation](https://github.com/mornyeapp/Mornye-Python/blob/main/docs/guide/docker.md)
and
[Mornye Link on a server](https://github.com/mornyeapp/Mornye-Python/blob/main/docs/guide/link-server.md).

The Mornye desktop app can also run downloads for a phone, but the job queue
with progress and controls described below needs a Mornye for Python server.

## 2. Pair the phone with the server

1. On the server, open a pairing window:

   ```bash
   docker exec <container> mornye link pair
   ```

   It prints a PIN, the certificate code and the server's addresses.
2. In Mornye, open **Settings → Mornye on other devices** and choose **Add
   computer**. Docker's network does not pass on discovery, so enter the
   server's LAN address if it is not listed.
3. Check that the certificate code matches the one the server printed, then
   enter the PIN. When the server allows pairing without a PIN, compare the
   code on both sides and approve the request there instead.

Away from home, the phone reaches the server through its public address once
one is set under the paired server (**Public address**). See the Mornye for
Python guide for the port forwarding it needs.


## 3. Pick the server for downloads

With one paired computer that can download, it runs every download and there
is nothing to choose.

With several (a NAS and a Mac, for example), open **Settings → Mornye on
other devices → Server for downloads**. The row shows only when at least two
paired computers can download. Its sheet lists **Automatic** and each of
those computers:

- choose the NAS, and downloads stay on it whatever device plays. Moving the
  music to the Mac in **Devices** does not move the downloads;
- **Automatic** (shown as *Automatic (NAS)* with the computer it picks) uses
  the computer that plays when it can download, else the first paired one
  that can.

A chosen computer that is no longer paired, or no longer downloads, falls
back to Automatic. Phones are never used for downloads.

## 4. Follow the queue: This device | Server

The **Downloads** page (in Library) gets a **This device | Server** switch
when a paired computer can download. **This device** is the phone's own
queue, as before. **Server** shows the server's:

- **The server** at the top: its name and a dot with *Connected*,
  *Reconnecting* or *Offline*. With more than one server that can download,
  **Change server** picks another (the same choice as *Server for
  downloads*). With none, *No download server* and **Pair a server**.
- **Jobs**: each album, playlist or set of songs sent from the phone is one
  job, with its cover, title, progress such as "7 of 12 tracks", how many
  were not found, the song downloading ("Now: …"), a progress bar and, for a
  failed job, why.
- **Pause, Resume, Cancel, Retry** buttons, only those the job's state
  allows, while the server is connected. Pausing lets the songs already
  downloading finish and starts no more; Cancel stops the job; Retry runs a
  failed or cancelled job again and skips the songs already on the server.
- **Tap a job** to see its songs and how each one ended: *Done*, *Already
  there*, *Failed*, *Waiting* or *Downloading*. Songs your Library already
  has carry the **In Library** badge.
- **Remove completed** hides finished jobs in the app on this phone. They
  stay in the server's own history, and a hidden job shows again if it runs
  again (retried from another device, for example).
- **Paste link**: send an album, playlist or song link for the server to
  download (*Download on NAS*).
- **Search to download**: opens Mornye's own search. The album and playlist
  pages it leads to offer the download on the server (see below). Nothing is
  searched on the server.

The **Devices** sheet still shows the server's latest downloads, one row
per job on a server with the job queue, and **Show all** leads here.

## 5. Download on the server from anywhere

While the server for downloads is paired, Mornye offers it by name, as
**Download on NAS**:

- in a song's menu;
- in the header of an album or playlist: a tap on **Download all** works as
  before, on this device. Hold it for **Download to**: *This device* or the
  server;
- in the quality picker, when Mornye asks for the quality before a download:
  **Download to** at the top. The server then uses its own extensions and
  Settings;
- with songs selected in an album, a playlist or the Library (also in
  Library search and folders): the selection bar sends only the chosen
  songs. The Search tab has no selection;
- on an artist's page, in the discography sheet: **Download discography on
  NAS**. With an artist from a service (Spotify, Deezer, Tidal, Qobuz) the
  server gets the artist's link; otherwise the phone sends the songs of the
  artist's albums;
- when a link is shared to Mornye from another app.

The phone sends the songs' details (title, artists, album, ISRC and so on),
not files: the server looks them up and downloads them with its own
extensions and quality settings. More than 500 songs go in several requests
of 500. A message such as "Queued 12 tracks on NAS" confirms it; **View**
opens the Server section of Downloads.

## 6. When a job finishes

- **Library**: the server scans the new files and tells the phone, which
  refreshes its view of the server's library, so the songs play over Link
  right away. If the server says nothing within 45 seconds, the phone rescans
  that server's library itself.
- **Alert**: "12 songs downloaded on NAS", "Download on NAS finished: 7
  downloaded, 5 not found" or "Download failed on NAS", with the job's name.
  It is a message at the bottom of the screen while Mornye is open, and a
  notification otherwise. A job that brought nothing new (every song was
  already there, or it was cancelled first) says nothing. Pairing a server
  does not replay the jobs it finished before. Turn the alerts off with
  **Settings → Mornye on other devices → Server download alerts**.
- **Save offline**: open a finished job in the Server section and tap
  **Save offline** (shown when the job downloaded songs). It copies the job's
  downloaded songs to the phone as one transfer on the Transfers page,
  leaving out the ones not found, and says how it went. Single songs can
  still be copied with **Save to this phone**, as for any other Link song.
  When the server offers it, the phone downloads each file straight from the
  server that holds the library, and falls back to the usual way if that
  fails.

## Limits

- The server takes at most 500 songs per request; the app splits larger
  selections for you.
- The phone lists the 100 most recent jobs.
- A server without the job queue (an older Mornye for Python, or the Mornye
  desktop app) still takes downloads. The Server section then groups its
  flat list by request, without Pause, Resume, Cancel or Retry, and says
  "Update Mornye on NAS to pause, resume and retry downloads." It sends no
  alerts when jobs finish. Every part of this page checks what the server
  announces, so nothing breaks with an older one.
- A phone paired as a host keeps no download queue for other phones.
- **Save offline** finds a job's songs in the server's list of its 200 most
  recent downloaded songs, so on an old, large job it may save only part of
  them.

## Troubleshooting

| What you see | What to check |
| --- | --- |
| No **This device \| Server** switch in Downloads | No paired computer announces downloads. The server must run `--web` with `MORNYE_LINK=1`; check **Settings → Mornye on other devices**. |
| The server is not found when pairing | Docker's bridge network does not pass discovery. Enter the LAN address and port 47710, or use `network_mode: host` on Linux. |
| Downloads go to the wrong computer | Choose it under **Server for downloads**, or with **Change server** in the Server section. |
| No *Download on* in a menu | No paired computer can download, or the paired device is a phone. |
| Jobs have no buttons and a note to update | The server is older than the job queue. Update Mornye for Python. |
| The buttons do nothing | The server is offline or reconnecting; they work again once it is connected. |
| Every job fails at once | The server has no extension registry (`MORNYE_REGISTRIES`) or no provider for those songs. Its web page shows the error. |
| Finished songs do not appear in the library | The download folder must be inside the scanned folders (`MORNYE_DOWNLOAD_DIR` always is). Scans run at most every 30 seconds. |
| No alert when a job finishes | Check **Server download alerts** and the system's notification permission for Mornye. Older servers send no alerts. |

See also: [Network storage](../NETWORK_STORAGE.md) for playing and
downloading to SMB and WebDAV folders directly from the phone.
