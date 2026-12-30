//! Hands a [Session] to the player as an endless WAV over HTTP.

use super::{CHANNELS, Session};
use std::io::{self, Read, Write};
use std::net::{Ipv4Addr, TcpListener, TcpStream};
use std::sync::Arc;
use std::time::Duration;

/// Where the samples start. The player looks at this much of a file to know
/// what it is, which must not count as a place it plays.
pub(super) const HEADER: u64 = 65_536;
const FRAME: u64 = CHANNELS as u64 * 4;
const MOST_FRAMES: usize = 1024;

/// One connection of the player.
pub(super) struct Reader {
    pub(super) place: u64,
    /// The run of the worker it reads from.
    pub(super) run: u64,
    /// It began at the header, so it may pass places nobody will hear.
    pub(super) opening: bool,
}

/// Listens on a free port of this computer and returns the address of the
/// song. It ends with the session.
pub(super) fn listen(session: &Arc<Session>, secret: &str) -> io::Result<String> {
    let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0))?;
    let address = listener.local_addr()?;
    let path = format!("/{secret}.wav");
    let url = format!("http://{address}{path}");
    session.listens_on(address);
    let session = Arc::clone(session);
    spawn("mornye-parts-http", move || {
        for stream in listener.incoming() {
            if session.is_stopped() {
                return;
            }
            let Ok(stream) = stream else { continue };
            let (session, path) = (Arc::clone(&session), path.clone());
            let _ = spawn("mornye-parts-song", move || {
                // The player closes a connection as soon as it jumps.
                let _ = answer(stream, &session, &path);
            });
        }
    })?;
    Ok(url)
}

fn spawn(name: &str, work: impl FnOnce() + Send + 'static) -> io::Result<()> {
    std::thread::Builder::new()
        .name(name.into())
        .spawn(work)
        .map(drop)
}

fn answer(mut stream: TcpStream, session: &Session, path: &str) -> io::Result<()> {
    let head = read_head(&mut stream)?;
    let Some(range) = requested(&head, path) else {
        return stream.write_all(
            b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
        );
    };
    let Some(rate) = session.rate() else {
        return Ok(());
    };
    let _ = stream.set_nodelay(true);
    let (status, place) = match range {
        0 => ("200 OK", String::new()),
        // The length is not known before the end of the song.
        at => (
            "206 Partial Content",
            format!("Content-Range: bytes {at}-\r\n"),
        ),
    };
    stream.write_all(
        format!(
            "HTTP/1.1 {status}\r\nContent-Type: audio/wav\r\nAccept-Ranges: bytes\r\n{place}\
             Transfer-Encoding: chunked\r\nConnection: close\r\n\r\n"
        )
        .as_bytes(),
    )?;
    if range < HEADER {
        chunk(&mut stream, &header(rate)[range as usize..])?;
    }
    let sample = range.saturating_sub(HEADER);
    let mut skip = (sample % FRAME) as usize;
    let mut reader = session.reader(sample / FRAME, range < HEADER);
    while let Some(frames) = session.next(&mut reader, MOST_FRAMES) {
        let bytes: Vec<u8> = frames
            .as_flattened()
            .iter()
            .flat_map(|value| value.to_le_bytes())
            .collect();
        chunk(&mut stream, &bytes[std::mem::take(&mut skip)..])?;
    }
    // Also when the player has moved on: it would connect again at the old
    // place after an answer that breaks off.
    stream.write_all(b"0\r\n\r\n")
}

fn chunk(stream: &mut TcpStream, bytes: &[u8]) -> io::Result<()> {
    let mut chunk = format!("{:x}\r\n", bytes.len()).into_bytes();
    chunk.extend_from_slice(bytes);
    chunk.extend_from_slice(b"\r\n");
    stream.write_all(&chunk)
}

fn read_head(stream: &mut TcpStream) -> io::Result<String> {
    stream.set_read_timeout(Some(Duration::from_secs(5)))?;
    let mut head = Vec::new();
    let mut part = [0; 1024];
    while !head.windows(4).any(|end| end == b"\r\n\r\n") {
        let count = stream.read(&mut part)?;
        if count == 0 || head.len() > 8192 {
            return Err(io::ErrorKind::InvalidData.into());
        }
        head.extend_from_slice(&part[..count]);
    }
    String::from_utf8(head).map_err(|_| io::ErrorKind::InvalidData.into())
}

/// The first byte asked for, or nothing when this is not our song.
fn requested(head: &str, path: &str) -> Option<u64> {
    let mut lines = head.split("\r\n");
    let mut request = lines.next()?.split(' ');
    if request.next() != Some("GET") {
        return None;
    }
    let asked = request.next()?.as_bytes();
    if !bool::from(subtle::ConstantTimeEq::ct_eq(asked, path.as_bytes())) {
        return None;
    }
    let range = lines
        .filter_map(|line| line.split_once(':'))
        .find(|(name, _)| name.eq_ignore_ascii_case("range"))
        .and_then(|(_, value)| value.trim().strip_prefix("bytes="))
        .and_then(|value| value.split('-').next()?.parse().ok());
    Some(range.unwrap_or(0))
}

/// A WAV of 32-bit floats whose length is not known. The filling keeps the
/// samples out of the part the player only looks at.
fn header(rate: u32) -> Vec<u8> {
    const FLOATS: [u8; 16] = [
        3, 0, 0, 0, 0, 0, 0x10, 0, 0x80, 0, 0, 0xaa, 0, 0x38, 0x9b, 0x71,
    ];
    /// Eight speakers, 7.1 with side and back pairs.
    const SPEAKERS: u32 = 0x63f;
    let mut header = b"RIFF\xff\xff\xff\xffWAVEfmt ".to_vec();
    header.extend(40u32.to_le_bytes());
    header.extend(0xfffeu16.to_le_bytes());
    header.extend((CHANNELS as u16).to_le_bytes());
    header.extend(rate.to_le_bytes());
    header.extend((rate * FRAME as u32).to_le_bytes());
    header.extend((FRAME as u16).to_le_bytes());
    header.extend(32u16.to_le_bytes());
    header.extend(22u16.to_le_bytes());
    header.extend(32u16.to_le_bytes());
    header.extend(SPEAKERS.to_le_bytes());
    header.extend(FLOATS);
    let filling = HEADER as usize - header.len() - 16;
    header.extend(b"JUNK");
    header.extend((filling as u32).to_le_bytes());
    header.resize(header.len() + filling, 0);
    header.extend(b"data");
    // No length: the samples go on until the connection ends.
    header.extend(0u32.to_le_bytes());
    header
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_the_song_itself_can_be_asked_for() {
        let ask = |line: &str| requested(&format!("{line}\r\nHost: x\r\n\r\n"), "/secret.wav");
        assert_eq!(ask("GET /secret.wav HTTP/1.1"), Some(0));
        assert_eq!(
            ask("GET /secret.wav HTTP/1.1\r\nRANGE: bytes=70000-"),
            Some(70_000)
        );
        assert_eq!(ask("GET /secret.wav HTTP/1.1\r\nRange: bytes=5-9"), Some(5));
        assert_eq!(ask("GET / HTTP/1.1"), None);
        assert_eq!(ask("GET /secret.wa HTTP/1.1"), None);
        assert_eq!(ask("POST /secret.wav HTTP/1.1"), None);
    }

    #[test]
    fn the_samples_start_after_the_header() {
        let header = header(48_000);
        assert_eq!(header.len() as u64, HEADER);
        assert_eq!(&header[header.len() - 8..], b"data\0\0\0\0");
        assert_eq!(header[22..28], [8, 0, 0x80, 0xbb, 0, 0]);
        let filling = u32::from_le_bytes(header[64..68].try_into().expect("size"));
        assert_eq!(&header[60..64], b"JUNK");
        assert_eq!(68 + filling as usize, header.len() - 8);
    }
}
