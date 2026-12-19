#ifndef RUNNER_DOLBY_LOUDNESS_H_
#define RUNNER_DOLBY_LOUDNESS_H_

#include <atomic>
#include <optional>
#include <string>

// How loud Windows plays a Dolby song, for volume normalization.
//
// Windows' Dolby decoders scale each song to their own level (see
// dolby_decoder_level.h), so a Dolby song's ReplayGain tags, measured on
// the stream itself, do not tell how loud it comes out. This decodes [path]
// with the system's decoder at the level songs play at and measures its
// integrated loudness as in ITU-R BS.1770, in LUFS. [ac4] says which
// decoder the song needs (AC-4, else E-AC-3).
//
// Empty when the song cannot be decoded, the decoder does not play at that
// level, the song is too short to measure, or [stop] is set. Decoding the
// whole song takes a few seconds: call it off the platform thread, with COM
// and Media Foundation started.
std::optional<double> MeasureDolbyLoudness(const std::wstring& path, bool ac4,
                                           const std::atomic<bool>& stop);

#endif  // RUNNER_DOLBY_LOUDNESS_H_
