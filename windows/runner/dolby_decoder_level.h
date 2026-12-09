#ifndef RUNNER_DOLBY_DECODER_LEVEL_H_
#define RUNNER_DOLBY_DECODER_LEVEL_H_

#include <cstdint>

struct IMFTransform;

// How loud Windows' Dolby decoders play songs.
//
// Dolby decoders scale every song to a reference level. Windows' E-AC-3
// decoder plays near -20 LUFS (its RF mode) and Dolby's AC-4 decoder near
// -31 LUFS, while most music is mastered at -14 LUFS or louder, so Dolby
// songs come out far quieter than the rest of a library.
//
// Mornye registers an in-process stand-in for each Dolby decoder. When the
// media engine needs a decoder, the stand-in creates the system's own
// decoder and sets its level before the engine sets it up.
enum class DolbyLoudness {
  // About -14 LUFS, like most music: E-AC-3 in Portable -14 mode and AC-4
  // at an output level of -14.
  kMatchMusic = 0,
  // Dolby's home theater reference, about -31 LUFS with the full dynamic
  // range: E-AC-3 in Line mode and AC-4 at its default of -31.
  kHomeTheater = 1,
};

// Registers the stand-ins once Media Foundation is started. Returns how
// many Dolby decoders they stand in for; 0 when the PC has none.
int RegisterDolbyDecoderLevels();
void UnregisterDolbyDecoderLevels();

// Whether a stand-in is registered for AC-4 with [ac4], else for E-AC-3.
// Without one, that format plays at its decoder's own level.
bool DolbyDecoderLevelRegistered(bool ac4);

// Applies to decoders created from now on, so to songs that load later.
void SetDolbyLoudness(DolbyLoudness loudness);

// How many decoders the stand-ins created, for diagnostics.
uint32_t DolbyDecodersLevelled();

// Whether [decoder], a Dolby decoder (AC-4 with [ac4], else E-AC-3) that
// is already set up, has the level the stand-ins give new decoders. Only
// reads it, so a decoder the stand-ins did not create reports false.
bool DolbyDecoderAtLevel(IMFTransform* decoder, bool ac4);

#endif  // RUNNER_DOLBY_DECODER_LEVEL_H_
