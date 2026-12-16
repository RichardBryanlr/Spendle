#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>

#include "resource.h"

namespace {

/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// Registry key for app theme preference.
///
/// A value of 0 indicates apps should use dark mode. A non-zero or missing
/// value indicates apps should use light mode.
constexpr const wchar_t kGetPreferredBrightnessRegKey[] =
  L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kGetPreferredBrightnessRegValue[] = L"AppsUseLightTheme";

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// Tamanho mínimo da janela, em pixels lógicos (área do app).
constexpr int kMinClientWidth = 360;
constexpr int kMinClientHeight = 520;

// Espaço livre deixado entre a janela e as bordas da área de trabalho.
constexpr int kScreenMargin = 16;

// Raio dos cantos da janela, em pixels lógicos. Precisa ser o mesmo de
// `desktopWindowRadius` em lib/ui/platform/desktop_window_io.dart, que
// desenha a borda do app acompanhando esse recorte.
constexpr int kWindowRadius = 24;

// Escala do Windows (1.0 = 100%) do monitor onde a janela está.
double WindowScale(HWND window) {
  return FlutterDesktopGetDpiForMonitor(
             MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST)) /
         96.0;
}

// Recorta a janela num retângulo de cantos arredondados, para o próprio app
// ser a janela flutuante (como no protótipo), sem moldura nem barra de
// título do Windows em volta.
void ApplyRoundedRegion(HWND window) {
  RECT rect;
  if (!GetWindowRect(window, &rect)) {
    return;
  }
  const int width = rect.right - rect.left;
  const int height = rect.bottom - rect.top;
  const int diameter = 2 * Scale(kWindowRadius, WindowScale(window));
  HRGN region =
      CreateRoundRectRgn(0, 0, width + 1, height + 1, diameter, diameter);
  // Depois de SetWindowRgn a região pertence ao Windows; não apagar.
  if (region != nullptr && !SetWindowRgn(window, region, TRUE)) {
    DeleteObject(region);
  }
}

// Espessura da borda e da barra de título da janela (já na escala do
// monitor, porque a escala da borda é ligada em WM_NCCREATE).
SIZE NonClientSize(HWND window) {
  RECT window_rect;
  RECT client_rect;
  GetWindowRect(window, &window_rect);
  GetClientRect(window, &client_rect);
  return {(window_rect.right - window_rect.left) -
              (client_rect.right - client_rect.left),
          (window_rect.bottom - window_rect.top) -
              (client_rect.bottom - client_rect.top)};
}

// Dá à janela a área de app pedida (em pixels físicos), limitada à área de
// trabalho do monitor, e a centraliza nela.
void PlaceWindow(HWND window, HMONITOR monitor, int client_width,
                 int client_height) {
  MONITORINFO info = {};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfo(monitor, &info)) {
    return;
  }
  const RECT work = info.rcWork;
  const double scale_factor = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
  const int margin = Scale(kScreenMargin, scale_factor);
  const int work_width = work.right - work.left;
  const int work_height = work.bottom - work.top;

  const SIZE frame = NonClientSize(window);
  int width = client_width + frame.cx;
  int height = client_height + frame.cy;
  if (width > work_width - 2 * margin) {
    width = work_width - 2 * margin;
  }
  if (height > work_height - 2 * margin) {
    height = work_height - 2 * margin;
  }
  const int x = work.left + (work_width - width) / 2;
  const int y = work.top + (work_height - height) / 2;
  SetWindowPos(window, nullptr, x, y, width, height,
               SWP_NOZORDER | SWP_NOACTIVATE);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    // CS_DROPSHADOW: sombra leve em volta da janela sem moldura.
    window_class.style = CS_HREDRAW | CS_VREDRAW | CS_DROPSHADOW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  // A janela abre no monitor onde está o mouse, centralizada na área de
  // trabalho (a tela sem a barra de tarefas). |size| é a área do app em
  // pixels lógicos: ela é convertida pela escala do Windows (100%, 125%,
  // 150%...) e, se não couber, encolhe até caber na tela.
  POINT cursor = {static_cast<LONG>(origin.x), static_cast<LONG>(origin.y)};
  GetCursorPos(&cursor);
  HMONITOR monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTOPRIMARY);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  // Janela flutuante como no protótipo: sem barra de título nem borda do
  // Windows (WS_POPUP). O app desenha a própria barra de cima, que arrasta a
  // janela, e os botões de minimizar, maximizar e fechar. WS_MINIMIZEBOX e
  // WS_SYSMENU mantêm o botão da barra de tarefas minimizando e
  // restaurando a janela, e o menu de Alt+Espaço.
  // WS_MAXIMIZEBOX deixa maximizar pelo botão do app, pelo Windows + seta
  // e arrastando a janela até o alto da tela.
  const DWORD style = WS_POPUP | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SYSMENU;
  const int client_width = Scale(size.width, scale_factor);
  const int client_height = Scale(size.height, scale_factor);

  HWND window = CreateWindow(window_class, title.c_str(), style, 0, 0,
                             client_width, client_height, nullptr, nullptr,
                             GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  PlaceWindow(window, monitor, client_width, client_height);
  ApplyRoundedRegion(window);

  UpdateTheme(window);

  return OnCreate();
}

bool Win32Window::Show() {
  return ShowWindow(window_handle_, SW_SHOWNORMAL);
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_DESTROY:
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    case WM_GETMINMAXINFO: {
      // Não deixa a janela ficar menor que o app consegue mostrar.
      auto info = reinterpret_cast<MINMAXINFO*>(lparam);
      const double scale_factor = WindowScale(hwnd);
      const SIZE frame = NonClientSize(hwnd);
      info->ptMinTrackSize.x = Scale(kMinClientWidth, scale_factor) + frame.cx;
      info->ptMinTrackSize.y = Scale(kMinClientHeight, scale_factor) + frame.cy;
      // Maximizada, a janela sem moldura ocupa a área de trabalho do
      // monitor (a tela sem a barra de tarefas), e não a tela inteira.
      MONITORINFO monitor = {};
      monitor.cbSize = sizeof(monitor);
      if (GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST),
                         &monitor)) {
        const RECT work = monitor.rcWork;
        const RECT full = monitor.rcMonitor;
        info->ptMaxPosition.x = work.left - full.left;
        info->ptMaxPosition.y = work.top - full.top;
        info->ptMaxSize.x = work.right - work.left;
        info->ptMaxSize.y = work.bottom - work.top;
      }
      return 0;
    }
    case WM_SIZE: {
      // O tamanho mudou (troca de escala ou de monitor): refaz os cantos.
      // Maximizada, a janela encosta nas bordas da tela e fica sem cantos.
      if (wparam == SIZE_MAXIMIZED) {
        SetWindowRgn(hwnd, nullptr, TRUE);
      } else if (wparam != SIZE_MINIMIZED) {
        ApplyRoundedRegion(hwnd);
      }
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      return 0;
    }

    case WM_ACTIVATE:
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
  DWORD light_mode;
  DWORD light_mode_size = sizeof(light_mode);
  LSTATUS result = RegGetValue(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,
                               kGetPreferredBrightnessRegValue,
                               RRF_RT_REG_DWORD, nullptr, &light_mode,
                               &light_mode_size);

  if (result == ERROR_SUCCESS) {
    BOOL enable_dark_mode = light_mode == 0;
    DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                          &enable_dark_mode, sizeof(enable_dark_mode));
  }
}
