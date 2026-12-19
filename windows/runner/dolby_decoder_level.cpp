#include "dolby_decoder_level.h"

#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mftransform.h>
#include <wrl/client.h>

#include <atomic>
#include <string>
#include <vector>

using Microsoft::WRL::ComPtr;

namespace {

// CODECAPI_AVDecDDOperationalMode. Windows' E-AC-3 decoder reads it from
// its attributes: 1 is Line mode (dialogue at -31 dBFS), 7 Portable mode
// at -14. It plays in RF mode (2, about -20) unless told otherwise.
constexpr GUID kDdOperationalMode = {
    0xd6d6c6d1, 0x064e, 0x4fdd, {0xa4, 0x0e, 0x3e, 0xcb, 0xfc, 0xb7, 0xeb, 0xd0}};
constexpr UINT32 kDdLineMode = 1;
constexpr UINT32 kDdPortable14Mode = 7;

// Dolby's AC-4 decoder keeps its output reference level, in LKFS, as text
// in this attribute, and plays at "-31" unless told otherwise.
constexpr GUID kAc4OutputLevel = {
    0x2ea9592b, 0xfd70, 0x439a, {0xab, 0x14, 0x1c, 0x75, 0xff, 0x8b, 0x7f, 0x0f}};

// MFAudioFormat_Dolby_DDPlus and MFAudioFormat_Dolby_AC4, written out so
// the code does not depend on the SDK version.
constexpr GUID kDolbyDigitalPlus = {
    0xa7fb87af, 0x2d02, 0x42fb, {0xa4, 0xd4, 0x05, 0xcd, 0x93, 0x84, 0x3b, 0xdd}};
constexpr GUID kDolbyAc4 = {
    0x0000ac40, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}};

enum class Format { kDolbyDigitalPlus, kAc4 };

std::atomic<int> g_loudness{static_cast<int>(DolbyLoudness::kMatchMusic)};
std::atomic<uint32_t> g_levelled{0};
// Which formats have a stand-in; set and read on the platform thread.
bool g_dolby_digital_plus_registered = false;
bool g_ac4_registered = false;

std::vector<ComPtr<IClassFactory>>& Factories() {
  static std::vector<ComPtr<IClassFactory>> factories;
  return factories;
}

// The system's decoder for [subtype] that outputs PCM. In-process MFTs,
// the stand-ins among them, are left out, and so is Windows' converter
// that only repackages Dolby audio for HDMI and S/PDIF.
HRESULT FindSystemDecoder(const GUID& subtype, IMFActivate** activate) {
  *activate = nullptr;
  MFT_REGISTER_TYPE_INFO input = {MFMediaType_Audio, subtype};
  const GUID outputs[] = {MFAudioFormat_Float, MFAudioFormat_PCM};
  for (const GUID& output_subtype : outputs) {
    MFT_REGISTER_TYPE_INFO output = {MFMediaType_Audio, output_subtype};
    IMFActivate** activates = nullptr;
    UINT32 count = 0;
    const HRESULT hr = MFTEnumEx(
        MFT_CATEGORY_AUDIO_DECODER,
        MFT_ENUM_FLAG_SYNCMFT | MFT_ENUM_FLAG_ASYNCMFT |
            MFT_ENUM_FLAG_SORTANDFILTER,
        &input, &output, &activates, &count);
    if (activates != nullptr) {
      for (UINT32 i = 0; i < count; ++i) {
        if (i == 0 && SUCCEEDED(hr)) {
          *activate = activates[0];
        } else {
          activates[i]->Release();
        }
      }
      CoTaskMemFree(activates);
    }
    if (*activate != nullptr) return S_OK;
  }
  return MF_E_TOPO_CODEC_NOT_FOUND;
}

void ApplyLevel(IMFTransform* decoder, Format format) {
  ComPtr<IMFAttributes> attributes;
  if (FAILED(decoder->GetAttributes(&attributes)) || !attributes) return;
  const bool match =
      g_loudness.load() == static_cast<int>(DolbyLoudness::kMatchMusic);
  if (format == Format::kDolbyDigitalPlus) {
    attributes->SetUINT32(kDdOperationalMode,
                          match ? kDdPortable14Mode : kDdLineMode);
  } else {
    attributes->SetString(kAc4OutputLevel, match ? L"-14" : L"-31");
  }
}

// Hands the media engine the system's decoder with the level already set.
// It is the decoder itself, not a wrapper, so everything else, Atmos
// included, works as before.
class LevelledDecoderFactory : public IClassFactory {
 public:
  LevelledDecoderFactory(const GUID& subtype, Format format)
      : subtype_(subtype), format_(format) {}

  STDMETHODIMP QueryInterface(REFIID riid, void** object) override {
    if (object == nullptr) return E_POINTER;
    if (riid == __uuidof(IUnknown) || riid == __uuidof(IClassFactory)) {
      *object = static_cast<IClassFactory*>(this);
      AddRef();
      return S_OK;
    }
    *object = nullptr;
    return E_NOINTERFACE;
  }

  STDMETHODIMP_(ULONG) AddRef() override {
    return static_cast<ULONG>(InterlockedIncrement(&references_));
  }

  STDMETHODIMP_(ULONG) Release() override {
    const LONG left = InterlockedDecrement(&references_);
    if (left == 0) delete this;
    return static_cast<ULONG>(left);
  }

  STDMETHODIMP CreateInstance(IUnknown* outer, REFIID riid,
                              void** object) override {
    if (object == nullptr) return E_POINTER;
    *object = nullptr;
    if (outer != nullptr) return CLASS_E_NOAGGREGATION;
    ComPtr<IMFActivate> activate;
    HRESULT hr = FindSystemDecoder(subtype_, &activate);
    ComPtr<IMFTransform> decoder;
    if (SUCCEEDED(hr)) hr = activate->ActivateObject(IID_PPV_ARGS(&decoder));
    if (FAILED(hr)) return hr;
    ApplyLevel(decoder.Get(), format_);
    hr = decoder->QueryInterface(riid, object);
    if (SUCCEEDED(hr)) g_levelled.fetch_add(1);
    return hr;
  }

  STDMETHODIMP LockServer(BOOL) override { return S_OK; }

 private:
  virtual ~LevelledDecoderFactory() = default;

  LONG references_ = 1;
  GUID subtype_;
  Format format_;
};

std::vector<MFT_REGISTER_TYPE_INFO> RegisteredTypes(IMFActivate* activate,
                                                    const GUID& key) {
  std::vector<MFT_REGISTER_TYPE_INFO> types;
  UINT8* blob = nullptr;
  UINT32 size = 0;
  if (SUCCEEDED(activate->GetAllocatedBlob(key, &blob, &size)) &&
      blob != nullptr) {
    const auto* first = reinterpret_cast<const MFT_REGISTER_TYPE_INFO*>(blob);
    types.assign(first, first + size / sizeof(MFT_REGISTER_TYPE_INFO));
    CoTaskMemFree(blob);
  }
  return types;
}

// Registers a stand-in that accepts and produces what the system decoder
// registered, so the engine finds it first for the same songs.
bool RegisterFor(const GUID& subtype, Format format) {
  ComPtr<IMFActivate> activate;
  if (FAILED(FindSystemDecoder(subtype, &activate))) return false;
  std::vector<MFT_REGISTER_TYPE_INFO> inputs =
      RegisteredTypes(activate.Get(), MFT_INPUT_TYPES_Attributes);
  if (inputs.empty()) inputs.push_back({MFMediaType_Audio, subtype});
  std::vector<MFT_REGISTER_TYPE_INFO> outputs =
      RegisteredTypes(activate.Get(), MFT_OUTPUT_TYPES_Attributes);
  ComPtr<IClassFactory> factory;
  factory.Attach(new LevelledDecoderFactory(subtype, format));
  const HRESULT hr = MFTRegisterLocal(
      factory.Get(), MFT_CATEGORY_AUDIO_DECODER, L"Mornye Dolby level",
      MFT_ENUM_FLAG_SYNCMFT, static_cast<UINT32>(inputs.size()),
      inputs.data(), static_cast<UINT32>(outputs.size()),
      outputs.empty() ? nullptr : outputs.data());
  if (FAILED(hr)) return false;
  Factories().push_back(factory);
  return true;
}

}  // namespace

int RegisterDolbyDecoderLevels() {
  if (Factories().empty()) {
    g_dolby_digital_plus_registered =
        RegisterFor(kDolbyDigitalPlus, Format::kDolbyDigitalPlus);
    g_ac4_registered = RegisterFor(kDolbyAc4, Format::kAc4);
  }
  return static_cast<int>(Factories().size());
}

void UnregisterDolbyDecoderLevels() {
  for (const ComPtr<IClassFactory>& factory : Factories()) {
    MFTUnregisterLocal(factory.Get());
  }
  Factories().clear();
  g_dolby_digital_plus_registered = false;
  g_ac4_registered = false;
}

bool DolbyDecoderLevelRegistered(bool ac4) {
  return ac4 ? g_ac4_registered : g_dolby_digital_plus_registered;
}

void SetDolbyLoudness(DolbyLoudness loudness) {
  g_loudness.store(static_cast<int>(loudness));
}

uint32_t DolbyDecodersLevelled() { return g_levelled.load(); }

bool DolbyDecoderAtLevel(IMFTransform* decoder, bool ac4) {
  ComPtr<IMFAttributes> attributes;
  if (decoder == nullptr || FAILED(decoder->GetAttributes(&attributes)) ||
      !attributes) {
    return false;
  }
  const bool match =
      g_loudness.load() == static_cast<int>(DolbyLoudness::kMatchMusic);
  if (!ac4) {
    const UINT32 wanted = match ? kDdPortable14Mode : kDdLineMode;
    UINT32 mode = 0;
    return SUCCEEDED(attributes->GetUINT32(kDdOperationalMode, &mode)) &&
           mode == wanted;
  }
  wchar_t level[16] = {};
  UINT32 length = 0;
  return SUCCEEDED(attributes->GetString(kAc4OutputLevel, level, 16,
                                         &length)) &&
         std::wstring(level) == (match ? L"-14" : L"-31");
}
