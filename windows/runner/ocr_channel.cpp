#include "ocr_channel.h"

#include <unknwn.h>
#include <winrt/base.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Globalization.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Media.Ocr.h>
#include <winrt/Windows.Storage.h>
#include <winrt/Windows.Storage.Streams.h>

#include <algorithm>
#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace {

struct PendingOcr {
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result;
  std::vector<std::string> lines;
  std::string error;
};

// WinRT needs an initialized apartment on the thread that calls into it.
class ApartmentGuard {
 public:
  ApartmentGuard() { winrt::init_apartment(); }
  ~ApartmentGuard() { winrt::uninit_apartment(); }
  ApartmentGuard(const ApartmentGuard&) = delete;
  ApartmentGuard& operator=(const ApartmentGuard&) = delete;
};

// Runs on a worker thread; never touches Flutter objects.
void Recognize(const winrt::hstring& path, PendingOcr* pending) {
  try {
    const ApartmentGuard apartment;
    const auto file =
        winrt::Windows::Storage::StorageFile::GetFileFromPathAsync(path).get();
    const auto stream =
        file.OpenAsync(winrt::Windows::Storage::FileAccessMode::Read).get();
    const auto decoder =
        winrt::Windows::Graphics::Imaging::BitmapDecoder::CreateAsync(stream)
            .get();

    winrt::Windows::Media::Ocr::OcrEngine engine{nullptr};
    const winrt::Windows::Globalization::Language zh_hans(L"zh-Hans-CN");
    if (winrt::Windows::Media::Ocr::OcrEngine::IsLanguageSupported(zh_hans)) {
      engine = winrt::Windows::Media::Ocr::OcrEngine::TryCreateFromLanguage(
          zh_hans);
    }
    if (engine == nullptr) {
      engine =
          winrt::Windows::Media::Ocr::OcrEngine::TryCreateFromUserProfileLanguages();
    }
    if (engine == nullptr) {
      pending->error =
          "No OCR engine available. Please install a Windows OCR language "
          "pack (e.g. zh-Hans-CN).";
      return;
    }

    const uint32_t max_dim =
        winrt::Windows::Media::Ocr::OcrEngine::MaxImageDimension();
    const uint32_t src_w = decoder.PixelWidth();
    const uint32_t src_h = decoder.PixelHeight();

    if (src_w <= max_dim && src_h <= max_dim) {
      const auto bitmap = decoder.GetSoftwareBitmapAsync().get();
      const auto result = engine.RecognizeAsync(bitmap).get();
      for (const auto& line : result.Lines()) {
        pending->lines.push_back(winrt::to_string(line.Text()));
      }
      return;
    }

    uint32_t scaled_w = src_w;
    uint32_t scaled_h = src_h;
    if (src_w > max_dim) {
      scaled_w = max_dim;
      scaled_h = std::max<uint32_t>(
          1, static_cast<uint32_t>(static_cast<uint64_t>(src_h) * max_dim /
                                   src_w));
    }

    // Windows refuses images taller/wider than MaxImageDimension, so a long
    // screenshot is scaled down and read as overlapping vertical tiles.
    const uint32_t tile_h = std::min<uint32_t>(max_dim, scaled_h);
    const uint32_t overlap_px = 120;
    const uint32_t step = (tile_h > overlap_px) ? (tile_h - overlap_px) : tile_h;

    for (uint32_t y = 0; y < scaled_h;) {
      const uint32_t h = std::min<uint32_t>(tile_h, scaled_h - y);
      winrt::Windows::Graphics::Imaging::BitmapTransform transform;
      transform.ScaledWidth(scaled_w);
      transform.ScaledHeight(scaled_h);
      transform.Bounds({0, y, scaled_w, h});
      const auto bitmap =
          decoder
              .GetSoftwareBitmapAsync(
                  decoder.BitmapPixelFormat(), decoder.BitmapAlphaMode(),
                  transform,
                  winrt::Windows::Graphics::Imaging::ExifOrientationMode::
                      RespectExifOrientation,
                  winrt::Windows::Graphics::Imaging::ColorManagementMode::
                      DoNotColorManage)
              .get();
      const auto result = engine.RecognizeAsync(bitmap).get();

      std::vector<std::string> chunk_lines;
      for (const auto& line : result.Lines()) {
        chunk_lines.push_back(winrt::to_string(line.Text()));
      }

      // The overlap band is read twice; drop the lines the previous tile
      // already contributed.
      const size_t tail = pending->lines.size();
      const size_t head = chunk_lines.size();
      size_t overlap = 0;
      for (size_t count = std::min<size_t>(6, std::min(tail, head)); count > 0;
           --count) {
        bool matches = true;
        for (size_t i = 0; i < count; ++i) {
          if (pending->lines[tail - count + i] != chunk_lines[i]) {
            matches = false;
            break;
          }
        }
        if (matches) {
          overlap = count;
          break;
        }
      }
      for (size_t i = overlap; i < head; ++i) {
        pending->lines.push_back(chunk_lines[i]);
      }

      if (y + h >= scaled_h) {
        break;
      }
      y += step;
    }
  } catch (const winrt::hresult_error& error) {
    pending->error = winrt::to_string(error.message());
  } catch (...) {
    pending->error = "Unknown OCR failure.";
  }
}

}  // namespace

OcrChannel::OcrChannel(flutter::BinaryMessenger* messenger, HWND hwnd)
    : hwnd_(hwnd), alive_(std::make_shared<std::atomic<bool>>(true)) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "app.cadenza/ocr",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleMethodCall(call, std::move(result)); });
}

OcrChannel::~OcrChannel() {
  if (alive_) {
    alive_->store(false, std::memory_order_release);
  }
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
}

void OcrChannel::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() != "recognizeText") {
    result->NotImplemented();
    return;
  }

  const auto* arguments = std::get_if<flutter::EncodableMap>(call.arguments());
  if (arguments == nullptr) {
    result->Error("bad_arguments", "Expected a map with a path.");
    return;
  }
  const auto entry = arguments->find(flutter::EncodableValue("path"));
  const auto* path = entry == arguments->end()
                         ? nullptr
                         : std::get_if<std::string>(&entry->second);
  if (path == nullptr || path->empty()) {
    result->Error("bad_arguments", "Expected a non-empty path.");
    return;
  }

  auto pending = std::make_unique<PendingOcr>();
  pending->result = std::move(result);
  const winrt::hstring wide_path = winrt::to_hstring(*path);
  const HWND hwnd = hwnd_;
  const auto alive = alive_;
  std::thread([hwnd, alive, wide_path, raw = pending.release()]() {
    Recognize(wide_path, raw);
    if (!alive->load(std::memory_order_acquire) ||
        !PostMessageW(hwnd, kResultMessage, 0,
                      reinterpret_cast<LPARAM>(raw))) {
      delete raw;
    }
  }).detach();
}

void OcrChannel::CompletePending(LPARAM lparam) {
  auto* pending = reinterpret_cast<PendingOcr*>(lparam);
  if (pending == nullptr) {
    return;
  }
  if (!pending->error.empty()) {
    pending->result->Error("ocr_failed", pending->error);
  } else {
    flutter::EncodableList lines;
    lines.reserve(pending->lines.size());
    for (const auto& line : pending->lines) {
      lines.push_back(flutter::EncodableValue(line));
    }
    pending->result->Success(flutter::EncodableValue(std::move(lines)));
  }
  delete pending;
}

void OcrChannel::DiscardPending(LPARAM lparam) {
  delete reinterpret_cast<PendingOcr*>(lparam);
}
