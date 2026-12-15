#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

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
  SetUpWindowChannel();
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

void FlutterWindow::SetUpWindowChannel() {
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "spendle/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HWND window = GetHandle();
        const std::string& method = call.method_name();
        if (window == nullptr) {
          result->Error("no_window", "A janela já foi fechada.");
        } else if (method == "startDrag") {
          // Responde antes: o Windows só devolve o controle quando o botão
          // do mouse é solto.
          result->Success();
          if (IsZoomed(window)) {
            // Como na barra de título do Windows: arrastar a janela
            // maximizada a restaura, com o mouse no mesmo ponto da barra.
            POINT cursor;
            RECT maximized;
            GetCursorPos(&cursor);
            GetWindowRect(window, &maximized);
            const double across =
                static_cast<double>(cursor.x - maximized.left) /
                (maximized.right - maximized.left);
            const int below = cursor.y - maximized.top;
            ShowWindow(window, SW_RESTORE);
            RECT restored;
            GetWindowRect(window, &restored);
            const int width = restored.right - restored.left;
            SetWindowPos(window, nullptr,
                         cursor.x - static_cast<int>(width * across),
                         cursor.y - below, 0, 0,
                         SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
          }
          ReleaseCapture();
          SendMessage(window, WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);
        } else if (method == "toggleMaximize") {
          result->Success();
          ShowWindow(window, IsZoomed(window) ? SW_RESTORE : SW_MAXIMIZE);
        } else if (method == "isMaximized") {
          result->Success(flutter::EncodableValue(IsZoomed(window) != 0));
        } else if (method == "minimize") {
          result->Success();
          ShowWindow(window, SW_MINIMIZE);
        } else if (method == "close") {
          result->Success();
          PostMessage(window, WM_CLOSE, 0, 0);
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::NotifyMaximized(bool maximized) {
  if (!window_channel_ || maximized == maximized_) {
    return;
  }
  maximized_ = maximized;
  window_channel_->InvokeMethod(
      "maximizedChanged",
      std::make_unique<flutter::EncodableValue>(maximized));
}

void FlutterWindow::OnDestroy() {
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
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

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_SIZE:
      // Avisa o app quando a janela é maximizada ou restaurada (pelo botão,
      // por dois cliques na barra, pelo Windows + seta ou arrastando).
      if (wparam != SIZE_MINIMIZED) {
        NotifyMaximized(wparam == SIZE_MAXIMIZED);
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
