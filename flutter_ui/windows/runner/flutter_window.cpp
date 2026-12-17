#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

#include <cstring>
#include <optional>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             std::vector<std::string> launch_args)
    : project_(project), launch_args_(std::move(launch_args)) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  // Detect the headless media worker and hide the window for the invisible
  // surface (matching the Linux runner, which skips gtk_widget_show).
  char worker_env[16] = {0};
  char surface_env[16] = {0};
  if (::GetEnvironmentVariableA("PARABOLA_MEDIA_WORKER", worker_env,
                                sizeof(worker_env)) > 0 &&
      worker_env[0] == '1') {
    ::GetEnvironmentVariableA("PARABOLA_MEDIA_SURFACE", surface_env,
                              sizeof(surface_env));
    media_worker_hidden_ = (surface_env[0] == '\0' ||
                            std::strcmp(surface_env, "visible") != 0);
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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  parabola_plugin_ = std::make_unique<ParabolaWindowsPlugin>(
      flutter_controller_->engine(), GetHandle());
  parabola_plugin_->IngestCommandLineArgs(launch_args_);
  for (const auto& a : launch_args_) {
    if (a == "--parabola-widget" || a.rfind("--parabola-widget=", 0) == 0) {
      widget_mode_ = true;
    }
  }
  if (widget_mode_) SetUpWidgetMode();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (!media_worker_hidden_) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

namespace {

BOOL CALLBACK CollectMonitor(HMONITOR monitor, HDC, LPRECT, LPARAM data) {
  reinterpret_cast<std::vector<HMONITOR>*>(data)->push_back(monitor);
  return TRUE;
}

int MapInt(const flutter::EncodableMap& m, const char* key, int fallback) {
  auto it = m.find(flutter::EncodableValue(key));
  if (it == m.end()) return fallback;
  if (const auto* v = std::get_if<int32_t>(&it->second)) return *v;
  if (const auto* v = std::get_if<int64_t>(&it->second)) return static_cast<int>(*v);
  return fallback;
}

}  // namespace

void FlutterWindow::SetUpWidgetMode() {
  HWND hwnd = GetHandle();
  ::SetWindowLongPtr(hwnd, GWL_STYLE, WS_POPUP | WS_CLIPCHILDREN);
  LONG_PTR ex = ::GetWindowLongPtr(hwnd, GWL_EXSTYLE);
  ex = (ex & ~WS_EX_APPWINDOW) | WS_EX_TOOLWINDOW;
  ::SetWindowLongPtr(hwnd, GWL_EXSTYLE, ex);
  ::SetWindowPos(hwnd, HWND_BOTTOM, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED);

  widget_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "parabola/desktop_widget",
          &flutter::StandardMethodCodec::GetInstance());
  widget_channel_->SetMethodCallHandler(
      [hwnd](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "configure") {
          result->NotImplemented();
          return;
        }
        flutter::EncodableMap args;
        if (const auto* m = std::get_if<flutter::EncodableMap>(call.arguments())) {
          args = *m;
        }
        std::string anchor = "top_right";
        auto it = args.find(flutter::EncodableValue("anchor"));
        if (it != args.end()) {
          if (const auto* s = std::get_if<std::string>(&it->second)) anchor = *s;
        }
        std::vector<HMONITOR> monitors;
        ::EnumDisplayMonitors(nullptr, nullptr, CollectMonitor,
                              reinterpret_cast<LPARAM>(&monitors));
        const int idx = MapInt(args, "monitor", -1);
        HMONITOR mon = idx >= 0 && idx < static_cast<int>(monitors.size())
                           ? monitors[idx]
                           : ::MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
        const double scale = FlutterDesktopGetDpiForMonitor(mon) / 96.0;
        const int w = static_cast<int>(MapInt(args, "width", 360) * scale);
        const int h = static_cast<int>(MapInt(args, "height", 360) * scale);
        const int mx = static_cast<int>(MapInt(args, "marginX", 48) * scale);
        const int my = static_cast<int>(MapInt(args, "marginY", 48) * scale);
        MONITORINFO info{sizeof(MONITORINFO)};
        ::GetMonitorInfo(mon, &info);
        const RECT wa = info.rcWork;
        const bool left = anchor.find("left") != std::string::npos;
        const bool right = anchor.find("right") != std::string::npos;
        const bool top = anchor.find("top") != std::string::npos;
        const bool bottom = anchor.find("bottom") != std::string::npos;
        const int x = left    ? wa.left + mx
                      : right ? wa.right - w - mx
                              : wa.left + (wa.right - wa.left - w) / 2;
        const int y = top      ? wa.top + my
                      : bottom ? wa.bottom - h - my
                               : wa.top + (wa.bottom - wa.top - h) / 2;
        ::SetWindowPos(hwnd, HWND_BOTTOM, x, y, w, h, SWP_NOACTIVATE);
        // Flutter on Windows has no per-pixel transparent window: clip to the wheel.
        ::SetWindowRgn(hwnd, ::CreateEllipticRgn(0, 0, w + 1, h + 1), TRUE);
        result->Success(flutter::EncodableValue("tool_window"));
      });
}

void FlutterWindow::OnDestroy() {
  widget_channel_.reset();
  parabola_plugin_.reset();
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
    case WM_WINDOWPOSCHANGING:
      // Widget mode: stay below other windows even when clicked.
      if (widget_mode_) {
        auto* pos = reinterpret_cast<WINDOWPOS*>(lparam);
        if ((pos->flags & SWP_NOZORDER) == 0) pos->hwndInsertAfter = HWND_BOTTOM;
      }
      break;
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
    case WM_DISPLAYCHANGE:
      if (parabola_plugin_) {
        parabola_plugin_->NotifyDisplayChanged();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
