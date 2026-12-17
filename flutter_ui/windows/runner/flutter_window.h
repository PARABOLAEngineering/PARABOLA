#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "parabola_windows_plugin.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project,
                         std::vector<std::string> launch_args);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;
  std::vector<std::string> launch_args_;

  // When PARABOLA runs as the media render worker (PARABOLA_MEDIA_WORKER=1) on
  // an invisible surface, the top-level window is realised but never shown, so
  // the desktop stays clean while the offscreen pipeline rasterises.
  bool media_worker_hidden_ = false;

  // Desktop chart widget mode (--parabola-widget[=<id>]): a borderless tool
  // window (no taskbar button) pinned to the bottom of the z-order.
  bool widget_mode_ = false;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      widget_channel_;
  void SetUpWidgetMode();

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<ParabolaWindowsPlugin> parabola_plugin_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
