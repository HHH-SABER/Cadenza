#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <windows.h>
#include <shellapi.h>

#include <memory>
#include <string>

#include "win32_window.h"
#include "ocr_channel.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Native system tray helpers.
  void SetupTrayChannel();
  void EnsureTrayIcon();
  void RemoveTrayIcon();
  void HideToTray();
  void ShowFromTray();
  void ShowTrayContextMenu();
  void ExitApplication();

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Method channel used by Dart to read text out of an image (Windows OCR).
  std::unique_ptr<OcrChannel> ocr_channel_;

  // Method channel used by Dart to drive the native tray integration.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      tray_channel_;
  NOTIFYICONDATAW tray_icon_data_{};
  bool tray_icon_added_ = false;
  bool allow_close_ = false;
  std::string close_behavior_ = "ask";
  std::wstring tray_tooltip_ = L"Cadenza";
  std::wstring tray_open_label_ = L"Open";
  std::wstring tray_exit_label_ = L"Exit";
  UINT taskbar_created_msg_ = 0;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_