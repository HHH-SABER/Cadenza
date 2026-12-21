#ifndef RUNNER_OCR_CHANNEL_H_
#define RUNNER_OCR_CHANNEL_H_

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <windows.h>

#include <atomic>
#include <memory>

// Reads the text of an image with the OCR engine built into Windows.
//
// The recognition runs on a worker thread (WinRT needs its own apartment and
// a long screenshot takes a moment), and the result is posted back to the
// platform thread with [kResultMessage].
class OcrChannel {
 public:
  // Window message the worker thread posts its finished request with.
  static constexpr UINT kResultMessage = WM_APP + 2;

  OcrChannel(flutter::BinaryMessenger* messenger, HWND hwnd);
  ~OcrChannel();

  OcrChannel(const OcrChannel&) = delete;
  OcrChannel& operator=(const OcrChannel&) = delete;

  // Finishes the request carried by |lparam|; call on the platform thread.
  void CompletePending(LPARAM lparam);

  // Deletes the request carried by |lparam| without completing it; used when
  // the channel is already gone but a worker result is still in the queue.
  static void DiscardPending(LPARAM lparam);

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  HWND hwnd_;
  std::shared_ptr<std::atomic<bool>> alive_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_OCR_CHANNEL_H_
