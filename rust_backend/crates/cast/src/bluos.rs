//! BluOS Custom Integration API v1.7, sections 1 to 4. The player pulls a
//! custom stream from our media server. Its own play queue is left intact.
//! /Play?url starts immediately, so a paused load is staged here until Play.

use crate::discovery::{Device, Kind};
use crate::http;
use crate::sender::Emit;
use crate::session::{Commands, Control, Remote};
use crate::status::{self, Status, state};
use crate::xml::{self, Element};
use ::http::Method;
use mdns_sd::ResolvedService;
use std::net::{IpAddr, SocketAddr};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::time::{self, Instant};
use url::Url;

const CONTROL_TIMEOUT: Duration = Duration::from_secs(6);
const POLL_SECONDS: u64 = 60;
const POLL_SPACING: Duration = Duration::from_secs(1);
const INVALID: &str = "The player sent an unexpected BluOS response";
const UNREACHABLE: &str = "The BluOS player did not respond";
const REFUSED: &str = "BLUOS_AUDIO_REFUSED";

/// _musc and _musp can refer to the same endpoint. A multi-zone unit
/// presents several players at one address, each with its own port.
pub(crate) fn device(service: &ResolvedService) -> Option<Device> {
    let name = mdns_sd::instance_name_unescaped(&service.fullname);
    endpoint(
        &name,
        service.port,
        service.addresses.iter().map(|a| a.to_ip_addr()),
    )
}

/// The same address and naming rules apply to the system Bonjour browser.
pub(crate) fn endpoint(
    name: &str,
    port: u16,
    addresses: impl Iterator<Item = IpAddr>,
) -> Option<Device> {
    let name = name.trim();
    if name.is_empty() || name.len() > 63 || name.chars().any(char::is_control) || port == 0 {
        return None;
    }
    let ip = addresses
        .filter(
            |address| matches!(address, IpAddr::V4(ip) if ip.is_private() || ip.is_link_local()),
        )
        .min()?;
    Some(Device::new(
        Kind::Bluos,
        &format!("bluos:{ip}:{port}"),
        name,
        "",
        ip,
        port,
    ))
}

/// All requests stay on the chosen socket address. Do not follow redirects
/// or include a request or response in errors: either may carry a media URL.
async fn get(
    addr: SocketAddr,
    path: &str,
    args: &[(&str, &str)],
    timeout: Duration,
) -> Result<Element, String> {
    let mut url = Url::parse(&format!("http://{addr}/{path}")).map_err(|_| INVALID)?;
    if !args.is_empty() {
        url.query_pairs_mut().extend_pairs(args.iter().copied());
    }
    let reply = http::request(Method::GET, &url, &[], String::new(), 128 * 1024, timeout)
        .await
        .map_err(|_| UNREACHABLE)?;
    if path == "Play" && reply.status == ::http::StatusCode::UNSUPPORTED_MEDIA_TYPE {
        return Err(REFUSED.into());
    }
    if !reply.status.is_success() {
        return Err("The BluOS player rejected the request".into());
    }
    let mut document = xml::parse(&reply.body);
    if document.children.len() != 1 {
        return Err(INVALID.into());
    }
    Ok(document.children.remove(0))
}

fn level(raw: &str, muted: bool) -> Option<f64> {
    // A fixed line output reports -1. Do not offer a slider for it.
    let value = raw.trim().parse::<u8>().ok().filter(|v| *v <= 100)?;
    Some(if muted { 0.0 } else { f64::from(value) / 100.0 })
}

fn player_state(value: &str) -> i64 {
    match value {
        "play" | "stream" => state::PLAYING,
        "pause" => state::PAUSED,
        "stop" => state::IDLE,
        "connecting" | "buffering" => state::BUFFERING,
        _ => state::UNKNOWN,
    }
}

async fn transport(addr: SocketAddr, path: &str, args: &[(&str, &str)]) -> Result<i64, String> {
    let root = get(addr, path, args, CONTROL_TIMEOUT).await?;
    let state = player_state(root.text.trim());
    if !root.is("state") || state == state::UNKNOWN {
        return Err(INVALID.into());
    }
    Ok(state)
}

struct Report {
    etag: String,
    state: i64,
    volume: Option<f64>,
    seconds: Option<f64>,
    length: Option<f64>,
    seekable: bool,
    /// Opaque. Only compare values across reports, never dereference it.
    stream: Option<String>,
    in_queue: bool,
}

impl Report {
    fn parse(root: &Element) -> Result<Self, String> {
        let etag = root
            .attribute("etag")
            .filter(|s| !s.is_empty() && s.len() <= 512);
        if !root.is("status") || root.text_of("state").is_empty() {
            return Err(INVALID.into());
        }
        let seconds = |name| root.text_of(name).parse::<u32>().ok().map(f64::from);
        let length = seconds("totlen").filter(|value| *value > 0.0);
        let stream = root.child("streamUrl").map(|entry| entry.text.clone());
        Ok(Self {
            etag: etag.ok_or(INVALID)?.to_owned(),
            state: player_state(root.text_of("state")),
            volume: level(root.text_of("volume"), root.text_of("mute") == "1"),
            seconds: seconds("secs"),
            length,
            seekable: length.is_some() && root.text_of("canSeek") == "1",
            in_queue: stream.is_none() && root.text_of("song").parse::<u32>().is_ok(),
            stream,
        })
    }

    async fn read(addr: SocketAddr, etag: Option<&str>) -> Result<Self, String> {
        let root = match etag {
            Some(tag) => {
                get(
                    addr,
                    "Status",
                    &[("timeout", &POLL_SECONDS.to_string()), ("etag", tag)],
                    Duration::from_secs(POLL_SECONDS) + CONTROL_TIMEOUT,
                )
                .await?
            }
            None => get(addr, "Status", &[], CONTROL_TIMEOUT).await?,
        };
        Self::parse(&root)
    }
}

pub(crate) async fn connect(
    mut device: Device,
    status: Arc<Mutex<Status>>,
    emit: Emit,
) -> Result<Remote, String> {
    let addr = SocketAddr::new(device.host, device.port);
    let sync = get(addr, "SyncStatus", &[], CONTROL_TIMEOUT).await?;
    if !sync.is("SyncStatus") {
        return Err(INVALID.into());
    }
    if sync.attribute("initialized") == Some("false") {
        return Err("BLUOS_SETUP_REQUIRED".into());
    }
    if sync.child("master").is_some() {
        // Only secondaries publish master. Never follow its address or
        // silently redirect playback to another member of the group.
        return Err("BLUOS_PRIMARY_REQUIRED".into());
    }
    if let Some(name) = sync
        .attribute("name")
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        device.name = name.to_owned();
    }
    let started = Instant::now();
    let initial = Report::read(addr, None).await?;
    let actor = Player {
        addr,
        status,
        emit,
        song: None,
        etag: initial.etag,
    };
    actor.update(|status| status.start(device, initial.volume));
    let (remote, commands) = Remote::channel();
    tokio::spawn(actor.run(commands, started + POLL_SPACING));
    Ok(remote)
}

#[derive(Default)]
struct Song {
    url: String,
    /// Only set once this app has successfully started the stream.
    active: bool,
    stream: Option<String>,
    seekable: bool,
    start_at: Option<f64>,
}

struct Player {
    addr: SocketAddr,
    status: Arc<Mutex<Status>>,
    emit: Emit,
    song: Option<Song>,
    etag: String,
}

impl Player {
    fn update(&self, change: impl FnOnce(&mut Status)) {
        let snapshot = {
            let mut status = self.status.lock().expect("cast status");
            change(&mut status);
            status.snapshot()
        };
        (self.emit)("castStatus", snapshot);
    }

    async fn run(mut self, mut commands: Commands, mut next: Instant) {
        let mut progress = time::interval(Duration::from_millis(500));
        progress.set_missed_tick_behavior(time::MissedTickBehavior::Skip);
        let mut failures = 0;
        loop {
            // A control cancels the outstanding read. Its stale reply must
            // never overwrite a new song, pause or seek. Progress ticks do
            // not cancel the read or cause any network traffic.
            let addr = self.addr;
            let tag = self.etag.clone();
            let poll = async {
                time::sleep_until(next).await;
                next = Instant::now() + POLL_SPACING;
                Report::read(addr, Some(&tag)).await
            };
            tokio::pin!(poll);
            loop {
                tokio::select! {
                    report = &mut poll => {
                        match report {
                            Ok(report) => {
                                failures = 0;
                                if !self.accept(report).await {
                                    self.update(|s| s.end("The BluOS player changed source"));
                                    return;
                                }
                            }
                            Err(reason) => {
                                failures += 1;
                                if failures >= 3 {
                                    self.update(|s| s.end(reason));
                                    return;
                                }
                            }
                        }
                        break;
                    }
                    command = commands.recv() => {
                        let Some((control, reply)) = command else {
                            self.update(|s| s.connected = false);
                            return;
                        };
                        if matches!(control, Control::Disconnect) {
                            let result = self.stop().await;
                            self.update(|s| s.connected = false);
                            let _ = reply.send(result);
                            return;
                        }
                        if reply.is_closed() {
                            continue;
                        }
                        let result = self.command(control).await;
                        let _ = reply.send(result);
                        break;
                    }
                    _ = progress.tick() => {
                        let snapshot = {
                            let status = self.status.lock().expect("cast status");
                            (status.player_state == state::PLAYING).then(|| status.snapshot())
                        };
                        if let Some(snapshot) = snapshot {
                            (self.emit)("castStatus", snapshot);
                        }
                    }
                }
            }
        }
    }

    async fn command(&mut self, control: Control) -> Result<(), String> {
        match control {
            Control::Load(item) => {
                self.stop().await?;
                let duration = item.duration_seconds();
                self.song = Some(Song {
                    url: item.url,
                    ..Song::default()
                });
                self.update(|s| s.begin_item(item.token, duration));
            }
            Control::Play => self.play().await?,
            Control::Pause => {
                if self.song.as_ref().is_some_and(|song| song.active) {
                    let result = transport(self.addr, "Pause", &[]).await?;
                    if result != state::PAUSED && result != state::IDLE {
                        return Err("The BluOS player could not pause".into());
                    }
                    if result == state::IDLE {
                        self.song.as_mut().expect("active song").active = false;
                    }
                    self.update(|s| {
                        s.report(s.position_seconds());
                        s.player_state = state::PAUSED;
                    });
                }
            }
            Control::Seek(seconds) => {
                let song = self.song.as_mut().ok_or("No audio is loaded")?;
                let (paused, length) = {
                    let s = self.status.lock().expect("cast status");
                    (s.player_state == state::PAUSED, s.duration)
                };
                if song.active && !song.seekable {
                    return Err("Seeking is unavailable for this BluOS stream".into());
                }
                let mut target = seconds.max(0.0).floor();
                if length > 0.0 {
                    target = target.min(length.floor());
                }
                // /Play?seek starts playback. Scrubbing a paused track
                // must stay silent until the listener explicitly resumes.
                if !song.active || paused {
                    song.start_at = Some(target);
                } else {
                    seek(self.addr, target).await?;
                }
                self.update(|s| s.report(target));
            }
            Control::Volume(value) => {
                if self.status.lock().expect("cast status").volume.is_none() {
                    return Err("This BluOS player has no volume control".into());
                }
                let percent = (value.clamp(0.0, 1.0) * 100.0).round() as u8;
                let result = get(
                    self.addr,
                    "Volume",
                    &[("level", &percent.to_string()), ("tell_slaves", "0")],
                    CONTROL_TIMEOUT,
                )
                .await?;
                if !result.is("volume") {
                    return Err(INVALID.into());
                }
                let volume = level(&result.text, result.attribute("mute") == Some("1"));
                self.update(|s| s.volume = volume);
            }
            Control::Stop => {
                self.stop().await?;
                self.update(|s| {
                    s.token = None;
                    s.player_state = state::IDLE;
                    s.idle_reason = None;
                    s.report(0.0);
                });
            }
            Control::Disconnect => unreachable!("handled by the command loop"),
        }
        Ok(())
    }

    async fn play(&mut self) -> Result<(), String> {
        let song = self.song.as_mut().ok_or("No audio is loaded")?;
        let result = if !song.active {
            let result = transport(self.addr, "Play", &[("url", &song.url)]).await?;
            if !matches!(result, state::PLAYING | state::BUFFERING) {
                return Err(REFUSED.into());
            }
            song.active = true;
            song.stream = None;
            song.seekable = false;
            result
        } else if song.seekable
            && let Some(seconds) = song.start_at
        {
            seek(self.addr, seconds).await?;
            song.start_at = None;
            state::PLAYING
        } else {
            if self.status.lock().expect("cast status").player_state != state::PAUSED {
                return Ok(());
            }
            transport(self.addr, "Play", &[]).await?
        };
        if !matches!(result, state::PLAYING | state::BUFFERING) {
            return Err(REFUSED.into());
        }
        self.update(|s| {
            s.report(if s.idle_reason.is_some() {
                0.0
            } else {
                s.current_time
            });
            s.idle_reason = None;
            s.player_state = result;
        });
        Ok(())
    }

    async fn stop(&mut self) -> Result<(), String> {
        if self.song.as_ref().is_some_and(|song| song.active)
            && transport(self.addr, "Stop", &[]).await? != state::IDLE
        {
            return Err("The BluOS player could not stop".into());
        }
        self.song = None;
        Ok(())
    }

    /// A different source chosen on the receiver ends our control without
    /// stopping the new audio. Never adopt what was playing on connection.
    async fn accept(&mut self, report: Report) -> bool {
        self.etag = report.etag;
        let Some(song) = self.song.as_mut().filter(|s| s.active) else {
            if self.status.lock().expect("cast status").volume != report.volume {
                self.update(|s| s.volume = report.volume);
            }
            return true;
        };

        if report.state == state::IDLE {
            song.active = false;
            song.start_at = None;
            // A manual stop must not advance the app's queue. Some players
            // reset secs to zero on completion, so include elapsed play time.
            self.update(|s| {
                let position = s.position_seconds().max(report.seconds.unwrap_or_default());
                if s.player_state == state::BUFFERING {
                    s.idle_reason = Some(status::ERROR.into());
                    s.report(0.0);
                } else if s.player_state == state::PLAYING
                    && s.duration > 0.0
                    && position >= (s.duration - 1.5).max(s.duration * 0.5)
                {
                    s.idle_reason = Some(status::FINISHED.into());
                    s.report(s.duration);
                } else {
                    s.report(0.0);
                }
                s.player_state = state::IDLE;
                s.volume = report.volume;
            });
            return true;
        }

        let mut seconds = report.seconds;
        if matches!(report.state, state::PLAYING | state::PAUSED) {
            if report.in_queue || (song.stream.is_some() && song.stream != report.stream) {
                return false;
            }
            song.stream = report.stream;
            song.seekable = report.seekable;
            if let Some(target) = song.start_at {
                if report.state == state::PAUSED {
                    seconds = Some(target);
                } else {
                    // An initial position can arrive before Play. Check the
                    // stream's own capabilities before attempting that seek.
                    song.start_at = None;
                    if report.seekable
                        && target > 0.0
                        && let Some(length) = report.length
                        && seek(self.addr, target.min(length)).await.is_ok()
                    {
                        seconds = Some(target.min(length));
                    } else {
                        seconds = Some(seconds.unwrap_or_default());
                    }
                }
            }
        }
        self.update(|s| {
            s.volume = report.volume;
            if let Some(length) = report.length {
                s.duration = length;
            }
            if report.state != state::UNKNOWN {
                s.report(seconds.unwrap_or_else(|| s.position_seconds()));
                s.player_state = report.state;
            }
        });
        true
    }
}

async fn seek(addr: SocketAddr, seconds: f64) -> Result<(), String> {
    let result = transport(addr, "Play", &[("seek", &(seconds as u32).to_string())]).await?;
    if matches!(result, state::PLAYING | state::BUFFERING) {
        Ok(())
    } else {
        Err("The BluOS player could not seek in this stream".into())
    }
}
