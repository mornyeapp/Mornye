//! Lets the Windows and Linux player mix the parts of a song while it plays.
//! mpv plays files, so a small server on this computer hands it the song as
//! one more file: a WAV with a stereo pair for each part, taken apart around
//! the place that plays. mpv mixes the pairs.

mod decode;
mod serve;

use crate::call::{Args, CallError, CallResult, OrFail};
use decode::Decoded;
use mornye_mobile::SongParts;
use serde_json::{Value, json};
use serve::Reader;
use std::collections::{HashMap, VecDeque};
use std::net::{SocketAddr, TcpStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, MutexGuard, OnceLock, PoisonError};
use std::time::{Duration, Instant};

/// Left and right of everything else, the vocals, the drums and the bass.
/// Everything else comes first: a player that knows only two channels then
/// plays those.
const CHANNELS: usize = 8;
type Frame = [f32; CHANNELS];

/// Seconds of a song taken apart at once.
const PIECE: f64 = 6.8;
/// Work starts this much early: the edge of a piece is not as clean.
const LEAD: f64 = 1.0;
/// Seconds made ahead of what the player has read.
const AHEAD: f64 = 6.0;
/// Seconds kept behind the place that plays, for short jumps back.
const BEHIND: f64 = 15.0;
/// No more than this is held, wherever the song plays.
const MOST: f64 = 45.0;
/// With less than this in hand the whole processor helps.
const HURRY: f64 = 5.0;
/// A decoded song this much shorter than it should be was cut off.
const CUT_OFF: f64 = 3.0;
const BLOCKS: u32 = 20;
/// Two decks while one song fades into the next, each with a song to follow.
const MOST_SESSIONS: usize = 6;

/// Takes one song apart; [SongParts] or a stand-in.
trait Parts: Send + Sync {
    fn push(&self, frames: &[f32]);
    fn end(&self);
    fn is_fed(&self) -> bool;
    fn is_done(&self) -> bool;
    /// Drums, bass and vocals, each left and right.
    fn next(&self, hurry: bool) -> Option<Vec<f32>>;
    fn stop(&self);
}

impl Parts for SongParts {
    fn push(&self, frames: &[f32]) {
        self.push_frames(frames);
    }
    fn end(&self) {
        Self::end(self);
    }
    fn is_fed(&self) -> bool {
        Self::is_fed(self)
    }
    fn is_done(&self) -> bool {
        Self::is_done(self)
    }
    fn next(&self, hurry: bool) -> Option<Vec<f32>> {
        self.next_frames(hurry)
    }
    fn stop(&self) {
        Self::stop(self);
    }
}

type Decode = dyn Fn(u64) -> Result<Decoded, String> + Send + Sync;
type Open = dyn Fn(u32) -> Result<Arc<dyn Parts>, String> + Send + Sync;

/// Where a session gets the song and its parts from.
struct Tools {
    decode: Box<Decode>,
    open: Box<Open>,
    /// Seconds the song lasts, or 0.
    duration: f64,
    lag: Lag,
}

/// Milliseconds from the start of work at a place to its first piece, as it
/// was the last time on this computer. 0 while that is not known.
#[derive(Clone, Default)]
struct Lag(Arc<AtomicU64>);

impl Lag {
    fn seconds(&self) -> Option<f64> {
        match self.0.load(Ordering::Relaxed) {
            0 => None,
            lag => Some(lag as f64 / 1000.0),
        }
    }

    fn set(&self, lag: Duration) {
        self.0
            .store((lag.as_millis() as u64).max(1), Ordering::Relaxed);
    }
}

#[derive(Default)]
struct Song {
    /// 0 until the song is open.
    rate: u32,
    /// Counts the places work started at.
    run: u64,
    /// The second the worker has to start at.
    asked: Option<u64>,
    /// The second this run started at, and how far that was ahead of the
    /// place that played.
    start: f64,
    lead: f64,
    /// The frames held, the first of which is `from`.
    from: u64,
    frames: VecDeque<Frame>,
    /// The frames reach the end of the song.
    ended: bool,
    failed: bool,
    slow: bool,
    /// The song goes on whole: nobody listens to its parts any more, or
    /// they cannot be made.
    bare: bool,
    stopped: bool,
    read_to: u64,
    playing: f64,
    readers_waiting: usize,
    /// How loud each part is, for every 20th of a second.
    loudness: HashMap<u32, [f32; 4]>,
    taking: Option<Arc<dyn Parts>>,
}

impl Song {
    fn end(&self) -> u64 {
        self.from + self.frames.len() as u64
    }

    fn seconds(&self, frame: u64) -> f64 {
        frame as f64 / f64::from(self.rate.max(1))
    }

    /// The second everything is made up to.
    fn made(&self) -> f64 {
        match self.rate {
            0 => self.start,
            _ => self.seconds(self.end()).max(self.start),
        }
    }

    /// Whether the work under way comes past `second` soon enough. A run
    /// ahead of a playing song is waited for; nothing else restarts it, or
    /// a busy computer would begin again and again.
    fn leads_to(&self, second: f64, ahead: bool) -> bool {
        let held = self.start.max(self.seconds(self.from));
        let first = if ahead && held == self.start {
            self.start - self.lead - 2.0
        } else {
            held
        };
        second >= first && (self.ended || second <= self.made() + PIECE)
    }

    /// Whether `spare` seconds from `second` on are held.
    fn holds(&self, second: f64, spare: f64) -> bool {
        self.rate > 0
            && !self.failed
            && second >= self.seconds(self.from)
            && (self.ended || second + spare <= self.made())
    }

    fn move_to(&mut self, second: f64, lead: f64) {
        let start = (second + lead - LEAD).max(0.0).floor();
        self.run += 1;
        self.asked = Some(start as u64);
        self.start = start;
        self.lead = lead;
        self.from = start as u64 * u64::from(self.rate);
        self.read_to = self.from;
        self.frames.clear();
        self.ended = false;
        if let Some(taking) = &self.taking {
            taking.stop();
        }
    }

    fn state(&self, second: f64) -> &'static str {
        match () {
            () if self.failed => "unavailable",
            () if self.slow => "slow",
            () if self.bare => "off",
            () if (self.start..=self.made()).contains(&second)
                && self.loudness.contains_key(&block(second)) =>
            {
                "ready"
            }
            () => "preparing",
        }
    }
}

fn block(second: f64) -> u32 {
    (second.max(0.0) * f64::from(BLOCKS)) as u32
}

/// One song while the player may want its parts.
struct Session {
    song: Mutex<Song>,
    changed: Condvar,
    address: OnceLock<SocketAddr>,
}

/// Why the worker leaves a place.
enum Left {
    Moved,
    Ended,
}

impl Session {
    fn new(second: f64, lead: f64) -> Arc<Self> {
        let mut song = Song {
            playing: second,
            ..Song::default()
        };
        song.move_to(second, lead);
        Arc::new(Self {
            song: Mutex::new(song),
            changed: Condvar::new(),
            address: OnceLock::new(),
        })
    }

    fn song(&self) -> MutexGuard<'_, Song> {
        self.song.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn wait<'a>(&self, song: MutexGuard<'a, Song>) -> MutexGuard<'a, Song> {
        self.changed
            .wait(song)
            .unwrap_or_else(PoisonError::into_inner)
    }

    fn listens_on(&self, address: SocketAddr) {
        let _ = self.address.set(address);
    }

    fn is_stopped(&self) -> bool {
        self.song().stopped
    }

    fn stop(&self) {
        let mut song = self.song();
        song.stopped = true;
        if let Some(taking) = &song.taking {
            taking.stop();
        }
        drop(song);
        self.changed.notify_all();
        // Wakes the listener, which then ends.
        if let Some(address) = self.address.get() {
            let _ = TcpStream::connect_timeout(address, Duration::from_millis(200));
        }
    }

    /// The rate, once the song is open.
    fn rate(&self) -> Option<u32> {
        let mut song = self.song();
        song.readers_waiting += 1;
        self.changed.notify_all();
        while song.rate == 0 && !song.stopped {
            song = self.wait(song);
        }
        song.readers_waiting -= 1;
        (song.rate > 0).then_some(song.rate)
    }

    /// A connection that starts at `place`. One that does not begin with
    /// the header is a place the player plays.
    fn reader(&self, place: u64, opening: bool) -> Reader {
        let mut song = self.song();
        if !opening && !song.leads_to(song.seconds(place), false) {
            let second = song.seconds(place);
            song.move_to(second, 0.0);
            self.changed.notify_all();
        }
        Reader {
            place,
            run: song.run,
            opening,
        }
    }

    /// What follows for `reader`; waits until it is there. Nothing at the
    /// end of the song and once the player has moved on.
    fn next(&self, reader: &mut Reader, most: usize) -> Option<Vec<Frame>> {
        let mut song = self.song();
        loop {
            if song.stopped {
                return None;
            }
            if reader.place < song.from {
                if !reader.opening {
                    return None;
                }
                // Nobody hears this: the player is on its way to its place.
                let count = ((song.from - reader.place) as usize).min(most);
                reader.place += count as u64;
                return Some(vec![[0.0; CHANNELS]; count]);
            }
            if reader.place < song.end() {
                let first = (reader.place - song.from) as usize;
                let last = song.frames.len().min(first + most);
                let frames: Vec<Frame> = song.frames.range(first..last).copied().collect();
                reader.place += frames.len() as u64;
                reader.run = song.run;
                reader.opening = false;
                song.read_to = song.read_to.max(reader.place);
                self.changed.notify_all();
                return Some(frames);
            }
            if song.ended {
                return None;
            }
            if reader.run != song.run && !song.leads_to(song.seconds(reader.place), false) {
                return None;
            }
            song.readers_waiting += 1;
            song = self.wait(song);
            song.readers_waiting -= 1;
        }
    }

    /// The player is or goes to `second`. Returns whether the parts are
    /// there. `ahead` when the whole song plays meanwhile: work then starts
    /// where the song will be once the first piece is made.
    fn reach(&self, second: f64, ahead: bool, lag: &Lag) -> bool {
        let mut song = self.song();
        song.playing = second;
        if !song.failed && !song.leads_to(second, ahead) {
            let lead = if ahead {
                lag.seconds().unwrap_or(0.0)
            } else {
                0.0
            };
            song.move_to(second, lead);
        }
        self.changed.notify_all();
        // A song that plays is not held up by its second piece.
        let spare = lag.seconds().filter(|_| ahead).unwrap_or(0.0);
        song.holds(second, spare.clamp(0.5, PIECE - LEAD - 1.0))
    }

    fn read(&self, second: f64) -> Value {
        let mut song = self.song();
        song.playing = second;
        self.changed.notify_all();
        let [other, vocals, drums, bass] = song
            .loudness
            .get(&block(second))
            .copied()
            .unwrap_or_default();
        json!({
            "state": song.state(second),
            "vocals": vocals,
            "drums": drums,
            "bass": bass,
            "other": other,
        })
    }

    /// Nobody listens to the parts any more, but the song still plays.
    fn play_whole(&self) {
        let mut song = self.song();
        song.bare = true;
        if let Some(taking) = &song.taking {
            taking.stop();
        }
        self.changed.notify_all();
    }

    fn work(&self, tools: &Tools, after: Option<Arc<Session>>) {
        if let Some(after) = after {
            self.wait_for(&after);
        }
        loop {
            let (run, second) = {
                let mut song = self.song();
                loop {
                    if song.stopped {
                        song.taking = None;
                        return;
                    }
                    if let Some(second) = song.asked.take() {
                        break (song.run, second);
                    }
                    song = self.wait(song);
                }
            };
            if let Err(error) = self.work_from(tools, run, second) {
                crate::runtime::log("warn", &format!("Song parts: {error}"));
                let mut song = self.song();
                song.failed |= song.run == run;
                self.changed.notify_all();
            }
        }
    }

    /// Leaves the processor to the song that plays until that one is made,
    /// unless this one is already asked for.
    fn wait_for(&self, before: &Session) {
        let mut song = self.song();
        while !song.stopped && song.readers_waiting == 0 {
            let done = {
                let before = before.song();
                before.stopped || before.ended || before.failed || before.bare
            };
            if done {
                return;
            }
            song = self
                .changed
                .wait_timeout(song, Duration::from_millis(200))
                .unwrap_or_else(PoisonError::into_inner)
                .0;
        }
    }

    fn work_from(&self, tools: &Tools, run: u64, second: u64) -> Result<(), String> {
        let clock = Instant::now();
        let mut decoded = (tools.decode)(second)?;
        let rate = decoded.rate;
        {
            let mut song = self.song();
            if song.rate > 0 && song.rate != rate {
                return Err(format!("The rate changed from {} to {rate}", song.rate));
            }
            song.rate = rate;
            if song.run == run {
                song.from = second * u64::from(rate);
                song.read_to = song.from;
            }
            self.changed.notify_all();
        }
        let parts = if self.song().bare {
            None
        } else {
            Some((tools.open)(rate)?)
        };
        {
            let mut song = self.song();
            if song.run != run || song.stopped {
                // Keeps the model in memory for the next run.
                song.taking = parts;
                return Ok(());
            }
            song.taking.clone_from(&parts);
        }
        let mut work = Work {
            session: self,
            run,
            rate,
            place: second * u64::from(rate),
            sound: VecDeque::new(),
            block: Block::default(),
        };
        match work.make(&mut decoded, parts.as_deref(), clock, &tools.lag)? {
            Left::Moved => Ok(()),
            Left::Ended => {
                let mut song = self.song();
                if song.run != run {
                    return Ok(());
                }
                if tools.duration > 0.0
                    && second as f64 + CUT_OFF < tools.duration
                    && song.made() + CUT_OFF < tools.duration
                {
                    return Err("the song ended early".into());
                }
                song.ended = true;
                self.changed.notify_all();
                Ok(())
            }
        }
    }
}

/// Adds up how loud the parts are.
#[derive(Default)]
struct Block {
    number: u32,
    sums: [f32; 4],
    count: u32,
}

/// The way from one place of the song on.
struct Work<'a> {
    session: &'a Session,
    run: u64,
    rate: u32,
    /// The frame that is handed out next.
    place: u64,
    /// What was read of the song from `place` on, left and right in turn.
    sound: VecDeque<f32>,
    block: Block,
}

impl Work<'_> {
    fn make(
        &mut self,
        decoded: &mut Decoded,
        parts: Option<&dyn Parts>,
        clock: Instant,
        lag: &Lag,
    ) -> Result<Left, String> {
        let step = self.rate as usize / 4 * 2;
        let (mut pieces, mut made, mut busy) = (0, 0.0, 0.0);
        while let Some((bare, in_hand)) = self.wait_for_room() {
            let Some(parts) = parts.filter(|_| !bare) else {
                let sound = decoded.read(step).map_err(|error| error.to_string())?;
                let ended = sound.len() < step;
                self.sound.extend(sound);
                self.hand_out(&[], true, false);
                if ended {
                    return Ok(Left::Ended);
                }
                continue;
            };
            while !parts.is_fed() {
                if self.session.song().run != self.run {
                    return Ok(Left::Moved);
                }
                let sound = decoded.read(step).map_err(|error| error.to_string())?;
                parts.push(&sound);
                if sound.len() < step {
                    parts.end();
                }
                self.sound.extend(sound);
            }
            let hurry = in_hand < HURRY;
            let started = Instant::now();
            let Some(values) = parts.next(hurry) else {
                // Stopped for another place or for the whole song.
                let song = self.session.song();
                if song.run != self.run || song.stopped {
                    return Ok(Left::Moved);
                }
                if song.bare {
                    continue;
                }
                return Err("no parts came back".into());
            };
            let done = parts.is_done();
            if pieces == 0 {
                lag.set(clock.elapsed());
            }
            pieces += 1;
            let seconds = self.hand_out(&values, done, true);
            if done {
                return Ok(Left::Ended);
            }
            // One slow moment is no verdict.
            if hurry {
                made += seconds;
                busy += started.elapsed().as_secs_f64();
                if pieces >= 2 && made > PIECE && busy > made * 0.8 {
                    let mut song = self.session.song();
                    (song.slow, song.bare) = (true, true);
                } else if made > PIECE * 2.0 {
                    (made, busy) = (made / 2.0, busy / 2.0);
                }
            }
        }
        Ok(Left::Moved)
    }

    /// Waits until the player needs more. Returns whether the song goes on
    /// whole and how many seconds are in hand, or nothing when this place
    /// was left.
    fn wait_for_room(&self) -> Option<(bool, f64)> {
        let session = self.session;
        let mut song = session.song();
        loop {
            if song.run != self.run || song.stopped {
                return None;
            }
            let made = song.made();
            if made < song.playing.max(song.seconds(song.read_to)) + AHEAD {
                return Some((song.bare, made - song.playing));
            }
            song = session.wait(song);
        }
    }

    /// Hands out the song with what was taken from it, all that was read of
    /// it when `rest`. Returns its seconds.
    fn hand_out(&mut self, values: &[f32], rest: bool, known: bool) -> f64 {
        let (values, _) = values.as_chunks::<{ SongParts::VALUES }>();
        let held = self.sound.len() / 2;
        let count = if rest { held } else { held.min(values.len()) };
        let mut sound = self.sound.drain(..count * 2);
        let mut frames = Vec::with_capacity(count);
        let mut blocks = Vec::new();
        for index in 0..count {
            let [drums_l, drums_r, bass_l, bass_r, vocals_l, vocals_r] =
                values.get(index).copied().unwrap_or_default();
            let (left, right) = (
                sound.next().unwrap_or_default(),
                sound.next().unwrap_or_default(),
            );
            let frame = [
                left - drums_l - bass_l - vocals_l,
                right - drums_r - bass_r - vocals_r,
                vocals_l,
                vocals_r,
                drums_l,
                drums_r,
                bass_l,
                bass_r,
            ];
            frames.push(frame);
            if known {
                let place = self.place + index as u64;
                let number = (place * u64::from(BLOCKS) / u64::from(self.rate)) as u32;
                if number != self.block.number {
                    blocks.extend(self.block.finish());
                    self.block.number = number;
                }
                self.block.add(&frame);
            }
        }
        drop(sound);
        self.place += count as u64;
        let session = self.session;
        let mut song = session.song();
        if song.run == self.run {
            song.frames.extend(frames);
            song.loudness.extend(blocks);
            let rate = f64::from(self.rate);
            let kept = (song.playing - BEHIND).max(song.made() - MOST);
            let kept = (kept.max(0.0) * rate) as u64;
            let old = kept.saturating_sub(song.from) as usize;
            let old = old.min(song.frames.len());
            song.frames.drain(..old);
            song.from += old as u64;
            session.changed.notify_all();
        }
        count as f64 / f64::from(self.rate)
    }
}

impl Block {
    fn add(&mut self, frame: &Frame) {
        for (sum, pair) in self.sums.iter_mut().zip(frame.as_chunks::<2>().0) {
            *sum += pair[0] * pair[0] + pair[1] * pair[1];
        }
        self.count += 1;
    }

    fn finish(&mut self) -> Option<(u32, [f32; 4])> {
        let block = std::mem::take(self);
        let count = (block.count * 2) as f32;
        (block.count > 0).then(|| (block.number, block.sums.map(|sum| (sum / count).sqrt())))
    }
}

/// The songs of all players.
#[derive(Default)]
pub(crate) struct SongPartsServer {
    /// The oldest first.
    sessions: Mutex<Vec<(i64, Arc<Session>)>>,
    counter: AtomicU64,
    lag: Lag,
}

impl SongPartsServer {
    /// `source`, `model` and `duration` in seconds; `position` is where the
    /// song plays, `ahead` as in [Self::reach]. The work waits for that of
    /// the session `after`.
    pub(crate) fn start(&self, ffmpeg: Option<PathBuf>, args: &Args) -> CallResult {
        let ffmpeg = ffmpeg.ok_or_else(|| CallError::failure("FFmpeg is not available"))?;
        let source = args.string("source", "");
        let model = args.string("model", "");
        if source.is_empty() || model.is_empty() {
            return Err(CallError::invalid_arguments("source and model are needed"));
        }
        let tools = Tools {
            decode: Box::new(move |second| {
                decode::decode(&ffmpeg, &source, second).map_err(|error| error.to_string())
            }),
            open: Box::new(move |rate| {
                SongParts::start(&model, rate)
                    .map(|parts| Arc::new(parts) as Arc<dyn Parts>)
                    .map_err(|error| error.to_string())
            }),
            duration: seconds(args, "duration"),
            lag: self.lag.clone(),
        };
        let after = args.i64("after").and_then(|id| self.find(id));
        let (id, url) = self
            .open(
                tools,
                seconds(args, "position"),
                args.bool("ahead", false),
                after,
            )
            .or_fail()?;
        Ok(json!({"id": id, "url": url}).into())
    }

    fn open(
        &self,
        tools: Tools,
        second: f64,
        ahead: bool,
        after: Option<Arc<Session>>,
    ) -> std::io::Result<(i64, String)> {
        let lead = if ahead {
            self.lag.seconds().unwrap_or(0.0)
        } else {
            0.0
        };
        let session = Session::new(second, lead);
        let url = serve::listen(&session, &crate::paths::uuid())?;
        let worker = Arc::clone(&session);
        std::thread::Builder::new()
            .name("mornye-parts".into())
            .spawn(move || worker.work(&tools, after))?;
        let id = self.counter.fetch_add(1, Ordering::Relaxed) as i64 + 1;
        let mut sessions = self.sessions();
        sessions.push((id, session));
        let forgotten = match sessions.len() {
            count if count > MOST_SESSIONS => Some(sessions.remove(0).1),
            _ => None,
        };
        drop(sessions);
        if let Some(session) = forgotten {
            session.stop();
        }
        Ok((id, url))
    }

    fn sessions(&self) -> MutexGuard<'_, Vec<(i64, Arc<Session>)>> {
        self.sessions.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn find(&self, id: i64) -> Option<Arc<Session>> {
        self.sessions()
            .iter()
            .find(|(held, _)| *held == id)
            .map(|(_, session)| Arc::clone(session))
    }

    fn wanted(&self, args: &Args) -> Result<Arc<Session>, CallError> {
        args.i64("id")
            .and_then(|id| self.find(id))
            .ok_or_else(|| CallError::failure("These song parts are gone"))
    }

    /// The player is or goes to `position`. Answers whether the parts are
    /// `held` there and the usual `lag`, null before the first piece.
    pub(crate) fn reach(&self, args: &Args) -> CallResult {
        let session = self.wanted(args)?;
        let held = session.reach(
            seconds(args, "position"),
            args.bool("ahead", false),
            &self.lag,
        );
        Ok(json!({"held": held, "lag": self.lag.seconds()}).into())
    }

    /// The state and the loudness of the parts at `position`.
    pub(crate) fn read(&self, args: &Args) -> CallResult {
        Ok(self.wanted(args)?.read(seconds(args, "position")).into())
    }

    pub(crate) fn play_whole(&self, args: &Args) {
        if let Ok(session) = self.wanted(args) {
            session.play_whole();
        }
    }

    pub(crate) fn stop(&self, args: &Args) {
        let mut sessions = self.sessions();
        let index = args
            .i64("id")
            .and_then(|id| sessions.iter().position(|(held, _)| *held == id));
        let session = index.map(|index| sessions.remove(index).1);
        drop(sessions);
        if let Some(session) = session {
            session.stop();
        }
    }
}

fn seconds(args: &Args, key: &str) -> f64 {
    args.value()[key]
        .as_f64()
        .filter(|seconds| seconds.is_finite())
        .unwrap_or(0.0)
        .max(0.0)
}

#[cfg(test)]
mod tests;
