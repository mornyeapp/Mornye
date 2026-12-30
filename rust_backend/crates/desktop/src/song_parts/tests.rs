use super::*;
use std::io::{Cursor, Read, Write};

const RATE: u32 = 8000;
const SONG: usize = 60;
/// Drums, bass and vocals in a stand-in's song.
const SHARES: [f32; 3] = [0.5, 0.25, 0.125];

/// Gives every part a fixed share, in pieces like the model's.
#[derive(Default)]
struct Shares {
    held: Mutex<(Vec<f32>, bool, bool)>,
    stopped: Mutex<bool>,
    takes: Duration,
}

const SEGMENT: usize = (RATE as usize) * 39 / 5 * 2;
const ADVANCE: usize = (RATE as usize) * 34 / 5 * 2;

impl Parts for Shares {
    fn push(&self, frames: &[f32]) {
        self.held.lock().unwrap().0.extend(frames);
    }
    fn end(&self) {
        self.held.lock().unwrap().1 = true;
    }
    fn is_fed(&self) -> bool {
        let held = self.held.lock().unwrap();
        held.1 || held.0.len() >= SEGMENT
    }
    fn is_done(&self) -> bool {
        self.held.lock().unwrap().2
    }
    fn next(&self, _: bool) -> Option<Vec<f32>> {
        let clock = Instant::now();
        while clock.elapsed() < self.takes {
            if *self.stopped.lock().unwrap() {
                return None;
            }
            std::thread::sleep(Duration::from_millis(5));
        }
        let mut held = self.held.lock().unwrap();
        if *self.stopped.lock().unwrap() || held.2 {
            return None;
        }
        held.2 = held.1 && held.0.len() <= SEGMENT;
        let count = if held.2 { held.0.len() } else { ADVANCE };
        let sound: Vec<f32> = held.0.drain(..count).collect();
        Some(
            sound
                .as_chunks::<2>()
                .0
                .iter()
                .flat_map(|side| SHARES.map(|share| side.map(|value| value * share)))
                .flatten()
                .collect(),
        )
    }
    fn stop(&self) {
        *self.stopped.lock().unwrap() = true;
    }
}

fn value(place: usize) -> f32 {
    (place % 4001) as f32 / 8000.0
}

fn tools(takes: Duration, runs: &Arc<Mutex<Vec<u64>>>) -> Tools {
    let runs = Arc::clone(runs);
    Tools {
        decode: Box::new(move |second| {
            runs.lock().unwrap().push(second);
            let sound: Vec<u8> = (second as usize * RATE as usize..SONG * RATE as usize)
                .flat_map(|place| [value(place), -value(place)])
                .flat_map(f32::to_le_bytes)
                .collect();
            Ok(Decoded::from_reader(RATE, Cursor::new(sound)))
        }),
        open: Box::new(move |_| {
            Ok(Arc::new(Shares {
                takes,
                ..Shares::default()
            }))
        }),
        duration: SONG as f64,
        lag: Lag::default(),
    }
}

type Runs = Arc<Mutex<Vec<u64>>>;

fn open(takes: Duration, second: f64) -> (SongPartsServer, i64, String, Runs) {
    let server = SongPartsServer::default();
    let runs = Runs::default();
    let mut tools = tools(takes, &runs);
    tools.lag = server.lag.clone();
    let (id, url) = server.open(tools, second, false, None).expect("open");
    (server, id, url, runs)
}

/// The body of an answer from `byte` on, up to `most` bytes. An answer that
/// breaks off is a failure.
fn get(url: &str, byte: u64, most: usize) -> (String, Vec<u8>) {
    let (address, path) = url[7..].split_once('/').expect("path");
    let mut stream = TcpStream::connect(address).expect("connect");
    write!(
        stream,
        "GET /{path} HTTP/1.1\r\nRange: bytes={byte}-\r\n\r\n"
    )
    .expect("ask");
    let mut stream = std::io::BufReader::new(stream);
    let mut line = || -> Option<String> {
        let mut line = Vec::new();
        while !line.ends_with(b"\r\n") {
            let mut byte = [0];
            stream.read_exact(&mut byte).ok()?;
            line.push(byte[0]);
        }
        line.truncate(line.len() - 2);
        Some(String::from_utf8(line).expect("text"))
    };
    let mut head = String::new();
    while let Some(text) = line().filter(|text| !text.is_empty()) {
        head += &(text + "\n");
    }
    let mut body = Vec::new();
    while body.len() < most {
        let mut size = Vec::new();
        while !size.ends_with(b"\r\n") {
            let mut byte = [0];
            stream.read_exact(&mut byte).expect("the end of the answer");
            size.push(byte[0]);
        }
        let size = std::str::from_utf8(&size[..size.len() - 2]).expect("size");
        let mut chunk = vec![0; usize::from_str_radix(size, 16).expect("size") + 2];
        stream.read_exact(&mut chunk).expect("chunk");
        if chunk.len() == 2 {
            break;
        }
        body.extend(&chunk[..chunk.len() - 2]);
    }
    (head, body)
}

fn frames(bytes: &[u8]) -> Vec<Frame> {
    let values: Vec<f32> = bytes
        .as_chunks::<4>()
        .0
        .iter()
        .map(|value| f32::from_le_bytes(*value))
        .collect();
    values.as_chunks::<CHANNELS>().0.to_vec()
}

fn byte_at(second: u64) -> u64 {
    serve::HEADER + second * u64::from(RATE) * 32
}

fn check(frames: &[Frame], first: usize) {
    for (index, frame) in frames.iter().enumerate() {
        let song = value(first + index);
        for (pair, share) in frame
            .as_chunks::<2>()
            .0
            .iter()
            .zip([0.125, 0.125, 0.5, 0.25])
        {
            assert_eq!(*pair, [song * share, -song * share], "{index}");
        }
    }
}

#[test]
fn the_whole_song_comes_in_order_and_ends_with_it() {
    let (server, id, url, runs) = open(Duration::ZERO, 0.0);
    let (head, body) = get(&url, 0, usize::MAX);
    assert!(head.starts_with("HTTP/1.1 200 OK"), "{head}");
    let frames = frames(&body[serve::HEADER as usize..]);
    assert_eq!(frames.len(), SONG * RATE as usize);
    check(&frames, 0);
    assert_eq!(*runs.lock().unwrap(), [0]);
    let session = server.find(id).expect("session");
    session.stop();
    assert!(get_fails(&url));
}

fn get_fails(url: &str) -> bool {
    std::thread::sleep(Duration::from_millis(100));
    let address = url[7..].split_once('/').expect("path").0;
    TcpStream::connect(address).is_err()
}

#[test]
fn a_jump_starts_over_at_its_place() {
    let (server, id, url, runs) = open(Duration::from_millis(50), 0.0);
    let (head, body) = get(&url, byte_at(40) + 32 * 5, 32 * 20_000);
    assert!(head.starts_with("HTTP/1.1 206"), "{head}");
    assert!(head.contains(&format!("Content-Range: bytes {}-\n", byte_at(40) + 160)));
    check(&frames(&body), 40 * RATE as usize + 5);
    assert_eq!(runs.lock().unwrap().last(), Some(&39));
    // What is held or about to come does not start anything.
    let (_, body) = get(&url, byte_at(39), 32 * 1000);
    check(&frames(&body), 39 * RATE as usize);
    let session = server.find(id).expect("session");
    assert!(session.reach(41.0, false, &server.lag));
    assert_eq!(runs.lock().unwrap().len(), 2);
    let (_, body) = get(&url, byte_at(3), 32 * 1000);
    check(&frames(&body), 3 * RATE as usize);
    assert_eq!(runs.lock().unwrap().last(), Some(&2));
}

#[test]
fn the_way_to_a_place_in_the_middle_is_silent() {
    let (_server, _, url, runs) = open(Duration::ZERO, 20.0);
    let (_, body) = get(&url, 0, byte_at(21) as usize);
    let frames = frames(&body[serve::HEADER as usize..]);
    let start = 19 * RATE as usize;
    assert!(frames[..start].iter().flatten().all(|value| *value == 0.0));
    check(&frames[start..], start);
    assert_eq!(*runs.lock().unwrap(), [19]);
}

#[test]
fn a_reader_left_behind_is_let_go() {
    let (server, id, url, _) = open(Duration::from_millis(300), 0.0);
    let reader = std::thread::spawn({
        let url = url.clone();
        move || get(&url, byte_at(0), usize::MAX).1.len()
    });
    std::thread::sleep(Duration::from_millis(100));
    let session = server.find(id).expect("session");
    assert!(!session.reach(50.0, false, &server.lag));
    assert!(reader.join().expect("reader") < 32 * 8 * RATE as usize);
}

#[test]
fn the_song_goes_on_whole_once_nobody_wants_its_parts() {
    let (server, id, url, runs) = open(Duration::ZERO, 0.0);
    let session = server.find(id).expect("session");
    while !session.reach(0.0, false, &server.lag) {
        std::thread::sleep(Duration::from_millis(5));
    }
    session.play_whole();
    let (_, body) = get(&url, byte_at(0), usize::MAX);
    let frames = frames(&body);
    assert_eq!(frames.len(), SONG * RATE as usize);
    for (index, frame) in frames.iter().enumerate() {
        let sum: f32 = frame.iter().step_by(2).sum();
        assert!((sum - value(index)).abs() < 1e-6);
    }
    let last = frames.last().expect("frame");
    assert_eq!(last[2..], [0.0; 6]);
    assert_eq!(runs.lock().unwrap().len(), 1);
    assert_eq!(session.read(0.0)["state"], "off");
}

#[test]
fn the_loudness_is_that_of_each_part() {
    let (server, id, _url, _) = open(Duration::ZERO, 0.0);
    let session = server.find(id).expect("session");
    assert_eq!(session.read(30.0)["state"], "preparing");
    while !session.reach(1.0, false, &server.lag) {
        std::thread::sleep(Duration::from_millis(5));
    }
    let read = session.read(1.0);
    let song = {
        let values = (RATE as usize..).take(RATE as usize / 20).map(value);
        (values.map(|value| value * value).sum::<f32>() / (RATE / 20) as f32).sqrt()
    };
    assert_eq!(read["state"], "ready");
    for (part, share) in [
        ("other", 0.125),
        ("vocals", 0.125),
        ("drums", 0.5),
        ("bass", 0.25),
    ] {
        let loudness = read[part].as_f64().expect("number") as f32;
        assert!((loudness - song * share).abs() < 1e-4, "{part} {loudness}");
    }
}

#[test]
fn a_song_that_breaks_off_does_not_end() {
    let server = SongPartsServer::default();
    let mut tools = tools(Duration::ZERO, &Runs::default());
    tools.duration = 90.0;
    let (id, _) = server.open(tools, 55.0, false, None).expect("open");
    let session = server.find(id).expect("session");
    while session.read(55.0)["state"] != "unavailable" {
        std::thread::sleep(Duration::from_millis(5));
    }
    assert!(!session.song().ended);
}

#[test]
fn the_next_song_waits_for_this_one() {
    let (server, id, url, _) = open(Duration::ZERO, 0.0);
    let runs = Runs::default();
    let before = server.find(id);
    let (_, next) = server
        .open(tools(Duration::ZERO, &runs), 0.0, false, before)
        .expect("open");
    std::thread::sleep(Duration::from_millis(400));
    assert!(runs.lock().unwrap().is_empty());
    get(&url, byte_at(0), usize::MAX);
    std::thread::sleep(Duration::from_millis(400));
    assert_eq!(*runs.lock().unwrap(), [0]);
    get(&next, byte_at(0), 32);
}

/// Follows a song that plays on a computer that needs `takes` for a piece.
/// Returns the seconds until the parts were there, and the runs.
fn follow(takes: Duration, from: f64, lag: &Lag) -> (f64, usize) {
    let server = SongPartsServer {
        lag: lag.clone(),
        ..SongPartsServer::default()
    };
    let runs = Runs::default();
    let mut tools = tools(takes, &runs);
    tools.lag = lag.clone();
    let clock = Instant::now();
    let (id, _) = server.open(tools, from, true, None).expect("open");
    let session = server.find(id).expect("session");
    loop {
        let waited = clock.elapsed().as_secs_f64();
        if session.reach(from + waited, true, lag) {
            // It keeps up from here on.
            while clock.elapsed().as_secs_f64() < waited + takes.as_secs_f64() * 2.0 {
                let place = from + clock.elapsed().as_secs_f64();
                assert!(session.reach(place, false, lag), "lost at {place}");
                assert_eq!(session.read(place)["state"], "ready");
                std::thread::sleep(Duration::from_millis(50));
            }
            return (waited, runs.lock().unwrap().len());
        }
        assert!(waited < 15.0, "never there");
        std::thread::sleep(Duration::from_millis(50));
    }
}

#[test]
fn a_busy_computer_does_not_start_over() {
    let lag = Lag::default();
    let takes = Duration::from_millis(3500);
    let (waited, runs) = follow(takes, 10.0, &lag);
    assert_eq!(runs, 1);
    assert!(waited < 8.0, "{waited}");
    // Now it is known how long that takes: work starts so far ahead.
    assert!(lag.seconds().is_some_and(|lag| (3.4..4.5).contains(&lag)));
    let (waited, runs) = follow(takes, 20.3, &lag);
    assert_eq!(runs, 1);
    assert!(waited < 4.5, "{waited}");
}

#[test]
fn only_two_slow_pieces_make_a_slow_computer() {
    let (server, id, _url, _) = open(Duration::from_millis(6500), 0.0);
    let session = server.find(id).expect("session");
    let clock = Instant::now();
    let mut state = Value::Null;
    while state != "slow" && clock.elapsed() < Duration::from_secs(20) {
        let place = clock.elapsed().as_secs_f64();
        session.reach(place, true, &server.lag);
        state = session.read(place)["state"].clone();
        assert!(state != "slow" || place > 12.9, "{place}");
        std::thread::sleep(Duration::from_millis(50));
    }
    assert_eq!(state, "slow");
}
