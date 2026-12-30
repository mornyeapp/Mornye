//! The exported C functions. This is the only module that allows unsafe code:
//! each block turns a pointer and length from Dart into a Rust slice, or
//! reclaims a buffer this library handed out. Panics never cross the
//! boundary.
#![allow(unsafe_code)]

use crate::runtime::{self, MornyeCallback};
use mornye_mobile::SongParts;
use std::ffi::{CStr, c_char};
use std::sync::{Mutex, PoisonError};

/// Copies `len` bytes at `data`, treating NULL as empty.
///
/// # Safety
/// `data` must be NULL or valid for reads of `len` bytes.
unsafe fn bytes<'a>(data: *const u8, len: usize) -> &'a [u8] {
    if data.is_null() || len == 0 {
        return &[];
    }
    // SAFETY: the caller guarantees `data` is readable for `len` bytes and
    // stays valid for the duration of this call; we copy before returning to
    // Dart.
    unsafe { std::slice::from_raw_parts(data, len) }
}

fn guard(body: impl FnOnce()) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(body));
}

/// Idempotent initialization. `config_json` is a UTF-8 JSON object with
/// `app_support_dir`, `documents_dir`, `temp_dir`, `ffmpeg_path` and
/// `ffprobe_path`.
///
/// # Safety
/// `config_json` must be NULL or valid for reads of `len` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mornye_init(
    cb: Option<MornyeCallback>,
    config_json: *const u8,
    len: usize,
) {
    // SAFETY: forwarded caller guarantee.
    let config = unsafe { bytes(config_json, len) }.to_vec();
    guard(|| runtime::init(cb, &config));
}

/// Starts one method call; the answer arrives through the callback with `id`.
///
/// # Safety
/// `method` must be NULL or a NUL-terminated string; `args_json` and `bytes`
/// must be NULL or valid for reads of their lengths.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mornye_call(
    id: u64,
    method: *const c_char,
    args_json: *const u8,
    args_len: usize,
    bytes_ptr: *const u8,
    bytes_len: usize,
) {
    let method = if method.is_null() {
        String::new()
    } else {
        // SAFETY: the caller passes a NUL-terminated string.
        unsafe { CStr::from_ptr(method) }
            .to_string_lossy()
            .into_owned()
    };
    // SAFETY: forwarded caller guarantees; both are copied immediately.
    let args = unsafe { bytes(args_json, args_len) }.to_vec();
    let binary = (!bytes_ptr.is_null()).then(|| unsafe { bytes(bytes_ptr, bytes_len) }.to_vec());
    guard(|| {
        if let Some(runtime) = runtime::get() {
            runtime.call(id, &method, &args, binary);
        }
    });
}

/// Best-effort cancellation of an in-flight call.
#[unsafe(no_mangle)]
pub extern "C" fn mornye_cancel(id: u64) {
    guard(|| {
        if let Some(runtime) = runtime::get() {
            runtime.cancel(id);
        }
    });
}

/// Starts pushing an event kind. Idempotent.
#[unsafe(no_mangle)]
pub extern "C" fn mornye_subscribe(kind: i32) {
    guard(|| {
        if let Some(runtime) = runtime::get() {
            crate::events::subscribe(runtime, kind);
        }
    });
}

/// Stops pushing an event kind. Idempotent.
#[unsafe(no_mangle)]
pub extern "C" fn mornye_unsubscribe(kind: i32) {
    guard(|| {
        if let Some(runtime) = runtime::get() {
            crate::events::unsubscribe(runtime, kind);
        }
    });
}

/// Frees a buffer handed to the callback.
///
/// # Safety
/// `data` must be NULL or a pointer this library passed to the callback with
/// the same `len`, freed at most once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mornye_free(data: *mut u8, len: usize) {
    if data.is_null() || len == 0 {
        return;
    }
    // SAFETY: `runtime::emit` created this buffer with
    // `Box::into_raw(Box<[u8]>)` of exactly `len` bytes, and the caller frees
    // it once.
    drop(unsafe { Box::from_raw(std::ptr::slice_from_raw_parts_mut(data, len)) });
}

/// The parts of one song on their way to the player of the macOS app.
pub struct SongPartsHandle {
    parts: SongParts,
    /// What the last [mornye_song_parts_next] handed out.
    frames: Mutex<Vec<f32>>,
}

/// Calls `body` with the handle, and answers `none` without one or when it
/// panics.
///
/// # Safety
/// `parts` must be NULL or come from [mornye_song_parts_open] and not have
/// been closed.
unsafe fn with_parts<T>(
    parts: *const SongPartsHandle,
    none: T,
    body: impl FnOnce(&SongPartsHandle) -> T,
) -> T {
    // SAFETY: forwarded caller guarantee.
    let Some(parts) = (unsafe { parts.as_ref() }) else {
        return none;
    };
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| body(parts))).unwrap_or(none)
}

/// Opens the model at the path `model` for a song with `rate` samples a
/// second. NULL when it cannot be used.
///
/// # Safety
/// `model` must be NULL or a NUL-terminated string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mornye_song_parts_open(
    model: *const c_char,
    rate: u32,
) -> *mut SongPartsHandle {
    if model.is_null() {
        return std::ptr::null_mut();
    }
    // SAFETY: the caller passes a NUL-terminated string.
    let model = unsafe { CStr::from_ptr(model) }.to_string_lossy();
    let opened = std::panic::catch_unwind(|| SongParts::start(&model, rate));
    match opened {
        Ok(Ok(parts)) => Box::into_raw(Box::new(SongPartsHandle {
            parts,
            frames: Mutex::default(),
        })),
        _ => std::ptr::null_mut(),
    }
}

/// Adds `count` frames of a left and a right sample.
///
/// # Safety
/// `parts` as in [with_parts]; `frames` must be valid for reads of
/// `count * 2` floats.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mornye_song_parts_push(
    parts: *const SongPartsHandle,
    frames: *const f32,
    count: usize,
) {
    if frames.is_null() || count == 0 {
        return;
    }
    // SAFETY: forwarded caller guarantees.
    unsafe {
        let frames = std::slice::from_raw_parts(frames, count * 2);
        with_parts(parts, (), |handle| handle.parts.push_frames(frames));
    }
}

/// Whether [mornye_song_parts_next] can go on without more of the song.
///
/// # Safety
/// `parts` as in [with_parts].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mornye_song_parts_is_fed(parts: *const SongPartsHandle) -> bool {
    // SAFETY: forwarded caller guarantee.
    unsafe { with_parts(parts, false, |handle| handle.parts.is_fed()) }
}

/// The song ends after what was added.
///
/// # Safety
/// `parts` as in [with_parts].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mornye_song_parts_end(parts: *const SongPartsHandle) {
    // SAFETY: forwarded caller guarantee.
    unsafe { with_parts(parts, (), |handle| handle.parts.end()) }
}

/// Points `out` at the next frames of drums, bass and vocals, each left and
/// right, and returns how many they are; -1 when there are none. They stay
/// until the next call or the end of the handle.
///
/// # Safety
/// `parts` as in [with_parts]; `out` must be valid for a write, and only one
/// thread may ask for frames.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mornye_song_parts_next(
    parts: *const SongPartsHandle,
    hurry: bool,
    out: *mut *const f32,
) -> i64 {
    // SAFETY: forwarded caller guarantees.
    unsafe {
        with_parts(parts, -1, |handle| {
            let Some(next) = handle.parts.next_frames(hurry) else {
                return -1;
            };
            let mut frames = handle.frames.lock().unwrap_or_else(PoisonError::into_inner);
            *frames = next;
            out.write(frames.as_ptr());
            (frames.len() / SongParts::VALUES) as i64
        })
    }
}

/// Ends a [mornye_song_parts_next] on another thread within a moment.
///
/// # Safety
/// `parts` as in [with_parts].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mornye_song_parts_stop(parts: *const SongPartsHandle) {
    // SAFETY: forwarded caller guarantee.
    unsafe { with_parts(parts, (), |handle| handle.parts.stop()) }
}

/// Frees the handle.
///
/// # Safety
/// `parts` as in [with_parts], used by no other thread any more.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mornye_song_parts_close(parts: *mut SongPartsHandle) {
    if !parts.is_null() {
        // SAFETY: the box was made by `mornye_song_parts_open`, and the
        // caller closes it once.
        guard(|| drop(unsafe { Box::from_raw(parts) }));
    }
}
