#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <variant>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

constexpr UINT kTrayCallbackMsg = WM_APP + 1;
constexpr UINT kTrayIconId = 1001;
constexpr UINT_PTR kMenuOpenId = 2001;
constexpr UINT_PTR kMenuExitId = 2002;

// Converts a UTF-8 string coming from Dart into UTF-16 for Win32 APIs.
std::wstring Utf8ToWide(const std::string& input) {
  if (input.empty()) {
    return std::wstring();
  }
  const int input_length = static_cast<int>(input.size());
  const int wide_length = MultiByteToWideChar(
      CP_UTF8, 0, input.c_str(), input_length, nullptr, 0);
  if (wide_length <= 0) {
    return std::wstring();
  }
  std::wstring output(static_cast<size_t>(wide_length), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, input.c_str(), input_length, output.data(),
                      wide_length);
  return output;
}

// Reads |key| from a method-channel label map into |target| when present.
void ApplyTrayLabel(const flutter::EncodableMap& labels,
                    const char* key,
                    std::wstring* target) {
  const auto it = labels.find(flutter::EncodableValue(key));
  if (it == labels.end()) {
    return;
  }
  const auto* value = std::get_if<std::string>(&it->second);
  if (value == nullptr || value->empty()) {
    return;
  }
  *target = Utf8ToWide(*value);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  taskbar_created_msg_ = RegisterWindowMessageW(L"TaskbarCreated");
  SetupTrayChannel();
  ocr_channel_ = std::make_unique<OcrChannel>(
      flutter_controller_->engine()->messenger(), GetHandle());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  RemoveTrayIcon();
  if (tray_channel_) {
    tray_channel_->SetMethodCallHandler(nullptr);
    tray_channel_.reset();
  }
  ocr_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::SetupTrayChannel() {
  if (!flutter_controller_ || !flutter_controller_->engine()) {
    return;
  }

  tray_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "app.cadenza/desktop_tray",
          &flutter::StandardMethodCodec::GetInstance());

  tray_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        if (method == "hideToTray") {
          HideToTray();
          result->Success();
        } else if (method == "showWindow") {
          ShowFromTray();
          result->Success();
        } else if (method == "exitApp") {
          ExitApplication();
          result->Success();
        } else if (method == "setCloseBehavior") {
          if (call.arguments() != nullptr) {
            const auto* behavior =
                std::get_if<std::string>(call.arguments());
            if (behavior != nullptr &&
                (*behavior == "ask" || *behavior == "tray" ||
                 *behavior == "exit")) {
              close_behavior_ = *behavior;
            }
          }
          result->Success();
        } else if (method == "setTrayLabels") {
          if (call.arguments() != nullptr) {
            const auto* labels =
                std::get_if<flutter::EncodableMap>(call.arguments());
            if (labels != nullptr) {
              ApplyTrayLabel(*labels, "tooltip", &tray_tooltip_);
              ApplyTrayLabel(*labels, "open", &tray_open_label_);
              ApplyTrayLabel(*labels, "exit", &tray_exit_label_);
              if (tray_icon_added_) {
                lstrcpynW(tray_icon_data_.szTip, tray_tooltip_.c_str(),
                          static_cast<int>(ARRAYSIZE(tray_icon_data_.szTip)));
                (void)Shell_NotifyIconW(NIM_MODIFY, &tray_icon_data_);
              }
            }
          }
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::EnsureTrayIcon() {
  const HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }

  tray_icon_data_ = {};
  tray_icon_data_.cbSize = sizeof(NOTIFYICONDATAW);
  tray_icon_data_.hWnd = hwnd;
  tray_icon_data_.uID = kTrayIconId;
  tray_icon_data_.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  tray_icon_data_.uCallbackMessage = kTrayCallbackMsg;
  tray_icon_data_.hIcon =
      LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  lstrcpynW(tray_icon_data_.szTip, tray_tooltip_.c_str(),
            static_cast<int>(ARRAYSIZE(tray_icon_data_.szTip)));

  if (!tray_icon_added_) {
    (void)Shell_NotifyIconW(NIM_ADD, &tray_icon_data_);
    tray_icon_added_ = true;
  }
}

void FlutterWindow::RemoveTrayIcon() {
  if (tray_icon_added_) {
    (void)Shell_NotifyIconW(NIM_DELETE, &tray_icon_data_);
    tray_icon_added_ = false;
  }
}

void FlutterWindow::HideToTray() {
  EnsureTrayIcon();
  const HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    ShowWindow(hwnd, SW_HIDE);
  }
}

void FlutterWindow::ShowFromTray() {
  const HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }
  if (IsIconic(hwnd)) {
    ShowWindow(hwnd, SW_RESTORE);
  } else {
    ShowWindow(hwnd, SW_SHOW);
  }
  (void)SetForegroundWindow(hwnd);
}

void FlutterWindow::ShowTrayContextMenu() {
  const HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }

  HMENU menu = CreatePopupMenu();
  if (menu == nullptr) {
    return;
  }
  AppendMenuW(menu, MF_STRING, kMenuOpenId, tray_open_label_.c_str());
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kMenuExitId, tray_exit_label_.c_str());

  POINT cursor_pos = {};
  if (GetCursorPos(&cursor_pos)) {
    (void)SetForegroundWindow(hwnd);
    (void)TrackPopupMenu(menu, TPM_RIGHTBUTTON, cursor_pos.x, cursor_pos.y, 0,
                         hwnd, nullptr);
    (void)PostMessage(hwnd, WM_NULL, 0, 0);
  }
  DestroyMenu(menu);
}

void FlutterWindow::ExitApplication() {
  allow_close_ = true;
  RemoveTrayIcon();
  const HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    (void)PostMessage(hwnd, WM_CLOSE, 0, 0);
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  if (taskbar_created_msg_ != 0 && message == taskbar_created_msg_) {
    // Explorer restarted and dropped the tray icon; recreate it if needed.
    if (tray_icon_added_) {
      tray_icon_added_ = false;
      EnsureTrayIcon();
    }
    return 0;
  }

  switch (message) {
    case OcrChannel::kResultMessage:
      if (ocr_channel_) {
        ocr_channel_->CompletePending(lparam);
      } else {
        OcrChannel::DiscardPending(lparam);
      }
      return 0;

    case WM_CLOSE:
      if (!allow_close_) {
        if (close_behavior_ == "tray") {
          HideToTray();
          return 0;
        }
        if (close_behavior_ == "ask" && tray_channel_) {
          tray_channel_->InvokeMethod("onCloseRequested", nullptr);
          return 0;
        }
        allow_close_ = true;
        RemoveTrayIcon();
      }
      break;

    case kTrayCallbackMsg:
      if (lparam == WM_LBUTTONUP || lparam == WM_LBUTTONDBLCLK) {
        ShowFromTray();
        return 0;
      }
      if (lparam == WM_RBUTTONUP || lparam == WM_CONTEXTMENU) {
        ShowTrayContextMenu();
        return 0;
      }
      break;

    case WM_COMMAND:
      if (static_cast<UINT_PTR>(LOWORD(wparam)) == kMenuOpenId) {
        ShowFromTray();
        return 0;
      }
      if (static_cast<UINT_PTR>(LOWORD(wparam)) == kMenuExitId) {
        ExitApplication();
        return 0;
      }
      break;

    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}