#include "flutter_window.h"

#include <cstring>
#include <optional>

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

void FlutterWindow::OnDestroy() {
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
