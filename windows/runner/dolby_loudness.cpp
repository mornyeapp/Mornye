#include "dolby_loudness.h"

#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <mftransform.h>
#include <wrl/client.h>

#include <cmath>
#include <cstdint>
#include <vector>

#include "dolby_decoder_level.h"

using Microsoft::WRL::ComPtr;

namespace {

// A biquad filter section, run in direct form II transposed.
struct Biquad {
  double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
  double z1 = 0, z2 = 0;

  double Run(double x) {
    const double y = b0 * x + z1;
    z1 = b1 * x - a1 * y + z2;
    z2 = b2 * x - a2 * y;
    return y;
  }
};

// Integrated loudness as in ITU-R BS.1770-4: K-weighting, 400 ms blocks
// overlapping by 75 %, then the absolute (-70 LUFS) and relative (-10 LU)
// gates.
class LoudnessMeter {
 public:
  LoudnessMeter(int channels, int rate, DWORD mask)
      : channels_(channels),
        weights_(Weights(channels, mask)),
        step_(rate >= 10 ? static_cast<size_t>(rate / 10) : 1),
        current_(channels, 0.0) {
    const double pi = 3.14159265358979323846;
    // The high shelf of the K-weighting filter.
    double f0 = 1681.974450955533;
    double q = 0.7071752369554196;
    double k = std::tan(pi * f0 / rate);
    const double vh = std::pow(10.0, 3.999843853973347 / 20.0);
    const double vb = std::pow(vh, 0.4996667741545416);
    double a0 = 1.0 + k / q + k * k;
    Biquad shelf;
    shelf.b0 = (vh + vb * k / q + k * k) / a0;
    shelf.b1 = 2.0 * (k * k - vh) / a0;
    shelf.b2 = (vh - vb * k / q + k * k) / a0;
    shelf.a1 = 2.0 * (k * k - 1.0) / a0;
    shelf.a2 = (1.0 - k / q + k * k) / a0;
    // Its high-pass (RLB weighting).
    f0 = 38.13547087602444;
    q = 0.5003270373238773;
    k = std::tan(pi * f0 / rate);
    a0 = 1.0 + k / q + k * k;
    Biquad high_pass;
    high_pass.b0 = 1.0;
    high_pass.b1 = -2.0;
    high_pass.b2 = 1.0;
    high_pass.a1 = 2.0 * (k * k - 1.0) / a0;
    high_pass.a2 = (1.0 - k / q + k * k) / a0;
    shelf_.assign(channels, shelf);
    high_pass_.assign(channels, high_pass);
  }

  void Add(const float* samples, size_t frames) {
    for (size_t frame = 0; frame < frames; ++frame) {
      for (int c = 0; c < channels_; ++c) {
        const float x = samples[frame * static_cast<size_t>(channels_) + c];
        const double y = high_pass_[c].Run(shelf_[c].Run(x));
        current_[c] += y * y;
      }
      if (++position_ == step_) {
        steps_.push_back(current_);
        current_.assign(channels_, 0.0);
        position_ = 0;
      }
    }
  }

  // Seconds of audio measured so far.
  double Seconds() const { return static_cast<double>(steps_.size()) / 10.0; }

  // Empty below one 400 ms block or when everything is gated away.
  std::optional<double> Integrated() const {
    if (steps_.size() < 4) return std::nullopt;
    std::vector<double> loudness;
    std::vector<std::vector<double>> energies;
    for (size_t j = 3; j < steps_.size(); ++j) {
      std::vector<double> energy(channels_, 0.0);
      double sum = 0.0;
      for (int c = 0; c < channels_; ++c) {
        energy[c] = (steps_[j - 3][c] + steps_[j - 2][c] + steps_[j - 1][c] +
                     steps_[j][c]) /
                    (4.0 * static_cast<double>(step_));
        sum += weights_[c] * energy[c];
      }
      loudness.push_back(sum > 0 ? -0.691 + 10.0 * std::log10(sum)
                                 : -HUGE_VAL);
      energies.push_back(std::move(energy));
    }
    const auto gated = [&](double threshold) -> std::optional<double> {
      std::vector<double> mean(channels_, 0.0);
      size_t kept = 0;
      for (size_t j = 0; j < loudness.size(); ++j) {
        if (loudness[j] <= threshold) continue;
        for (int c = 0; c < channels_; ++c) mean[c] += energies[j][c];
        ++kept;
      }
      if (kept == 0) return std::nullopt;
      double sum = 0.0;
      for (int c = 0; c < channels_; ++c) {
        sum += weights_[c] * mean[c] / static_cast<double>(kept);
      }
      if (sum <= 0) return std::nullopt;
      return -0.691 + 10.0 * std::log10(sum);
    };
    const std::optional<double> absolute = gated(-70.0);
    if (!absolute) return std::nullopt;
    return gated(*absolute - 10.0);
  }

 private:
  // BS.1770 channel weights: none for LFE, 1.41 for the surrounds.
  static std::vector<double> Weights(int channels, DWORD mask) {
    std::vector<double> weights;
    for (int bit = 0;
         bit < 32 && static_cast<int>(weights.size()) < channels && mask != 0;
         ++bit) {
      const DWORD speaker = 1u << bit;
      if ((mask & speaker) == 0) continue;
      double weight = 1.0;
      if (speaker == 0x8) weight = 0.0;  // SPEAKER_LOW_FREQUENCY
      // SPEAKER_BACK_LEFT, _BACK_RIGHT, _SIDE_LEFT and _SIDE_RIGHT.
      if (speaker == 0x10 || speaker == 0x20 || speaker == 0x200 ||
          speaker == 0x400) {
        weight = 1.41;
      }
      weights.push_back(weight);
    }
    if (static_cast<int>(weights.size()) != channels) {
      // No usable mask: the usual layouts in WAVEFORMATEXTENSIBLE order.
      weights.assign(channels, 1.0);
      if (channels >= 6) {
        weights[3] = 0.0;
        for (int c = 4; c < channels; ++c) weights[c] = 1.41;
      } else if (channels == 4 || channels == 5) {
        weights[channels - 2] = 1.41;
        weights[channels - 1] = 1.41;
      }
    }
    return weights;
  }

  int channels_;
  std::vector<double> weights_;
  std::vector<Biquad> shelf_;
  std::vector<Biquad> high_pass_;
  size_t step_;
  size_t position_ = 0;
  std::vector<double> current_;
  // The energy of each 100 ms step, per channel.
  std::vector<std::vector<double>> steps_;
};

// The audio decoder the reader set up for [stream], or null.
ComPtr<IMFTransform> DecoderOf(IMFSourceReader* reader, DWORD stream) {
  ComPtr<IMFSourceReaderEx> reader_ex;
  if (FAILED(reader->QueryInterface(IID_PPV_ARGS(&reader_ex)))) return nullptr;
  for (DWORD index = 0;; ++index) {
    GUID category = GUID_NULL;
    ComPtr<IMFTransform> transform;
    if (FAILED(reader_ex->GetTransformForStream(stream, index, &category,
                                                &transform))) {
      return nullptr;
    }
    if (IsEqualGUID(category, MFT_CATEGORY_AUDIO_DECODER)) return transform;
  }
}

// Asks the reader for 32-bit float, or else 16-bit PCM. Returns whether it
// gives float.
std::optional<bool> ChoosePcm(IMFSourceReader* reader, DWORD stream) {
  for (const bool use_float : {true, false}) {
    ComPtr<IMFMediaType> wanted;
    if (FAILED(MFCreateMediaType(&wanted))) return std::nullopt;
    wanted->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    wanted->SetGUID(MF_MT_SUBTYPE,
                    use_float ? MFAudioFormat_Float : MFAudioFormat_PCM);
    if (!use_float) wanted->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    if (SUCCEEDED(reader->SetCurrentMediaType(stream, nullptr, wanted.Get()))) {
      return use_float;
    }
  }
  return std::nullopt;
}

// Songs past this are measured on their first 20 minutes.
constexpr double kLongestSeconds = 20 * 60.0;

}  // namespace

std::optional<double> MeasureDolbyLoudness(const std::wstring& path, bool ac4,
                                           const std::atomic<bool>& stop) {
  ComPtr<IMFSourceReader> reader;
  if (FAILED(MFCreateSourceReaderFromURL(path.c_str(), nullptr, &reader))) {
    return std::nullopt;
  }
  const auto audio = static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM);
  reader->SetStreamSelection(
      static_cast<DWORD>(MF_SOURCE_READER_ALL_STREAMS), FALSE);
  reader->SetStreamSelection(audio, TRUE);
  const std::optional<bool> is_float = ChoosePcm(reader.Get(), audio);
  if (!is_float) return std::nullopt;
  // The reader creates its decoder through the stand-ins, so it should have
  // the level already; a measurement at another level would mislead.
  if (!EnsureDolbyDecoderLevel(DecoderOf(reader.Get(), audio).Get(), ac4)) {
    return std::nullopt;
  }
  ComPtr<IMFMediaType> type;
  if (FAILED(reader->GetCurrentMediaType(audio, &type))) return std::nullopt;
  UINT32 channels = 0;
  UINT32 rate = 0;
  UINT32 mask = 0;
  type->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &channels);
  type->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &rate);
  type->GetUINT32(MF_MT_AUDIO_CHANNEL_MASK, &mask);
  if (channels == 0 || rate == 0) return std::nullopt;

  LoudnessMeter meter(static_cast<int>(channels), static_cast<int>(rate),
                      mask);
  std::vector<float> converted;
  while (!stop.load() && meter.Seconds() < kLongestSeconds) {
    DWORD flags = 0;
    ComPtr<IMFSample> sample;
    if (FAILED(reader->ReadSample(audio, 0, nullptr, &flags, nullptr,
                                  &sample))) {
      return std::nullopt;
    }
    if (flags & MF_SOURCE_READERF_ENDOFSTREAM) break;
    if (flags & MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED) {
      // Decoders settle their output on the first frames; another channel
      // count would skew the channel weights.
      ComPtr<IMFMediaType> changed;
      UINT32 now = 0;
      if (FAILED(reader->GetCurrentMediaType(audio, &changed)) ||
          FAILED(changed->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &now)) ||
          now != channels) {
        return std::nullopt;
      }
    }
    if (!sample) continue;
    ComPtr<IMFMediaBuffer> buffer;
    if (FAILED(sample->ConvertToContiguousBuffer(&buffer))) continue;
    BYTE* data = nullptr;
    DWORD length = 0;
    if (FAILED(buffer->Lock(&data, nullptr, &length))) continue;
    if (*is_float) {
      meter.Add(reinterpret_cast<const float*>(data),
                length / (sizeof(float) * channels));
    } else {
      const size_t count = length / sizeof(int16_t);
      converted.resize(count);
      const auto* pcm = reinterpret_cast<const int16_t*>(data);
      for (size_t i = 0; i < count; ++i) converted[i] = pcm[i] / 32768.0f;
      meter.Add(converted.data(), count / channels);
    }
    buffer->Unlock();
  }
  if (stop.load()) return std::nullopt;
  return meter.Integrated();
}
